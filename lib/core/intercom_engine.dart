import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'background_service.dart';
import 'signaling_server.dart';

enum LinkState {
  idle, // tela inicial
  hosting, // criou a sala, esperando o outro celular
  joining, // tentando entrar / reconectando
  connected, // conversa ativa
  testing, // teste do fone (ouve a própria voz)
}

const int kPort = 8765;

/// Cérebro do interfone: sinalização local (WebSocket) + áudio (WebRTC).
///
/// Sem internet: os dois celulares ficam na mesma rede Wi-Fi (hotspot do
/// Android) e se falam direto, sem STUN/TURN.
class IntercomEngine extends ChangeNotifier {
  LinkState state = LinkState.idle;
  String? error;
  String? statusDetail;
  bool muted = false;
  double localLevel = 0; // 0..1 sua voz
  double remoteLevel = 0; // 0..1 voz do outro
  List<String> hostIps = const [];

  // Diagnóstico mostrado na tela.
  final Set<String> myAddresses = {}; // endereços de áudio deste celular
  final Set<String> peerAddresses = {}; // endereços do outro celular
  int? pingMs; // ida e volta pela rede
  int? bufferMs; // fila de áudio recebido antes de tocar
  double _lastJbDelay = 0;
  double _lastJbCount = 0;
  String? audioOutput; // por onde o som está saindo

  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _rendererReady = false;

  MediaStream? _mic;
  RTCPeerConnection? _pc;
  RTCPeerConnection? _testPc; // lado "remoto" do teste local

  SignalingServer? _server;
  StreamSubscription? _serverMsgSub;
  StreamSubscription? _serverEvtSub;

  WebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  List<String> _joinHosts = const [];
  int _joinPort = kPort;
  bool _stopped = true;
  int _joinAttempt = 0;

  final List<RTCIceCandidate> _pendingCandidates = [];
  Timer? _statsTimer;
  Timer? _linkWatchdog;

  bool get isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// QR code que o convidado lê: IPs possíveis do anfitrião + porta.
  String get qrPayload => jsonEncode({'app': 'interfone', 'v': 1, 'ips': hostIps, 'port': kPort});

  // ------------------------------------------------------------------ início

