import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nav.dart';
import 'screens/dashboard_screen.dart';
import 'screens/logs_screen.dart';
import 'screens/panel_screen.dart';
import 'screens/settings_screen.dart';
import 'services/dash_layout.dart';
import 'services/dash_link.dart';
import 'services/data_logger.dart';
import 'services/hud_library.dart';
import 'theme.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: SD.bg,
  ));
  await AppTheme.instance.init();
  await DashLink.instance.init();
  await DataLogger.instance.init();
  await DashLayout.instance.init();
  await HudLibrary.instance.init();
  runApp(const SpeedDashApp());
}

class SpeedDashApp extends StatelessWidget {
  const SpeedDashApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole theme when the user picks another app color.
    return ListenableBuilder(
      listenable: AppTheme.instance,
      builder: (_, _) => MaterialApp(
        title: 'AP SpeedDash',
        debugShowCheckedModeBanner: false,
        theme: SD.theme(),
        home: const HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _pages = [DashboardScreen(), PanelScreen(), LogsScreen(asTab: true), SettingsScreen()];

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
