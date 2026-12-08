import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/intercom_engine.dart';
import '../core/signaling_server.dart';
import 'scan_screen.dart';
import 'theme.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.engine});
  final IntercomEngine engine;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Stack(
                  children: [
                    // Necessário na web para o áudio remoto tocar.
                    SizedBox(
                      width: 1,
                      height: 1,
                      child: RTCVideoView(engine.remoteRenderer),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: engine.state == LinkState.idle
                          ? _Idle(key: const ValueKey('idle'), engine: engine)
                          : _Session(key: const ValueKey('session'), engine: engine),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- tela inicial

class _Idle extends StatelessWidget {
  const _Idle({super.key, required this.engine});
  final IntercomEngine engine;

  Future<void> _scan(BuildContext context) async {
    final ips = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (ips != null && ips.isNotEmpty) engine.join(ips);
  }

  Future<void> _typeIp(BuildContext context) async {
    final ctrl = TextEditingController(text: '192.168.');
    final ip = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Entrar pelo IP'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(hintText: '192.168.43.1'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, ctrl.text.trim()), child: const Text('Entrar')),
        ],
      ),
    );
    if (ip != null && ip.isNotEmpty) engine.join([ip]);
  }

  @override
  Widget build(BuildContext context) {
    final canHost = SignalingServer.supported;
    final canScan = engine.isMobile;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 8),
        const Text('Interfone Moto', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Converse pelo fone do capacete, sem internet.',
            style: TextStyle(color: AppColors.muted, fontSize: 15)),
        const SizedBox(height: 20),
        if (engine.error != null) _ErrorBanner(engine.error!),
        _ActionCard(
          icon: Icons.qr_code_2,
          title: 'Criar sala',
          subtitle: canHost
              ? 'Neste celular (o do hotspot). Mostra um QR code.'
              : 'Só no app do celular, não no navegador.',
          enabled: canHost,
          onTap: engine.startHost,
        ),
        const SizedBox(height: 12),
        _ActionCard(
          icon: Icons.qr_code_scanner,
          title: 'Entrar na sala',
          subtitle: canScan ? 'Leia o QR code do outro celular.' : 'No navegador, use "Entrar pelo IP".',
          enabled: canScan,
          onTap: () => _scan(context),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: engine.startTest,
                icon: const Icon(Icons.headset_mic_outlined),
                label: const Text('Testar meu fone'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _typeIp(context),
                icon: const Icon(Icons.dialpad),
                label: const Text('Entrar pelo IP'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 28),
        const _HowTo(),
        const SizedBox(height: 12),
        const Center(
            child: Text('versão 3', style: TextStyle(color: AppColors.muted, fontSize: 12))),
      ],
    );
  }
}

class _HowTo extends StatelessWidget {
  const _HowTo();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Android: ligue o roteador Wi-Fi (hotspot). Não precisa de internet.',
      'iPhone: conecte nesse Wi-Fi.',
      'Pareie cada fone Bluetooth no seu próprio celular.',
      'Android: "Criar sala". iPhone: "Entrar na sala" e leia o QR.',
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Como usar', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}.  ', style: const TextStyle(color: AppColors.green, fontWeight: FontWeight.w700)),
                  Expanded(child: Text(steps[i], style: const TextStyle(color: AppColors.muted, height: 1.3))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: _cardDeco(),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppColors.green, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: const TextStyle(color: AppColors.muted, fontSize: 13.5)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.red.withValues(alpha: 0.12),
        border: Border.all(color: AppColors.red.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(text, style: const TextStyle(color: AppColors.text)),
    );
  }
}

BoxDecoration _cardDeco() => BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border),
    );

// ------------------------------------------------------------ sessão em curso

class _Session extends StatefulWidget {
  const _Session({super.key, required this.engine});
  final IntercomEngine engine;

  @override
  State<_Session> createState() => _SessionState();
}

class _SessionState extends State<_Session> {
  bool _keepAwake = false;

  @override
  void dispose() {
    WakelockPlus.disable();
    super.dispose();
  }

