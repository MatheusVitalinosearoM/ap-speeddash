import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nav.dart';
import 'screens/auth/login_screen.dart';
import 'services/analog_inputs.dart';
import 'services/panel_slots.dart';
import 'screens/auth/splash_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/hud_screen.dart';
import 'screens/logs_screen.dart';
import 'screens/settings_screen.dart';
import 'services/auth_service.dart';
import 'services/dash_layout.dart';
import 'services/dash_link.dart';
import 'services/data_logger.dart';
import 'services/hud_library.dart';
import 'theme.dart';
import 'widgets/onboarding.dart';
import 'widgets/rename_dash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: SD.bg,
  ));
  await AppTheme.instance.init(); // theme first, so the splash already has the right colors
  runApp(const SpeedDashApp());
}

/// Starts every service while the splash is on screen (at least ~1.4 s so the
/// brand animation is seen, never blocking longer than the real work).
Future<void> boot() async {
  final minSplash = Future<void>.delayed(const Duration(milliseconds: 1400));
  await auth.init();
  await DataLogger.instance.init();
  await DashLayout.instance.init();
  await HudLibrary.instance.init();
  await AnalogInputs.instance.init();
  await PanelSlots.instance.init();
  await DashLink.instance.init(); // last: may auto-connect to the saved Dash
  await minSplash;
}

class SpeedDashApp extends StatefulWidget {
  const SpeedDashApp({super.key});
  @override
  State<SpeedDashApp> createState() => _SpeedDashAppState();
}

class _SpeedDashAppState extends State<SpeedDashApp> with WidgetsBindingObserver {
  late final Future<void> _boot = boot();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Session: remember when the app was last used; coming back after too long asks for login.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) unawaited(auth.touch());
    if (s == AppLifecycleState.resumed) unawaited(auth.checkExpiry());
  }

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole theme when the user picks another app color.
    return ListenableBuilder(
      listenable: AppTheme.instance,
      builder: (_, _) => MaterialApp(
        title: 'AP SpeedDash',
        debugShowCheckedModeBanner: false,
        theme: SD.theme(),
        home: FutureBuilder<void>(
          future: _boot,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const SplashScreen();
            // Signed in (or guest) -> app; otherwise -> login. Reacts to sign-in/out.
            return ListenableBuilder(
              listenable: auth,
              builder: (_, _) => (auth.isSignedIn || auth.isGuest)
                  ? const OnboardingHost(child: FirstNamingPrompt(child: HomeShell()))
                  : const LoginScreen(),
            );
          },
        ),
      ),
    );
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _pages = [DashboardScreen(), HudScreen(), LogsScreen(asTab: true), SettingsScreen()];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: currentTab,
      builder: (context, tab, _) => Scaffold(
        // Only the visible tab is built: hidden tabs do not rebuild on every telemetry update.
        body: SafeArea(child: KeyedSubtree(key: ValueKey(tab), child: _pages[tab])),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => currentTab.value = i,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.speed), label: 'Dashboard'),
            NavigationDestination(icon: Icon(Icons.dashboard_customize), label: 'HUD'),
            NavigationDestination(icon: Icon(Icons.insert_chart_outlined), label: 'Registros'),
            NavigationDestination(icon: Icon(Icons.settings), label: 'Configurações'),
          ],
        ),
      ),
    );
  }
}
