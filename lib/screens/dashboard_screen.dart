import 'package:flutter/material.dart';

import '../services/dash_layout.dart';
import '../services/dash_link.dart';
import '../theme.dart';
import '../widgets/channel_tile.dart';
import '../widgets/common.dart';
import '../widgets/device_sheet.dart';
import '../widgets/gauges.dart';
import '../widgets/rec_bar.dart';
import '../widgets/skeleton.dart';
import 'customize_screen.dart';
import 'fullscreen_panel.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([link, DashLayout.instance]),
      builder: (context, _) => Column(children: [
        DashHeader(link: link, showRec: true),
        Expanded(
          // REC button floats fixed over the Dashboard (only this tab); the list gets
          // extra bottom padding so the last card is never hidden behind it.
          child: Stack(children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
              children: link.isConnected
                  ? _live(context, link)
                  : link.state == LinkState.connecting
                      // skeleton of the live dashboard while the Bluetooth link opens
                      ? [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text('Conectando a ${link.deviceName ?? 'Dash'}…',
                                style: const TextStyle(color: SD.textDim)),
                          ),
                          const DashboardSkeleton(),
                        ]
                      : _onboarding(context, link),
            ),
            const Positioned(right: 20, bottom: 18, child: RecFab()),
          ]),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------ connected
  List<Widget> _live(BuildContext context, DashLink link) {
    final e = link.engine;
    final cfg = link.config;
    final layout = DashLayout.instance;

    return [
      _DeviceBar(link: link),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
        child: Column(children: [
          Row(children: [
            const SizedBox(width: 6),
            Text(layout.showGauge ? 'TACÔMETRO' : 'MODO',
                style: const TextStyle(
                    color: SD.textDim, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1)),
            const Spacer(),
            _SourceBadge(source: link.source),
            IconButton(
              tooltip: 'Personalizar dashboard',
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomizeScreen())),
              icon: const Icon(Icons.tune, color: SD.textDim, size: 20),
            ),
          ]),
          if (layout.showGauge) RpmGauge(rpm: e.rpm, rpmMax: cfg.rpmMax, rpmLimit: cfg.rpmLimit),
          // Demo toggle: FT is the default; demo only when the user asks for it.
          // The simulator already is test data, so it offers "leave" instead.
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: link.simulated
                ? OutlinedButton.icon(
                    onPressed: link.disconnect,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Sair do simulador'),
                  )
                : cfg.demo
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: SD.yellow, foregroundColor: Colors.black),
                    onPressed: () => link.setDemo(false),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('Sair do demo (voltar à FT)'),
                  )
                : OutlinedButton.icon(
                    onPressed: () => link.setDemo(true),
                    icon: const Icon(Icons.play_circle_outline),
                    label: const Text('Ativar demo'),
                  ),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      const _PanelPicker(),
      const SizedBox(height: 14),
      // Customizable values (order, size and visibility chosen in "Personalizar")
      ChannelGrid(engine: e, config: cfg, items: layout.items, hideEmpty: layout.hideEmpty),
      if (!link.isLive) ...[
        const SizedBox(height: 14),
        const Text('Aguardando dados da Dash…',
            textAlign: TextAlign.center, style: TextStyle(color: SD.textFaint)),
      ],
    ];
  }

  // -------------------------------------------------------- not connected
  List<Widget> _onboarding(BuildContext context, DashLink link) {
    final connecting = link.state == LinkState.connecting;
    return [
      Material(
        color: SD.surface,
        borderRadius: BorderRadius.circular(SD.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(SD.radius),
          onTap: connecting ? null : () => showDeviceSheet(context),
          child: SizedBox(
            height: 210,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (connecting)
                const SizedBox(width: 64, height: 64, child: CircularProgressIndicator(strokeWidth: 4))
              else
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: SD.textDim, width: 5)),
                  child: const Icon(Icons.add, size: 48, color: SD.textDim),
                ),
              const SizedBox(height: 18),
              Text(
                connecting ? 'Conectando a ${link.deviceName ?? 'Dash'}…' : 'Adicionar dispositivo',
                style: const TextStyle(color: SD.textDim, fontSize: 20),
              ),
              if (!connecting && link.savedName != null) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () => link.connect(link.savedAddress!, link.savedName!),
                  icon: const Icon(Icons.bluetooth_searching, size: 18),
                  label: Text('Reconectar ${link.savedName}'),
                ),
              ],
            ]),
          ),
        ),
      ),
      if (!connecting) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: link.connectSimulator,
          icon: const Icon(Icons.science_outlined),
          label: const Text('Testar sem ESP32 (simulador)'),
        ),
      ],
      if (link.state == LinkState.error && link.lastError != null) ...[
        const SizedBox(height: 10),
        Text(link.lastError!, textAlign: TextAlign.center, style: const TextStyle(color: SD.red)),
      ],
      const SizedBox(height: 16),
      ClipRRect(
        borderRadius: BorderRadius.circular(SD.radius),
        child: Container(
          color: SD.surface,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _HeroArt(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 26),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
                Text('Controle sua Dash pelo App', style: TextStyle(color: SD.textDim, fontSize: 19)),
                SizedBox(height: 20),
                _Step(icon: Icons.build_circle_outlined,
                    text: 'Grave o firmware no ESP32 e ligue o GPIO25 na entrada RCA (AV IN) do DVD'),
                _Step(icon: Icons.bluetooth_connected,
                    text: 'Pareie o "ESP32-FT" em Configurações > Bluetooth do Android'),
                _Step(icon: Icons.add_circle_outline,
                    text: "Toque em 'Adicionar dispositivo' acima e escolha a sua Dash"),
                _Step(icon: Icons.speed, text: 'RPM, TPS e temperatura ao vivo aqui e na tela do carro'),
              ]),
            ),
          ]),
        ),
      ),
    ];
  }
}

