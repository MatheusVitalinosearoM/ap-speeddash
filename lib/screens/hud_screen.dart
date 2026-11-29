import 'package:flutter/material.dart';

import '../services/dash_layout.dart';
import '../services/dash_link.dart';
import '../services/panel_slots.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/device_sheet.dart';
import '../widgets/rec_bar.dart';
import 'fullscreen_panel.dart';
import 'panel_customize_screen.dart';

/// HUD tab: a list of the full-screen landscape panels. Each card previews a
/// panel and opens it full-screen (phone lying sideways) or lets the user pick
/// what value goes in each display.
class HudScreen extends StatelessWidget {
  const HudScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([link, DashLayout.instance, PanelSlots.instance]),
      builder: (context, _) => Column(children: [
        DashHeader(link: link, showRec: true),
        Expanded(
          // REC button floats fixed over the tab; the list gets extra bottom
          // padding so the last card is never hidden behind it.
          child: Stack(children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
              // HUD screen = connection bar + previews of the full-screen panels.
              children: [
                if (link.isConnected)
                  _DeviceBar(link: link)
                else
                  _ConnectBar(link: link),
                const SizedBox(height: 14),
                for (final m in panelModels) _PanelCard(model: m),
              ],
            ),
            const Positioned(right: 20, bottom: 18, child: RecFab()),
          ]),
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
        _SourceBadge(source: link.source),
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
  final String source; // FT | SEM FT | DEMO | SIM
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

/// Compact "not connected" bar: add a device, reconnect, or start the simulator.
class _ConnectBar extends StatelessWidget {
  final DashLink link;
  const _ConnectBar({required this.link});

  @override
  Widget build(BuildContext context) {
    final connecting = link.state == LinkState.connecting;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: connecting ? null : () => showDeviceSheet(context),
              icon: connecting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.bluetooth),
              label: Text(connecting ? 'Conectando…' : 'Conectar Dash'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: connecting ? null : link.connectSimulator,
              icon: const Icon(Icons.science_outlined),
              label: const Text('Simulador'),
            ),
          ),
        ]),
        if (!connecting && link.savedName != null)
          TextButton.icon(
            onPressed: () => link.connect(link.savedAddress!, link.savedName!),
            icon: const Icon(Icons.bluetooth_searching, size: 18),
            label: Text('Reconectar ${link.savedName}'),
          ),
        if (link.state == LinkState.error && link.lastError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(link.lastError!, textAlign: TextAlign.center, style: const TextStyle(color: SD.red)),
          ),
      ]),
    );
  }
}

/// One full-screen panel in the list: preview, name, customize and open.
class _PanelCard extends StatelessWidget {
  final PanelModel model;
  const _PanelCard({required this.model});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: SD.surface,
        borderRadius: BorderRadius.circular(SD.radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(SD.radius),
          onTap: () => openFullscreenPanel(context, model.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 4),
            child: Column(children: [
              PanelPreview(model: model),
              Row(children: [
                const SizedBox(width: 6),
                Icon(model.icon, color: SD.accent, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(model.name, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
                    Text(model.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: SD.textFaint, fontSize: 12)),
                  ]),
                ),
                IconButton(
                  tooltip: 'Personalizar campos',
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => PanelCustomizeScreen(model: model))),
                  icon: const Icon(Icons.tune, color: SD.textDim),
                ),
                IconButton(
                  tooltip: 'Abrir em tela cheia',
                  onPressed: () => openFullscreenPanel(context, model.id),
                  icon: Icon(Icons.fullscreen, color: SD.accent),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