  Future<void> _prepare() async {
    error = null;
    if (!_rendererReady) {
      await remoteRenderer.initialize();
      _rendererReady = true;
    }
    if (isMobile) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final mic = await Permission.microphone.request();
        if (!mic.isGranted) {
          throw 'Permita o microfone nas configurações do celular.';
        }
        // Android 12+: necessário para usar o fone Bluetooth.
        await Permission.bluetoothConnect.request();
      }
      // iPhone: o próprio getUserMedia pede a permissão do microfone.
      await _configureAudioRouting();
    }
    _mic ??= await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    _mic!.getAudioTracks().forEach((t) => t.enabled = !muted);
    _stopped = false;
    _startStats();
    if (isMobile) await BackgroundService.start();
  }

  /// Coloca o celular em "modo chamada": é o único modo em que o microfone
  /// do fone Bluetooth do capacete é usado.
  Future<void> _configureAudioRouting() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Helper.setAndroidAudioConfiguration(AndroidAudioConfiguration.communication);
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Helper.setAppleAudioConfiguration(AppleAudioConfiguration(
          appleAudioCategory: AppleAudioCategory.playAndRecord,
          appleAudioCategoryOptions: {
            AppleAudioCategoryOption.allowBluetooth,
            AppleAudioCategoryOption.allowBluetoothA2DP,
          },
          appleAudioMode: AppleAudioMode.voiceChat,
        ));
      }
    } catch (e) {
      debugPrint('audio routing: $e');
    }
  }

  void _clearAddresses() {
    myAddresses.clear();
    peerAddresses.clear();
  }

  /// iPhone: manda o som para o fone Bluetooth e, sem fone, para o viva-voz.
  /// Repete após 1,5 s porque o iOS pode trocar a rota quando o áudio inicia.
  Future<void> _routeOutput() async {
    if (!isMobile || defaultTargetPlatform != TargetPlatform.iOS) return;
    for (final wait in const [Duration.zero, Duration(milliseconds: 1500)]) {
      await Future.delayed(wait);
      if (_stopped) return;
      try {
        await Helper.setSpeakerphoneOnButPreferBluetooth();
      } catch (e) {
        debugPrint('saida de audio: $e');
      }
    }
  }

  Future<void> _readOutput() async {
    if (!isMobile) return;
    final devices = await navigator.mediaDevices.enumerateDevices();
    final names = [
      for (final d in devices)
        if (d.kind == 'audiooutput') d.label,
    ];
    audioOutput = names.isEmpty ? null : names.join(', ');
  }

  // -------------------------------------------------------------- anfitrião

  Future<void> startHost() async {
    try {
      _clearAddresses();
      await _prepare();
      _server = SignalingServer.create();
      await _server!.start(kPort);
      hostIps = await SignalingServer.localIps();
      _serverMsgSub = _server!.messages.listen(_onSignal);
      _serverEvtSub = _server!.clientEvents.listen((joined) {
        if (joined) {
          _beginAsOfferer();
        } else {
          _teardownPeer();
          if (!_stopped) {
            _setState(LinkState.hosting, detail: 'Esperando o outro celular…');
          }
        }
      });
      _setState(LinkState.hosting, detail: 'Esperando o outro celular…');
    } catch (e) {
      await _fail(e);
    }
  }

  Future<void> _beginAsOfferer() async {
    _setState(LinkState.joining, detail: 'Conectando áudio…');
    try {
      await _createPeer();
      final offer = await _pc!.createOffer();
      await _pc!.setLocalDescription(offer);
      _send({'type': 'offer', 'sdp': offer.sdp});
    } catch (e) {
      debugPrint('offer: $e');
      _relink();
    }
  }

  // ---------------------------------------------------------------- convidado

  Future<void> join(List<String> hosts, {int port = kPort}) async {
    try {
      _clearAddresses();
      await _prepare();
      _joinHosts = hosts;
      _joinPort = port;
      _joinAttempt = 0;
      _setState(LinkState.joining, detail: 'Procurando o outro celular…');
      _connectWs();
    } catch (e) {
      await _fail(e);
    }
  }

  void _connectWs() {
    if (_stopped || _joinHosts.isEmpty) return;
    final host = _joinHosts[_joinAttempt % _joinHosts.length];
    _joinAttempt++;
    final uri = Uri.parse('ws://$host:$_joinPort');
    final ws = WebSocketChannel.connect(uri);
    _ws = ws;
    _wsSub?.cancel();
    var opened = false;
    ws.ready.then((_) {
      if (_ws != ws) return;
      opened = true;
      _joinAttempt = 0;
      _setState(LinkState.joining, detail: 'Conectando áudio…');
    }, onError: (_) {});
    _wsSub = ws.stream.listen(
      (data) {
        try {
          final m = jsonDecode(data as String);
          if (m is Map<String, dynamic>) _onSignal(m);
        } catch (_) {}
      },
      onDone: () => _onWsClosed(ws, opened),
      onError: (_) => _onWsClosed(ws, opened),
      cancelOnError: true,
    );
  }

  void _onWsClosed(WebSocketChannel ws, bool wasOpen) {
    if (_ws != ws) return;
    _ws = null;
    _teardownPeer();
    if (_stopped) return;
    _setState(LinkState.joining,
        detail: wasOpen ? 'Conexão caiu. Reconectando…' : 'Procurando o outro celular…');
    Future.delayed(const Duration(seconds: 2), _connectWs);
  }

  // -------------------------------------------------------------- sinalização

  void _send(Map<String, dynamic> m) {
    if (_server != null) {
      _server!.send(m);
    } else {
      _ws?.sink.add(jsonEncode(m));
    }
  }

  Future<void> _onSignal(Map<String, dynamic> m) async {
    try {
      switch (m['type']) {
        case 'offer':
          await _createPeer();
          await _pc!.setRemoteDescription(RTCSessionDescription(m['sdp'] as String, 'offer'));
          await _flushCandidates();
          final answer = await _pc!.createAnswer();
          await _pc!.setLocalDescription(answer);
          _send({'type': 'answer', 'sdp': answer.sdp});
        case 'answer':
          await _pc?.setRemoteDescription(RTCSessionDescription(m['sdp'] as String, 'answer'));
          await _flushCandidates();
        case 'candidate':
          final c = m['candidate'] as Map<String, dynamic>;
          _noteAddress(peerAddresses, c['candidate'] as String? ?? '');
          final cand = RTCIceCandidate(
              c['candidate'] as String?, c['sdpMid'] as String?, c['sdpMLineIndex'] as int?);
          if (_pc == null || await _pc!.getRemoteDescription() == null) {
            _pendingCandidates.add(cand);
          } else {
            await _pc!.addCandidate(cand);
          }
      }
    } catch (e) {
      debugPrint('signal ${m['type']}: $e');
      _relink();
    }
  }

  Future<void> _flushCandidates() async {
    for (final c in _pendingCandidates) {
      await _pc?.addCandidate(c);
    }
    _pendingCandidates.clear();
  }

  // ------------------------------------------------------------------- WebRTC

  Map<String, dynamic> get _rtcConfig => {
        'iceServers': <Map<String, dynamic>>[], // sem internet: só rede local
        'sdpSemantics': 'unified-plan',
        // Voz ao vivo: fila curta e acelera para recuperar atraso acumulado.
        'audioJitterBufferMaxPackets': 25,
        'audioJitterBufferFastAccelerate': true,
      };

  Future<void> _createPeer() async {
    _teardownPeer();
    final pc = await createPeerConnection(_rtcConfig);
    _pc = pc;
    for (final t in _mic!.getAudioTracks()) {
      await pc.addTrack(t, _mic!);
    }
    pc.onIceCandidate = (c) {
      if (c.candidate == null) return;
      _noteAddress(myAddresses, c.candidate!);
      _send({
        'type': 'candidate',
        'candidate': {'candidate': c.candidate, 'sdpMid': c.sdpMid, 'sdpMLineIndex': c.sdpMLineIndex},
      });
    };
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) remoteRenderer.srcObject = e.streams.first;
    };
    pc.onConnectionState = (s) => _onPeerState(pc, s);
  }

  void _onPeerState(RTCPeerConnection pc, RTCPeerConnectionState s) {
    if (_pc != pc || _stopped) return;
    switch (s) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _linkWatchdog?.cancel();
        _setState(LinkState.connected, detail: 'Conectado');
        _routeOutput();
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        _setState(LinkState.joining, detail: 'Sinal fraco. Reconectando…');
        _linkWatchdog?.cancel();
        _linkWatchdog = Timer(const Duration(seconds: 8), _relink);
      default:
        break;
    }
  }

  /// Refaz a ligação: o convidado reconecta sozinho em seguida.
  void _relink() {
    if (_stopped) return;
    if (_server != null) {
      _server!.dropClient();
    } else {
      _ws?.sink.close();
    }
  }

  void _teardownPeer() {
    _linkWatchdog?.cancel();
    _pendingCandidates.clear();
    final pc = _pc;
    _pc = null;
    pc?.onConnectionState = null;
    pc?.onIceCandidate = null;
    pc?.close();
    remoteLevel = 0;
    pingMs = null;
    bufferMs = null;
    _lastJbDelay = 0;
    _lastJbCount = 0;
    if (_rendererReady) remoteRenderer.srcObject = null;
  }

  /// Linha ICE: "candidate:<id> <comp> <proto> <prio> <ip> <porta> typ <tipo>".
  void _noteAddress(Set<String> into, String candidate) {
    final p = candidate.split(' ');
    if (p.length > 4 && into.add(p[4])) notifyListeners();
  }

  // ---------------------------------------------------------- teste do fone

  /// Ouve a própria voz (passando pelo mesmo caminho do áudio real).
  /// Use fone de ouvido: no alto-falante vai dar microfonia.
  Future<void> startTest() async {
    try {
      await _prepare();
      await _createLoopback();
      _routeOutput();
      _setState(LinkState.testing, detail: 'Fale: você deve se ouvir com um pequeno atraso.');
    } catch (e) {
      await _fail(e);
    }
  }

  Future<void> _createLoopback() async {
    final a = await createPeerConnection(_rtcConfig);
    final b = await createPeerConnection(_rtcConfig);
    _pc = a;
    _testPc = b;
    for (final t in _mic!.getAudioTracks()) {
      await a.addTrack(t, _mic!);
    }
    a.onIceCandidate = (c) => b.addCandidate(c);
    b.onIceCandidate = (c) => a.addCandidate(c);
    b.onTrack = (e) {
      if (e.streams.isNotEmpty) remoteRenderer.srcObject = e.streams.first;
    };
    final offer = await a.createOffer();
    await a.setLocalDescription(offer);
    await b.setRemoteDescription(offer);
    final answer = await b.createAnswer();
    await b.setLocalDescription(answer);
    await a.setRemoteDescription(answer);
  }

  // -------------------------------------------------------------------- stats

  void _startStats() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(milliseconds: 400), (_) => _pollStats());
  }

  Future<void> _pollStats() async {
    final pc = _pc;
    if (pc == null) return;
    try {
      var local = localLevel;
      var remote = remoteLevel;
      for (final r in await pc.getStats()) {
        _readDelay(r);
        final v = r.values['audioLevel'];
        if (v is! num) continue;
        if (r.type == 'media-source') local = v.toDouble().clamp(0.0, 1.0);
        if (r.type == 'inbound-rtp') remote = v.toDouble().clamp(0.0, 1.0);
      }
      if (_testPc != null) {
        // No teste local, o "outro lado" é o próprio loopback.
        for (final r in await _testPc!.getStats()) {
          final v = r.values['audioLevel'];
          if (v is num && r.type == 'inbound-rtp') remote = v.toDouble().clamp(0.0, 1.0);
        }
      }
      if (muted) local = 0;
      localLevel = local;
      remoteLevel = remote;
      await _readOutput();
      notifyListeners();
    } catch (_) {}
  }

  void _readDelay(StatsReport r) {
    if (r.type == 'candidate-pair' && r.values['state'] == 'succeeded') {
      final rtt = r.values['currentRoundTripTime'];
      if (rtt is num) pingMs = (rtt * 1000).round();
    }
    if (r.type == 'inbound-rtp') {
      final delay = r.values['jitterBufferDelay'];
      final count = r.values['jitterBufferEmittedCount'];
      if (delay is num && count is num && count > _lastJbCount) {
        // Média só do último intervalo, não da chamada inteira.
        bufferMs = ((delay - _lastJbDelay) / (count - _lastJbCount) * 1000).round();
        _lastJbDelay = delay.toDouble();
        _lastJbCount = count.toDouble();
      }
    }
  }

  // ------------------------------------------------------------------ controle

  void toggleMute() {
    muted = !muted;
    _mic?.getAudioTracks().forEach((t) => t.enabled = !muted);
    if (muted) localLevel = 0;
    notifyListeners();
  }

  Future<void> stop() async {
    _stopped = true;
    _statsTimer?.cancel();
    _teardownPeer();
    _testPc?.close();
    _testPc = null;
    await _wsSub?.cancel();
    await _ws?.sink.close();
    _ws = null;
    await _serverMsgSub?.cancel();
    await _serverEvtSub?.cancel();
    await _server?.stop();
    _server = null;
    _mic?.getTracks().forEach((t) => t.stop());
    await _mic?.dispose();
    _mic = null;
    if (isMobile) await BackgroundService.stop();
    localLevel = 0;
    remoteLevel = 0;
    hostIps = const [];
    _setState(LinkState.idle);
  }

  Future<void> _fail(Object e) async {
    final msg = e.toString();
    await stop();
    error = msg;
    notifyListeners();
  }

  void _setState(LinkState s, {String? detail}) {
    state = s;
    statusDetail = detail;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    remoteRenderer.dispose();
    super.dispose();
  }
}
