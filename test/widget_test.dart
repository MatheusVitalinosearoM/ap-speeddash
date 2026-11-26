import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:speeddash/services/analog_inputs.dart';
import 'package:speeddash/models/user_profile.dart';
import 'package:speeddash/screens/auth/login_screen.dart';
import 'package:speeddash/services/auth_service.dart';
import 'package:speeddash/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speeddash/models/custom_hud.dart';
import 'package:speeddash/screens/customize_screen.dart';
import 'package:speeddash/screens/hud_editor_screen.dart';
import 'package:speeddash/screens/logs_screen.dart';
import 'package:speeddash/screens/dashboard_screen.dart';
import 'package:speeddash/screens/panel_screen.dart';
import 'package:speeddash/screens/settings_screen.dart';
import 'package:speeddash/widgets/rec_bar.dart';
import 'package:speeddash/services/hud_library.dart';
import 'package:speeddash/widgets/channel_tile.dart';
import 'package:speeddash/models/channels.dart';
import 'package:speeddash/services/dash_layout.dart';
import 'package:speeddash/services/dash_link.dart';
import 'package:speeddash/services/data_logger.dart';

void main() {
  test('DashLink starts disconnected with default dashboard config', () {
    final link = DashLink.instance;
    expect(link.isConnected, isFalse);
    expect(link.config.rpmLimit, 6500);
    expect(link.config.rpmMax, 8000);
    expect(link.config.tempAlert, 100);
  });

  test('LogSample survives a CSV round trip', () {
    final day = DateTime(2026, 11, 22, 16, 30, 5);
    final s = LogSample(12, day, 5400, 62.5, 91.0, 'DEMO');
    final back = LogSample.fromCsv(s.toCsv(), day)!;
    expect(back.t, 12);
    expect(back.rpm, 5400);
    expect(back.tps, 62.5);
    expect(back.temp, 91.0);
    expect(back.source, 'DEMO');
    expect(back.time, day);
  });

  test('LogSample keeps FuelTech CAN extras and reads old CSV rows', () {
    final day = DateTime(2026, 11, 22, 17, 0, 0);
    final s = LogSample(3, day, 4200, 50, 90.5, 'FT',
        can: {'map': 1.2, 'oil': 4.5, 'batt': 13.8, 'lambda': 0.95, 'egt': 812, 'dutyA': 63.4});
    final back = LogSample.fromCsv(s.toCsv(), day)!;
    expect(back.source, 'FT');
    expect(back.map, 1.2);
    expect(back.oilPress, 4.5);
    expect(back.fuelPress, isNull);
    expect(back.battery, 13.8);
    expect(back.lambda, 0.95);
    expect(back.can['egt'], 812);
    expect(back.can['dutyA'], 63.4);
    // v1.2 rows (5 CAN columns) still load
    final v12 = LogSample.fromCsv('7,17:00:07,5000,33.3,91.2,FT,1.15,4.2,3.1,13.9,0.987', day)!;
    expect(v12.map, 1.15);
    expect(v12.lambda, 0.987);
    expect(v12.tps, 33.3);
    // rows written by v1.1.0 (no extras) still load
    final old = LogSample.fromCsv('5,17:00:05,3000,20.0,85.0,DEMO', day)!;
    expect(old.rpm, 3000);
    expect(old.map, isNull);
  });

  test('LogStats computes max, average and time over limits', () {
    final t0 = DateTime(2026, 11, 22, 16, 0, 0);
    final samples = [
      LogSample(0, t0, 1000, 10, 80, 'CEL'),
      LogSample(1, t0, 7000, 100, 101, 'CEL'),
      LogSample(2, t0, 4000, 40, 95, 'CEL'),
    ];
    final st = LogStats.compute(samples, rpmLimit: 6500, tempAlert: 100);
    expect(st.samples, 3);
    expect(st.durationS, 3);
    expect(st.rpmMax, 7000);
    expect(st.rpmAvg, 4000);
    // averages keep decimals (no rounding)
    final st2 = LogStats.compute([
      LogSample(0, t0, 1000, 10.5, 80.2, 'FT'),
      LogSample(1, t0, 1001, 11.0, 80.3, 'FT'),
    ], rpmLimit: 6500, tempAlert: 100);
    expect(st2.rpmAvg, 1000.5);
    expect(st2.tpsAvg, closeTo(10.75, 1e-9));
    expect(st2.tempAvg, closeTo(80.25, 1e-9));
    expect(st.tpsMax, 100);
    expect(st.tempMax, 101);
    expect(st.tempMin, 80);
    expect(st.secondsOverShift, 1);
    expect(st.secondsOverTemp, 1);
  });

  test('LogStatsAccumulator matches LogStats.compute', () {
    final t0 = DateTime(2026, 11, 22, 16, 0, 0);
    final samples = [
      for (var i = 0; i < 500; i++) LogSample(i, t0, 800 + (i * 37) % 7000, (i * 7 % 100).toDouble(), 70 + i % 40, 'FT'),
    ];
    final acc = LogStatsAccumulator(rpmLimit: 6500, tempAlert: 100);
    samples.forEach(acc.add);
    final a = acc.stats, b = LogStats.compute(samples, rpmLimit: 6500, tempAlert: 100);
    expect(a.toJson(), b.toJson());
  });

  test('Every CAN key has a dashboard channel and defaults show TPS/temp', () {
    for (final k in canDataKeys) {
      expect(channelById.containsKey(k), isTrue, reason: k);
    }
    final d = DashLayout.defaults();
    expect(d.firstWhere((i) => i.id == 'tps').visible, isTrue);
    expect(d.firstWhere((i) => i.id == 'temp').size, TileSize.medium);
    expect(d.length, allChannels.length);
  });

  testWidgets('ChannelGrid renders every channel at all sizes without overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3; // 360 x 800 logical, a common phone
    addTearDown(tester.view.reset);
    final e = EngineData(rpm: 7123, tps: 87.6, temp: 104.3, can: {for (final k in [...canDataKeys, ...AnalogInputs.keys]) k: 1234.567});
    for (final size in TileSize.values) {
      final items = [for (final c in allChannels) DashItem(c.id, size: size)];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ChannelGrid(engine: e, config: DashConfig(), items: items, hideEmpty: true),
          ),
        ),
      ));
      expect(tester.takeException(), isNull, reason: 'size $size');
      expect(find.byType(ChannelTile), findsNWidgets(allChannels.length));
    }
  });

  testWidgets('CustomizeScreen toggles and reorders', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: CustomizeScreen()));
    expect(tester.takeException(), isNull);
    expect(find.text('Tacômetro grande'), findsOneWidget);
    DashLayout.instance.reorder(0, 2);
    await tester.pump();
    expect(tester.takeException(), isNull);
    DashLayout.instance.reset();
  });

  test('Custom HUD spec: round trip and the same validation rules as the firmware', () {
    final w = parseHudSpec(defaultHudSpec);
    expect(w.length, 7);
    expect(hudSpecString(w), defaultHudSpec);
    expect(validateHud(w), isNull);
    // overlap (same spec the ESP32 rejected in the bench test)
    expect(validateHud(parseHudSpec('rpm,0,0,3,1,0;tps,2,0,2,1,0')), isNotNull);
    // out of the 4x4 grid
    expect(validateHud(parseHudSpec('rpm,3,0,2,1,0')), isNotNull);
    // unknown channel is dropped by the parser
    expect(parseHudSpec('xyz,0,0,1,1,0'), isEmpty);
    // too many widgets
    final many = [for (var i = 0; i < 11; i++) HudWidgetSpec('tps', i % 4, i ~/ 4, 1, 1, HudStyle.number)];
    expect(validateHud(many), isNotNull);
  });

  testWidgets('HUD editor renders the default layout', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final hud = SavedHud(id: 't1', name: 'Teste', spec: defaultHudSpec);
    await tester.pumpWidget(MaterialApp(home: HudEditorScreen(hud: hud)));
    expect(tester.takeException(), isNull);
    expect(find.text('Salvar e enviar para o DVD'), findsOneWidget);
    expect(find.textContaining('7/10 blocos'), findsOneWidget);
    expect(find.text('Nenhum bloco selecionado.'), findsOneWidget);
    // tapping the RPM block selects it and shows the inline panel (no layout errors)
    final canvas = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is CustomHudPainter);
    await tester.tapAt(tester.getTopLeft(canvas) + const Offset(60, 60));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Cor do bloco'), findsOneWidget);
    expect(find.text('Mover'), findsOneWidget);
  });

  testWidgets('HUD tab and Registros tab render on a phone without layout errors', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await HudLibrary.instance.init();
    await HudLibrary.instance.put(SavedHud(id: 'x', name: 'Meu HUD de teste', spec: defaultHudSpec));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PanelScreen())));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('MEUS HUDS'), findsOneWidget);
    expect(find.text('Meu HUD de teste'), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: LogsScreen(asTab: true)));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('REC button floats only on the Dashboard tab', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: DashboardScreen())));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(RecFab), findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PanelScreen())));
    await tester.pump();
    expect(find.byType(RecFab), findsNothing);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SettingsScreen())));
    await tester.pump();
    expect(find.byType(RecFab), findsNothing);
  });

  test('Local auth: sign up, sign out, sign in, wrong password and duplicate e-mail', () async {
    SharedPreferences.setMockInitialValues({});
    final a = LocalAuthService();
    await a.init();
    expect(a.isSignedIn, isFalse);
    final p = UserProfile(name: 'Mateus Teste', email: 'Mateus@Exemplo.com', carBrand: 'Volkswagen', carModel: 'Gol');
    await a.signUp(p, 'segredo1');
    expect(a.isSignedIn, isTrue);
    expect(a.currentUser!.email, 'mateus@exemplo.com');
    await a.signOut();
    expect(a.isSignedIn, isFalse);
    await expectLater(a.signIn('mateus@exemplo.com', 'errada'), throwsA(isA<AuthException>()));
    await a.signIn('MATEUS@exemplo.com', 'segredo1');
    expect(a.currentUser!.carLabel, 'Volkswagen Gol');
    await expectLater(a.signUp(UserProfile(name: 'Outro', email: 'mateus@exemplo.com'), '123456'),
        throwsA(isA<AuthException>()));
    // session survives an app restart
    final b = LocalAuthService();
    await b.init();
    expect(b.currentUser?.name, 'Mateus Teste');
  });

  test('Session expires after the idle period and asks for login again', () async {
    SharedPreferences.setMockInitialValues({});
    var clock = DateTime(2026, 11, 1, 10);
    final a = LocalAuthService()..now = (() => clock);
    await a.init();
    await a.signUp(UserProfile(name: 'Teste', email: 't@t.com'), 'segredo1');
    expect(a.sessionDays, 7);
    // 6 days later: still signed in (and the clock is refreshed)
    clock = clock.add(const Duration(days: 6));
    expect(await a.checkExpiry(), isFalse);
    expect(a.isSignedIn, isTrue);
    // another 8 days idle: expired
    clock = clock.add(const Duration(days: 8));
    final b = LocalAuthService()..now = (() => clock);
    await b.init(); // app opened again
    expect(b.isSignedIn, isFalse);
    expect(b.sessionExpired, isTrue);
    expect(b.lastEmail, 't@t.com');
    // "never" keeps the session
    await b.signIn('t@t.com', 'segredo1');
    await b.setSessionDays(0);
    clock = clock.add(const Duration(days: 400));
    expect(await b.checkExpiry(), isFalse);
    expect(b.isSignedIn, isTrue);
  });

  test('Lottie animations are valid', () async {
    for (final f in ['assets/lottie/loading.json', 'assets/lottie/success.json']) {
      final bytes = File(f).readAsBytesSync();
      final comp = await LottieComposition.fromBytes(bytes);
      expect(comp.duration.inMilliseconds, greaterThan(0), reason: f);
    }
  });

  testWidgets('Login and sign-up screens render on a phone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(theme: SD.theme(), home: const LoginScreen()));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Criar conta'), findsOneWidget);
    await tester.tap(find.text('Criar conta'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Seus dados'), findsOneWidget);
    // step validation blocks an empty form
    await tester.tap(find.text('Continuar'));
    await tester.pump();
    expect(find.text('Informe seu nome.'), findsOneWidget);
  });

  test('Every ready-made model has a valid editable template', () {
    for (final e in hudTemplates.entries) {
      expect(validateHud(parseHudSpec(e.value)), isNull, reason: 'model ${e.key}');
      expect(parseHudSpec(e.value), isNotEmpty, reason: 'model ${e.key}');
    }
  });

  test('Grid models are valid layouts and round-trip like the firmware', () {
    expect(gridModels.length, 6);
    for (final g in gridModels) {
      final w = parseHudSpec(g.spec);
      expect(validateHud(w), isNull, reason: g.title);
      expect(hudSpecString(w), g.spec, reason: g.title); // same string the ESP32 echoes back
      expect(g.spec.length, lessThan(300), reason: g.title); // fits the firmware command buffer
    }
    expect(parseHudSpec(gridModels.last.spec).first.style, HudStyle.seg7);
    expect(seg7Text('rpm', 5400), '5400');
    expect(seg7Text('tps', 62.3), '62');
    expect(seg7Text('lambda', 0.876), '0.876');
    expect(seg7Text('gear', 0), 'N');
  });

  testWidgets('Editor shows the 5 block styles on a phone and paints LEDs / 7 seg', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final hud = SavedHud(id: 'r', name: 'Retro', spec: gridModels.last.spec);
    await tester.pumpWidget(MaterialApp(home: HudEditorScreen(hud: hud)));
    final canvas = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is CustomHudPainter);
    await tester.tapAt(tester.getTopLeft(canvas) + const Offset(60, 60));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('7 seg'), findsOneWidget);
    expect(find.text('LEDs'), findsOneWidget);
  });

  test('Block color and HUD accent colors', () {
    final w = parseHudSpec('rpm,0,0,2,2,2,8')..addAll(parseHudSpec('tps,2,0,1,1,0')); // 7th field optional
    expect(w[0].color, 8);
    expect(w[1].color, 0);
    expect(hudSpecString(w), 'rpm,0,0,2,2,2,8;tps,2,0,1,1,0,0');
    expect(hudBlockColor(0), isNull);
    expect(hudBlockColor(8), hudAccents['vermelho']);
    expect(hudAccentColor('#ff8800').toARGB32(), 0xFFFF8800);
    expect(hudAccentColor('rosa'), hudAccents['rosa']);
  });

  test('HUD library keeps saved HUDs bounded and removable', () async {
    SharedPreferences.setMockInitialValues({});
    final lib = HudLibrary.instance;
    await lib.init();
    for (var i = 0; i < HudLibrary.maxHuds + 3; i++) {
      await lib.put(SavedHud(id: 'h$i', name: 'H$i', spec: defaultHudSpec));
    }
    expect(lib.huds.length, HudLibrary.maxHuds);
    final last = lib.huds.last;
    await lib.markActive(last);
    expect(lib.activeId, last.id);
    await lib.remove(last);
    expect(lib.activeId, isNull);
    expect(lib.huds.length, HudLibrary.maxHuds - 1);
  });

  test('Layout already on the DVD is imported once into the library', () async {
    SharedPreferences.setMockInitialValues({});
    final lib = HudLibrary.instance;
    await lib.init();
    const dvd = 'rpm,0,0,2,2,2;tps,2,0,2,1,1;injA,2,1,2,1,1;map,0,2,1,2,0;lambda,1,2,3,1,1;oil,1,3,1,1,0';
    await lib.importFromDvd(dvd);
    await lib.importFromDvd(dvd); // no duplicate
    expect(lib.huds.length, 1);
    expect(lib.huds.first.name, 'HUD do DVD');
    await lib.importFromDvd(defaultHudSpec); // default layout is not imported
    expect(lib.huds.length, 1);
  });

  test('DashLink keeps telemetry out of the log unless enabled', () {
    final link = DashLink.instance;
    expect(link.logDataLines, isFalse);
  });

  test('Bluetooth name validation matches the firmware rule', () {
    expect(DashLink.validateDeviceName('AP-Opala'), isNull);
    expect(DashLink.validateDeviceName('  '), isNotNull);
    expect(DashLink.validateDeviceName('a' * 25), isNotNull);
    expect(DashLink.validateDeviceName('Fusca Ônix'), isNotNull); // accent
  });

  test('Suggested Bluetooth name comes from the car model', () {
    expect(DashLink.suggestName('Gol'), 'AP-Gol');
    expect(DashLink.suggestName('Civic Si'), 'AP-Civic-Si');
    expect(DashLink.suggestName('Ônix Plus'), 'AP-Onix-Plus');
    expect(DashLink.suggestName(''), 'AP-SpeedDash');
    expect(DashLink.suggestName(null), 'AP-SpeedDash');
    expect(DashLink.suggestName('Um modelo com nome bem comprido demais').length, 24);
    for (final m in ['Gol', 'Ônix Plus', 'Fiat 147 / Spazio']) {
      expect(DashLink.validateDeviceName(DashLink.suggestName(m)), isNull, reason: m);
    }
  });

  test('formatDuration and formatClock', () {
    expect(formatDuration(5), '05s');
    expect(formatDuration(125), '02m 05s');
    expect(formatDuration(3725), '1h 02m 05s');
    expect(formatClock(3725), '01:02:05');
  });
}
