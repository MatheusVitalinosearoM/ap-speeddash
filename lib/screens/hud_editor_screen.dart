import 'package:flutter/material.dart';

import '../models/channels.dart';
import '../models/custom_hud.dart';
import '../services/dash_link.dart';
import '../services/hud_library.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Visual editor for a personal HUD shown on the car DVD.
///
/// Easy editing: tap an empty square to add a block, tap or drag a block to select and
/// move it; the selected block is edited right below the screen (value, style, color,
/// size, position) with instant preview. "Salvar e enviar" stores it in the phone's HUD
/// library and shows it on the DVD.
class HudEditorScreen extends StatefulWidget {
  final SavedHud hud;
  const HudEditorScreen({super.key, required this.hud});

  @override
  State<HudEditorScreen> createState() => _HudEditorScreenState();
}

class _HudEditorScreenState extends State<HudEditorScreen> {
  final link = DashLink.instance;
  late final TextEditingController _name = TextEditingController(text: widget.hud.name);
  late List<HudWidgetSpec> _widgets = parseHudSpec(widget.hud.spec);
  int? _sel;
  bool _dirty = false;

  // drag state
  int? _dragIndex;
  Offset _dragStartCell = Offset.zero;
  int _dragCol0 = 0, _dragRow0 = 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Color get _accent => hudAccentColor(link.config.accent);

  /// Apply a change to a copy and keep it only if the layout stays valid.
  void _change(void Function(HudWidgetSpec w) edit, {int? index}) {
    final i = index ?? _sel;
    if (i == null) return;
    final candidate = [for (final w in _widgets) w.copy()];
    edit(candidate[i]);
    final err = validateHud(candidate);
    if (err != null) {
      showSnack(context, err);
      return;
    }
    setState(() {
      _widgets = candidate;
      _dirty = true;
    });
  }

  (int, int)? _cellAt(Offset local, Size size) {
    final x = local.dx * 320 / size.width, y = local.dy * 240 / size.height;
    final col = ((x - hudX0) / hudCellW).floor(), row = ((y - hudY0) / hudCellH).floor();
    if (col < 0 || col >= hudCols || row < 0 || row >= hudRows) return null;
    return (col, row);
  }

  void _tap(Offset local, Size size) {
    final cell = _cellAt(local, size);
    if (cell == null) return;
    final (col, row) = cell;
    final i = _widgets.indexWhere((w) => w.covers(col, row));
    if (i >= 0) {
      setState(() => _sel = i);
      return;
    }
    if (_widgets.length >= hudMaxWidgets) {
      showSnack(context, 'Máximo de $hudMaxWidgets blocos');
      return;
    }
    // new block: first channel not used yet
    final used = _widgets.map((w) => w.ch).toSet();
    final ch = allChannels.firstWhere((c) => !used.contains(c.id), orElse: () => allChannels.first).id;
    setState(() {
      _widgets.add(HudWidgetSpec(ch, col, row, 1, 1, HudStyle.number));
      _sel = _widgets.length - 1;
      _dirty = true;
    });
  }

  void _panStart(DragStartDetails d, Size size) {
    final cell = _cellAt(d.localPosition, size);
    if (cell == null) return;
    final i = _widgets.indexWhere((w) => w.covers(cell.$1, cell.$2));
    if (i < 0) return;
    setState(() => _sel = i);
    _dragIndex = i;
    _dragStartCell = Offset(cell.$1.toDouble(), cell.$2.toDouble());
    _dragCol0 = _widgets[i].col;
    _dragRow0 = _widgets[i].row;
  }

  void _panUpdate(DragUpdateDetails d, Size size) {
    final i = _dragIndex;
    if (i == null) return;
    final cell = _cellAt(d.localPosition, size);
    if (cell == null) return;
    final dc = cell.$1 - _dragStartCell.dx.toInt(), dr = cell.$2 - _dragStartCell.dy.toInt();
    final w = _widgets[i];
    final col = (_dragCol0 + dc).clamp(0, hudCols - w.w), row = (_dragRow0 + dr).clamp(0, hudRows - w.h);
    if (col == w.col && row == w.row) return;
    final candidate = [for (final x in _widgets) x.copy()];
    candidate[i]
      ..col = col
      ..row = row;
    if (validateHud(candidate) == null) {
      setState(() {
        _widgets = candidate;
        _dirty = true;
      });
    }
  }

