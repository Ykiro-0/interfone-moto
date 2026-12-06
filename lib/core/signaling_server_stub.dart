import 'signaling_server.dart';

const bool serverSupported = false;

SignalingServer createSignalingServer() =>
    throw UnsupportedError('Criar sala não funciona no navegador. Use o app no celular.');

Future<List<String>> localIpv4Addresses() async => const [];
