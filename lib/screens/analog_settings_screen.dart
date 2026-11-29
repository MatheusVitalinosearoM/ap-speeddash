import 'package:flutter/material.dart';

import '../services/analog_inputs.dart';
import '../services/dash_link.dart';
import '../theme.dart';

/// Name, unit (V or bar) and scale of the ESP32 analog inputs GPIO33/34/35.
class AnalogSettingsScreen extends StatelessWidget {
  const AnalogSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Entradas analógicas')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _Help(),
            const SizedBox(height: 12),
            for (var i = 0; i < AnalogInputs.pins.length; i++) _InputCard(index: i),
          ],
        ),
      ),
    );
  }
}

class _Help extends StatelessWidget {
  const _Help();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(14)),
      child: const Text(
        'A ESP32 mede de 0 a 3,3 V no pino. Use um divisor de tensão para sensores de 5 V. '
        'Escala: informe dois pontos (tensão no pino e valor mostrado).',
        style: TextStyle(color: SD.textDim, fontSize: 13, height: 1.35),
      ),
    );
  }
}

class _InputCard extends StatefulWidget {
  final int index;
  const _InputCard({required this.index});

  @override
  State<_InputCard> createState() => _InputCardState();
}

class _InputCardState extends State<_InputCard> {
  late final AnalogConfig cfg = AnalogInputs.instance.inputs[widget.index];
  late final _name = TextEditingController(text: cfg.name);
  late final _vMin = TextEditingController(text: _fmt(cfg.vMin));
  late final _vMax = TextEditingController(text: _fmt(cfg.vMax));
  late final _oMin = TextEditingController(text: _fmt(cfg.outMin));
  late final _oMax = TextEditingController(text: _fmt(cfg.outMax));

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';
  static double? _parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    for (final c in [_name, _vMin, _vMax, _oMin, _oMax]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    cfg.name = _name.text.trim().isEmpty ? 'AUX${widget.index + 1}' : _name.text.trim();
    cfg.vMin = _parse(_vMin.text) ?? cfg.vMin;
    cfg.vMax = _parse(_vMax.text) ?? cfg.vMax;
    cfg.outMin = _parse(_oMin.text) ?? cfg.outMin;
    cfg.outMax = _parse(_oMax.text) ?? cfg.outMax;
    AnalogInputs.instance.save();
  }

  /// Switching unit loads a sensible default scale for it.
  void _setUnit(String unit) {
    setState(() {
      cfg.unit = unit;
      if (unit == 'V') {
        cfg..vMin = 0..vMax = 3.3..outMin = 0..outMax = 3.3..decimals = 2;
      } else {
        cfg..vMin = 0.33..vMax = 3.0..outMin = 0..outMax = 10..decimals = 2;
      }
      _vMin.text = _fmt(cfg.vMin);
      _vMax.text = _fmt(cfg.vMax);
      _oMin.text = _fmt(cfg.outMin);
      _oMax.text = _fmt(cfg.outMax);
    });
    AnalogInputs.instance.save();
  }

  Widget _field(TextEditingController c, String label) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(labelText: label, isDense: true),
            onChanged: (_) => _save(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    final pin = AnalogInputs.pins[widget.index];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('AUX${widget.index + 1}', style: TextStyle(color: SD.accent, fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          Text('(GPIO$pin)', style: const TextStyle(color: SD.textFaint, fontSize: 11)),
          const Spacer(),
          // live reading: volts at the pin and scaled value
          ListenableBuilder(
            listenable: link,
            builder: (_, _) {
              final v = link.engine[AnalogInputs.keys[widget.index]];
              final txt = v == null
                  ? 'sem leitura'
                  : '${v.toStringAsFixed(2)} V  =  ${cfg.scale(v).toStringAsFixed(cfg.decimals)} ${cfg.unit}';
              return Text(txt, style: const TextStyle(color: SD.text, fontWeight: FontWeight.w600));
            },
          ),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Nome no painel', isDense: true),
          onChanged: (_) => _save(),
        ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'V', label: Text('Volts')),
            ButtonSegment(value: 'bar', label: Text('Bar')),
          ],
          selected: {cfg.unit},
          onSelectionChanged: (
s) => _setUnit(s.first),
        ),
        const SizedBox(height: 12),
        const Text('Ponto 1', style: TextStyle(color: SD.textDim, fontSize: 12)),
        Row(children: [_field(_vMin, 'Tensão (V)'), _field(_oMin, 'Valor')]),
        const SizedBox(height: 8),
        const Text('Ponto 2', style: TextStyle(color: SD.textDim, fontSize: 12)),
        Row(children: [_field(_vMax, 'Tensão (V)'), _field(_oMax, 'Valor')]),
      ]),
    );
  }
}
