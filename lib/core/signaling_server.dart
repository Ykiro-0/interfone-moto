import 'signaling_server_stub.dart'
    if (dart.library.io) 'signaling_server_io.dart' as impl;

/// Servidor de sinalização local. No navegador (web) não existe: só
/// celular/desktop conseguem abrir uma porta.
abstract class SignalingServer {
  Stream<Map<String, dynamic>> get messages;
  Stream<bool> get clientEvents;
  Future<int> start(int port);
  void send(Map<String, dynamic> message);

  /// Derruba o convidado atual (ele tenta reconectar sozinho).
  Future<void> dropClient();
  Future<void> stop();

  static bool get supported => impl.serverSupported;
  static SignalingServer create() => impl.createSignalingServer();
  static Future<List<String>> localIps() => impl.localIpv4Addresses();
}
