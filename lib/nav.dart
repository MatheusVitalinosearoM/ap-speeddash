import 'package:flutter/foundation.dart';

/// Selected bottom tab; any screen can jump to a tab (e.g. REC -> Registros).
final ValueNotifier<int> currentTab = ValueNotifier<int>(0);

const tabDashboard = 0, tabHud = 1, tabRegistros = 2, tabConfig = 3;
