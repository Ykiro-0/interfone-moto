import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'core/intercom_engine.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  runApp(const InterfoneApp());
}

class InterfoneApp extends StatefulWidget {
  const InterfoneApp({super.key});

  @override
  State<InterfoneApp> createState() => _InterfoneAppState();
}

class _InterfoneAppState extends State<InterfoneApp> {
  final engine = IntercomEngine();

  @override
  void dispose() {
    engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Interfone Moto',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: _KeepAliveOnBack(child: HomeScreen(engine: engine)),
    );
  }
}

/// No Android, o botão "voltar" não encerra a conversa: só manda o app para
/// segundo plano (o serviço continua rodando).
class _KeepAliveOnBack extends StatelessWidget {
  const _KeepAliveOnBack({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return WithForegroundTask(child: child);
  }
}