  void _setAwake(bool v) {
    setState(() => _keepAwake = v);
    v ? WakelockPlus.enable() : WakelockPlus.disable();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.engine;
    final connected = e.state == LinkState.connected || e.state == LinkState.testing;
    final waitingQr = e.state == LinkState.hosting;

    final Color color = connected ? AppColors.green : (waitingQr ? AppColors.blue : AppColors.amber);
    final String title = switch (e.state) {
      LinkState.connected => 'Conectado',
      LinkState.testing => 'Teste do fone',
      LinkState.hosting => 'Sala criada',
      _ => 'Conectando…',
    };

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 4),
        Text(e.statusDetail ?? '', style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 20),
        if (waitingQr) _QrCard(engine: e),
        if (connected) ...[
          _LevelBar(label: 'Você', level: e.localLevel, color: AppColors.green),
          const SizedBox(height: 14),
          _LevelBar(
            label: e.state == LinkState.testing ? 'Retorno (você)' : 'Outro',
            level: e.remoteLevel,
            color: AppColors.blue,
          ),
          const SizedBox(height: 24),
          Center(child: _MuteButton(muted: e.muted, onTap: e.toggleMute)),
          const SizedBox(height: 8),
          Center(
            child: Text(e.muted ? 'Microfone desligado' : 'Microfone aberto',
                style: const TextStyle(color: AppColors.muted)),
          ),
        ],
        if (!connected && !waitingQr)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator(color: AppColors.amber)),
          ),
        const SizedBox(height: 20),
        if (!waitingQr) _Diagnostics(engine: e),
        const SizedBox(height: 8),
        if (e.isMobile)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Manter tela ligada'),
            subtitle: const Text('Opcional. Com a tela bloqueada a conversa continua.',
                style: TextStyle(color: AppColors.muted)),
            value: _keepAwake,
            onChanged: _setAwake,
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.red,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: e.stop,
          icon: const Icon(Icons.call_end),
          label: const Text('Encerrar', style: TextStyle(fontSize: 17)),
        ),
      ],
    );
  }
}

class _Diagnostics extends StatelessWidget {
  const _Diagnostics({required this.engine});
  final IntercomEngine engine;

  @override
  Widget build(BuildContext context) {
    String list(Set<String> s) => s.isEmpty ? 'nenhum' : s.join(', ');
    String ms(int? v) => v == null ? '-' : '$v ms';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(),
      child: Text(
        'Diagnóstico\n'
        'Saída de som: ${engine.audioOutput ?? '-'}\n'
        'Ping: ${ms(engine.pingMs)}   Fila de áudio: ${ms(engine.bufferMs)}\n'
        'Este celular: ${list(engine.myAddresses)}\n'
        'Outro celular: ${list(engine.peerAddresses)}',
        style: const TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.5),
      ),
    );
  }
}

class _QrCard extends StatelessWidget {
  const _QrCard({required this.engine});
  final IntercomEngine engine;

  @override
  Widget build(BuildContext context) {
    final ips = engine.hostIps;
    if (ips.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: _cardDeco(),
        child: const Text(
          'Nenhuma rede Wi-Fi encontrada.\nLigue o roteador Wi-Fi (hotspot) deste celular e crie a sala de novo.',
          style: TextStyle(height: 1.4),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _cardDeco(),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: QrImageView(data: engine.qrPayload, size: 230, backgroundColor: Colors.white),
          ),
          const SizedBox(height: 14),
          const Text('No outro celular: "Entrar na sala" e leia este QR.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 6),
          Text('IP: ${ips.join(' · ')}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ],
      ),
    );
  }
}

class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.label, required this.level, required this.color});
  final String label;
  final double level;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // audioLevel é linear e baixo na fala normal: realça para ficar visível.
    final v = (level * 3).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              Container(height: 14, color: AppColors.border),
              AnimatedFractionallySizedBox(
                duration: const Duration(milliseconds: 150),
                widthFactor: v,
                child: Container(height: 14, color: color),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MuteButton extends StatelessWidget {
  const _MuteButton({required this.muted, required this.onTap});
  final bool muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = muted ? AppColors.red : AppColors.green;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 150,
        height: 150,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.withValues(alpha: 0.14),
          border: Border.all(color: c, width: 3),
        ),
        child: Icon(muted ? Icons.mic_off : Icons.mic, size: 64, color: c),
      ),
    );
  }
}
