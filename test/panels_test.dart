import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speeddash/screens/fullscreen_panel.dart';
import 'package:speeddash/services/dash_link.dart';

void main() {
  const engine = EngineData(rpm: 6800, tps: 87.5, temp: 104, can: {
    'map': 1.42, 'oil': 4.8, 'fuel': 3.0, 'batt': 13.9, 'lambda': 0.82, 'gear': 3, 'speed': 142,
    'ign': 22.5, 'airT': 35, 'oilT': 98, 'injA': 9.1, 'egt': 820, 'twoStep': 1, 'cut': 1,
  });

  // Phone lying down: 2400x1080 at 2.625 dpr is ~914x411 logical.
  for (final size in const [Size(914, 411), Size(640, 360)]) {
    for (final m in panelModels) {
      testWidgets('panel ${m.id} fits ${size.width.toInt()}x${size.height.toInt()} without overflow', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Padding(padding: const EdgeInsets.all(14), child: m.render(engine, DashConfig())),
          ),
        ));
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('panel ids are unique', () {
    final ids = panelModels.map((m) => m.id).toSet();
    expect(ids.length, panelModels.length);
  });
}