/// Ready-made full-screen landscape panels: tap one to open it with the phone lying down.
class _PanelPicker extends StatelessWidget {
  const _PanelPicker();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text('PAINÉIS TELA CHEIA',
                style: TextStyle(color: SD.textDim, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1)),
          ),
          TextButton.icon(
            onPressed: () async {
              final id = await lastPanelId() ?? panelModels.first.id;
              if (context.mounted) await openFullscreenPanel(context, id);
            },
            icon: const Icon(Icons.fullscreen),
            label: const Text('Abrir'),
          ),
        ]),
        const Text('Deite o celular. Deslize para trocar de painel, toque para ver os controles.',
            style: TextStyle(color: SD.textFaint, fontSize: 12)),
        const SizedBox(height: 10),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: panelModels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final m = panelModels[i];
              return Material(
                color: SD.surfaceHigh,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openFullscreenPanel(context, m.id),
                  child: SizedBox(
                    width: 150,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(m.icon, color: SD.accent),
                        const SizedBox(height: 4),
                        Text(m.name, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
                        Text(m.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: SD.textFaint, fontSize: 11)),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _DeviceBar extends StatelessWidget {
  final DashLink link;
  const _DeviceBar({required this.link});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(Icons.memory, color: SD.accent),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(link.deviceName ?? 'Dash', style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
            Text('Vídeo ${link.config.video} · shift ${link.config.rpmLimit} rpm',
                style: const TextStyle(color: SD.textFaint, fontSize: 12)),
          ]),
        ),
        IconButton(
          tooltip: 'Desconectar',
          onPressed: link.disconnect,
          icon: const Icon(Icons.link_off, color: SD.textDim),
        ),
      ]),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  final String source; // FT | SEM FT | DEMO
  const _SourceBadge({required this.source});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (source) {
      'FT' => ('FUELTECH CAN', SD.green),
      'DEMO' => ('DEMO', SD.yellow),
      'SIM' => ('SIMULADOR', SD.accent),
      _ => ('SEM SINAL FT', SD.red),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
      child: Text(label,
          style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1)),
    );
  }
}

class _Step extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Step({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: SD.textDim, size: 32),
        const SizedBox(width: 20),
        Expanded(child: Text(text, style: const TextStyle(color: SD.textDim, fontSize: 15.5, height: 1.35))),
      ]),
    );
  }
}

/// Simple vector illustration: a car head unit showing the dashboard.
class _HeroArt extends StatelessWidget {
  const _HeroArt();

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _HeroPainter()));
  }
}

class _HeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    // background gradient
    canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF16323A), Color(0xFF0E1A1E)],
        ).createShader(Offset.zero & s),
    );
    // dashboard silhouette
    final dash = Path()
      ..moveTo(0, s.height * 0.62)
      ..quadraticBezierTo(s.width * 0.5, s.height * 0.38, s.width, s.height * 0.62)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(dash, Paint()..color = const Color(0xFF22262C));

    // head unit screen
    final screen = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.6), width: s.width * 0.42, height: s.height * 0.46),
      const Radius.circular(8),
    );
    canvas.drawRRect(screen, Paint()..color = const Color(0xFF07090B));
    canvas.drawRRect(
        screen,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = SD.accent.withValues(alpha: 0.6));

    // mini gauge on the screen
    final c = Offset(s.width / 2 - s.width * 0.08, s.height * 0.64);
    final r = s.height * 0.14;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(rect, 2.6, 4.2, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = SD.accent.withValues(alpha: 0.25));
    canvas.drawArc(rect, 2.6, 2.9, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = SD.accent);
    // bars on the right of the screen
    for (var i = 0; i < 3; i++) {
      final y = s.height * 0.5 + i * 12.0;
      final x = s.width / 2 + s.width * 0.03;
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, y, s.width * 0.1, 5), const Radius.circular(3)),
          Paint()..color = SD.textFaint);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, y, s.width * (0.04 + i * 0.025), 5), const Radius.circular(3)),
          Paint()..color = [SD.accent, SD.yellow, SD.green][i]);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
