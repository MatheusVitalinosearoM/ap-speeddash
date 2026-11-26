import 'package:flutter/material.dart';

import '../models/channels.dart';
import '../services/dash_link.dart';
import '../services/panel_slots.dart';
import '../theme.dart';
import 'fullscreen_panel.dart';

/// Pick which value goes in each field of one full-screen panel.
class PanelCustomizeScreen extends StatelessWidget {
  final PanelModel model;
  const PanelCustomizeScreen({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final slots = PanelSlots.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text('Personalizar ${model.name}'),
        actions: [
          TextButton(onPressed: () => slots.reset(model.id), child: const Text('Padrão')),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([slots, DashLink.instance]),
          builder: (context, _) {
            final current = model.current;
            return ListView(padding: const EdgeInsets.all(16), children: [
              PanelPreview(model: model, live: true),
              const SizedBox(height: 16),
              for (var i = 0; i < current.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('${model.id}-$i-${current[i]}'),
                    initialValue: current[i],
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText: i < model.slotLabels.length ? model.slotLabels[i] : 'Campo ${i + 1}',
                        isDense: true),
                    items: [
                      for (final ch in allChannels)
                        DropdownMenuItem(
                          value: ch.id,
                          child: Text(ch.unit.isEmpty ? ch.label : '${ch.label} (${ch.unit})'),
                        ),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      final next = List.of(current)..[i] = id;
                      slots.set(model.id, next);
                    },
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => openFullscreenPanel(context, model.id),
                icon: const Icon(Icons.fullscreen),
                label: const Text('Abrir em tela cheia'),
              ),
              const SizedBox(height: 8),
              const Text('Escolha o que aparece em cada mostrador, inclusive os relógios grandes e a marcha.',
                  style: TextStyle(color: SD.textFaint, fontSize: 12)),
            ]);
          },
        ),
      ),
    );
  }
}
