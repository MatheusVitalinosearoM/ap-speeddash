import 'package:flutter/foundation.dart';

/// Selected bottom tab; any screen can jump to a tab (e.g. REC -> Registros).
final ValueNotifier<int> currentTab = ValueNotifier<int>(0);

const tabDashboard = 0, tabRegistros = 1, tabConfig = 2;