  Future<void> _saveAndSend() async {
    final err = validateHud(_widgets);
    if (err != null) {
      showSnack(context, err);
      return;
    }
    final h = SavedHud(
      id: widget.hud.id,
      name: _name.text.trim().isEmpty ? 'Meu HUD' : _name.text.trim(),
      spec: hudSpecString(_widgets),
    );
    await HudLibrary.instance.put(h);
    if (link.isConnected) {
      await link.send('/hudc set ${h.spec}');
      await HudLibrary.instance.markActive(h);
    }
    setState(() => _dirty = false);
    if (!mounted) return;
    showSnack(context, link.isConnected ? '"${h.name}" salvo e enviado para o DVD' : '"${h.name}" salvo (conecte para enviar)');
  }

  @override
  Widget build(BuildContext context) {
    final sel = _sel != null && _sel! < _widgets.length ? _widgets[_sel!] : null;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: SD.surface,
            title: const Text('Sair sem salvar?'),
            content: const Text('As mudanças neste HUD serão perdidas.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Continuar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sair')),
            ],
          ),
        );
        if (leave == true && context.mounted) {
          setState(() => _dirty = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Editar HUD'),
          actions: [
            PopupMenuButton<String>(
              color: SD.surfaceHigh,
              onSelected: (v) => setState(() {
                _widgets = v == 'clear' ? [] : parseHudSpec(defaultHudSpec);
                _sel = null;
                _dirty = true;
              }),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'default', child: Text('Começar do padrão')),
                PopupMenuItem(value: 'clear', child: Text('Limpar tudo')),
              ],
            ),
          ],
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          TextField(
            controller: _name,
            onChanged: (_) => _dirty = true,
            decoration: const InputDecoration(
              labelText: 'Nome do HUD',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          const Text('Toque num quadrado vazio para adicionar. Toque ou arraste um bloco para mexer nele.',
              style: TextStyle(color: SD.textDim, fontSize: 13)),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: LayoutBuilder(builder: (context, box) {
              final size = Size(box.maxWidth, box.maxHeight);
              return GestureDetector(
                onTapUp: (d) => _tap(d.localPosition, size),
                onPanStart: (d) => _panStart(d, size),
                onPanUpdate: (d) => _panUpdate(d, size),
                onPanEnd: (_) => _dragIndex = null,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CustomPaint(
                    size: size,
                    painter: CustomHudPainter(
                      widgets: _widgets,
                      accent: _accent,
                      selected: _sel,
                      showGrid: true,
                      rpmMax: link.config.rpmMax,
                      rpmLimit: link.config.rpmLimit,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(height: 6),
          Text('${_widgets.length}/$hudMaxWidgets blocos${_dirty ? ' · não salvo' : ''}',
              style: TextStyle(color: _dirty ? SD.yellow : SD.textFaint, fontSize: 12.5)),
          const SizedBox(height: 10),
          if (sel == null)
            const SectionCard(
              child: Text('Nenhum bloco selecionado.', style: TextStyle(color: SD.textFaint)),
            )
          else
            _BlockPanel(
              key: ValueKey(_sel),
              block: sel,
              onChange: _change,
              onDelete: () => setState(() {
                _widgets.removeAt(_sel!);
                _sel = null;
                _dirty = true;
              }),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _saveAndSend,
            icon: const Icon(Icons.send_to_mobile),
            label: const Text('Salvar e enviar para o DVD'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          ),
          const SizedBox(height: 8),
          const Text('Dica: ligue o modo demo na Dashboard para ver os valores se mexendo no DVD.',
              style: TextStyle(color: SD.textFaint, fontSize: 12)),
        ]),
      ),
    );
  }
}

/// Inline controls for the selected block: every change previews instantly.
class _BlockPanel extends StatelessWidget {
  final HudWidgetSpec block;
  final void Function(void Function(HudWidgetSpec w) edit, {int? index}) onChange;
  final VoidCallback onDelete;
  const _BlockPanel({super.key, required this.block, required this.onChange, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    Widget iconBtn(IconData icon, String tip, VoidCallback onTap) => IconButton.filledTonal(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: Icon(icon, size: 20),
        );

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: block.ch,
              isExpanded: true,
              dropdownColor: SD.surfaceHigh,
              decoration: const InputDecoration(labelText: 'Valor', border: OutlineInputBorder(), isDense: true),
              items: [
                for (final c in allChannels)
                  DropdownMenuItem(
                    value: c.id,
                    child: Text(c.unit.isEmpty ? c.label : '${c.label} (${c.unit})', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => v == null ? null : onChange((w) => w.ch = v),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Remover bloco',
            color: SD.red,
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
          ),
        ]),
        const SizedBox(height: 12),
        SegmentedButton<HudStyle>(
          showSelectedIcon: false,
          segments: [for (final s in HudStyle.values) ButtonSegment(value: s, label: Text(hudStyleNames[s]!))],
          selected: {block.style},
          onSelectionChanged: (s) => onChange((w) {
            w.style = s.first;
            if (w.style == HudStyle.arc) {
              // the arc needs room: grow to 2 x 2 when there is space
              if (w.w < 2 && w.col + 2 <= hudCols) w.w = 2;
              if (w.h < 2 && w.row + 2 <= hudRows) w.h = 2;
            }
          }),
        ),
        const SizedBox(height: 12),
        const Text('Cor do bloco', style: TextStyle(color: SD.textDim, fontSize: 12.5)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _ColorDot(
            color: null,
            selected: block.color == 0,
            onTap: () => onChange((w) => w.color = 0),
          ),
          for (var k = 1; k <= hudAccents.length; k++)
            _ColorDot(
              color: hudBlockColor(k),
              selected: block.color == k,
              onTap: () => onChange((w) => w.color = k),
            ),
        ]),
        const SizedBox(height: 12),
        // Wrap instead of Row: never overflows on narrow phones or large font settings
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, runSpacing: 4, children: [
          SizedBox(
            width: 62,
            child: Text('Tamanho ${block.w}×${block.h}',
                style: const TextStyle(color: SD.textDim, fontSize: 12.5)),
          ),
          iconBtn(Icons.remove, 'Mais estreito', () => onChange((w) => w.w = (w.w - 1).clamp(1, hudCols))),
          iconBtn(Icons.add, 'Mais largo', () => onChange((w) => w.w = w.w + 1)),
          iconBtn(Icons.unfold_less, 'Mais baixo', () => onChange((w) => w.h = (w.h - 1).clamp(1, hudRows))),
          iconBtn(Icons.unfold_more, 'Mais alto', () => onChange((w) => w.h = w.h + 1)),
        ]),
        const SizedBox(height: 6),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, runSpacing: 4, children: [
          const SizedBox(width: 62, child: Text('Mover', style: TextStyle(color: SD.textDim, fontSize: 12.5))),
          iconBtn(Icons.arrow_back, 'Esquerda', () => onChange((w) => w.col -= 1)),
          iconBtn(Icons.arrow_upward, 'Cima', () => onChange((w) => w.row -= 1)),
          iconBtn(Icons.arrow_downward, 'Baixo', () => onChange((w) => w.row += 1)),
          iconBtn(Icons.arrow_forward, 'Direita', () => onChange((w) => w.col += 1)),
        ]),
      ]),
    );
  }
}

class _ColorDot extends StatelessWidget {
  final Color? color; // null = follow the HUD accent
  final bool selected;
  final VoidCallback onTap;
  const _ColorDot({required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color ?? SD.surfaceHigh,
          border: Border.all(color: selected ? Colors.white : SD.outline, width: selected ? 3 : 1),
        ),
        child: color == null ? const Icon(Icons.auto_awesome, size: 16, color: SD.textDim) : null,
      ),
    );
  }
}
