import 'package:flutter/material.dart';

import '../models/channels.dart';
import '../services/dash_layout.dart';
import '../theme.dart';

/// Choose which values appear on the Dashboard, their order and size.
class CustomizeScreen extends StatelessWidget {
  const CustomizeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = DashLayout.instance;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Personalizar dashboard'),
        actions: [
          TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: SD.surface,
                  title: const Text('Voltar ao padrão?'),
                  content: const Text('Restaura a ordem, os tamanhos e os itens visíveis.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurar')),
                  ],
                ),
              );
              if (ok == true) layout.reset();
            },
            child: const Text('Padrão'),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: layout,
        builder: (context, _) => Column(children: [
          SwitchListTile(
            title: const Text('Tacômetro grande', style: TextStyle(color: SD.text)),
            subtitle: const Text('Arco de RPM com shift light no topo', style: TextStyle(color: SD.textFaint)),
            value: layout.showGauge,
            onChanged: (v) => layout.update(() => layout.showGauge = v),
          ),
          SwitchListTile(
            title: const Text('Ocultar sem sinal', style: TextStyle(color: SD.text)),
            subtitle: const Text('Esconde o que a FuelTech não está enviando', style: TextStyle(color: SD.textFaint)),
            value: layout.hideEmpty,
            onChanged: (v) => layout.update(() => layout.hideEmpty = v),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Text('Segure ☰ e arraste para mudar a ordem. Tamanho: P = 1/3, M = 1/2, G = linha inteira.',
                style: TextStyle(color: SD.textFaint, fontSize: 12.5)),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
              buildDefaultDragHandles: false,
              itemCount: layout.items.length,
              onReorder: layout.reorder,
              itemBuilder: (context, i) {
                final item = layout.items[i];
                final ch = channelById[item.id]!;
                return Container(
                  key: ValueKey(item.id),
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                        child: Icon(Icons.drag_handle, color: SD.textFaint),
                      ),
                    ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(ch.label,
                            style: TextStyle(
                                color: item.visible ? SD.text : SD.textFaint, fontWeight: FontWeight.w700)),
                        Text(ch.unit.isEmpty ? (ch.id == 'gear' ? 'marcha' : 'liga/desliga') : ch.unit,
                            style: const TextStyle(color: SD.textFaint, fontSize: 12)),
                      ]),
                    ),
                    SegmentedButton<TileSize>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: TileSize.small, label: Text('P')),
                        ButtonSegment(value: TileSize.medium, label: Text('M')),
                        ButtonSegment(value: TileSize.large, label: Text('G')),
                      ],
                      selected: {item.size},
                      onSelectionChanged: item.visible
                          ? (s) => layout.update(() => item.size = s.first)
                          : null,
                    ),
                    Switch(value: item.visible, onChanged: (v) => layout.update(() => item.visible = v)),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
