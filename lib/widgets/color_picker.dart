import 'package:flutter/material.dart';

import '../theme.dart';

/// Wide palette + #RRGGBB field. Returns "#rrggbb" or null when cancelled.
Future<String?> pickColorHex(BuildContext context, {Color? initial}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ColorPickerSheet(initial: initial ?? SD.accent),
  );
}

String colorToHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Color? hexToColor(String s) {
  final t = s.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(t)) return null;
  return Color(0xFF000000 | int.parse(t, radix: 16));
}

class _ColorPickerSheet extends StatefulWidget {
  final Color initial;
  const _ColorPickerSheet({required this.initial});
  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  late Color _color = widget.initial;
  late final TextEditingController _hex = TextEditingController(text: colorToHex(widget.initial));

  // 12 hues x 3 lightness levels
  static final List<Color> _palette = [
    for (final l in [0.75, 0.55, 0.40])
      for (var h = 0; h < 360; h += 30) HSLColor.fromAHSL(1, h.toDouble(), 0.9, l).toColor(),
    const Color(0xFFFFFFFF),
    const Color(0xFFBDBDBD),
    const Color(0xFF7B7B7B),
  ];

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _set(Color c) => setState(() {
        _color = c;
        _hex.text = colorToHex(c);
      });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Escolher cor', style: TextStyle(color: SD.text, fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in _palette)
              GestureDetector(
                onTap: () => _set(c),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: c.toARGB32() == _color.toARGB32() ? Colors.white : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(10)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _hex,
                decoration: const InputDecoration(labelText: 'Código (#RRGGBB)', border: OutlineInputBorder(), isDense: true),
                onChanged: (v) {
                  final c = hexToColor(v);
                  if (c != null) setState(() => _color = c);
                },
              ),
            ),
          ]),
          const SizedBox(height: 16),
          OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, colorToHex(_color)), child: const Text('Usar cor')),
          ]),
        ]),
      ),
    );
  }
}
