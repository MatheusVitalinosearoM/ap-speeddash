import 'package:flutter_test/flutter_test.dart';
import 'package:speeddash/models/channels.dart';
import 'package:speeddash/services/analog_inputs.dart';
import 'package:speeddash/services/dash_link.dart';

void main() {
  test('two-point scale: volts to bar', () {
    final c = AnalogConfig(name: 'Óleo', unit: 'bar', vMin: 0.5, vMax: 3.0, outMin: 0, outMax: 10);
    expect(c.scale(0.5), closeTo(0, 1e-9));
    expect(c.scale(3.0), closeTo(10, 1e-9));
    expect(c.scale(1.75), closeTo(5, 1e-9));
  });

  test('volts mode passes the voltage through', () {
    final c = AnalogConfig(name: 'Sensor');
    expect(c.scale(1.234), closeTo(1.234, 1e-9));
  });

  test('analog channels use the configured name and unit', () {
    final cfg = AnalogInputs.instance.inputs[0]
      ..name = 'Pressão turbo'
      ..unit = 'bar'
      ..vMin = 0
      ..vMax = 3
      ..outMin = 0
      ..outMax = 3;
    final ch = channelById['an1']!;
    expect(ch.label, 'PRESSÃO TURBO');
    expect(ch.unit, 'bar');
    expect(ch.read(const EngineData(can: {'an1': 1.5})), closeTo(1.5, 1e-9));
    expect(cfg.isBar, isTrue);
  });
}
