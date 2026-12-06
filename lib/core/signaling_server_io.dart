import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'signaling_server.dart';

const bool serverSupported = true;

/// Servidor WebSocket local (apenas celular/desktop). Fica escutando na
/// porta [port] da rede Wi-Fi local (hotspot) e aceita um convidado por vez.
class _IoSignalingServer implements SignalingServer {
  HttpServer? _server;
  WebSocket? _client;
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _clientEvents = StreamController<bool>.broadcast();

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  /// true = convidado conectou, false = convidado saiu.
  @override
  Stream<bool> get clientEvents => _clientEvents.stream;

  @override
  Future<int> start(int port) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    _server = server;
    server.listen((req) async {
      if (!WebSocketTransformer.isUpgradeRequest(req)) {
        req.response
          ..statusCode = HttpStatus.ok
          ..write('Interfone Moto')
          ..close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(req);
      // Um convidado por vez: o mais novo substitui o antigo (reconexão).
      final old = _client;
      _client = ws;
      if (old != null) {
        unawaited(old.close());
      }
      _clientEvents.add(true);
      ws.listen(
        (data) {
          try {
            final decoded = jsonDecode(data as String);
            if (decoded is Map<String, dynamic>) _messages.add(decoded);
          } catch (_) {}
        },
        onDone: () {
          if (identical(_client, ws)) {
            _client = null;
            _clientEvents.add(false);
          }
        },
        onError: (_) {},
        cancelOnError: true,
      );
    });
    return server.port;
  }

  @override
  void send(Map<String, dynamic> message) {
    _client?.add(jsonEncode(message));
  }

  @override
  Future<void> dropClient() async {
    final c = _client;
    _client = null;
    if (c != null) {
      _clientEvents.add(false);
      await c.close();
    }
  }

  @override
  Future<void> stop() async {
    await _client?.close();
    _client = null;
    await _server?.close(force: true);
    _server = null;
  }
}

SignalingServer createSignalingServer() => _IoSignalingServer();

/// Procura o IP local (IPv4 privado) mais provável do hotspot/Wi-Fi.
Future<List<String>> localIpv4Addresses() async {
  final result = <String>[];
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
    includeLinkLocal: false,
  );
  for (final ni in interfaces) {
    for (final addr in ni.addresses) {
      final ip = addr.address;
      if (_isPrivate(ip)) result.add(ip);
    }
  }
  // Hotspot do Android costuma usar 192.168.43.1, 192.168.x.1 ou 10.x.
  result.sort((a, b) => _score(b).compareTo(_score(a)));
  return result;
}

bool _isPrivate(String ip) {
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((e) => e == null)) return false;
  return p[0] == 10 ||
      (p[0] == 192 && p[1] == 168) ||
      (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
}

int _score(String ip) {
  if (ip.startsWith('192.168.')) return 3;
  if (ip.startsWith('172.')) return 2;
  return 1;
}
