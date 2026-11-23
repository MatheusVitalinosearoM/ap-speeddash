import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App accent color chosen by the user (Configurações > Cor do app). Saved on the phone.
class AppTheme extends ChangeNotifier {
  AppTheme._();
  static final AppTheme instance = AppTheme._();

  static const defaultAccent = Color(0xFFE31B23); // AP Motorsport red

  /// Ready-made choices; any other color can be typed as #RRGGBB.
  static const presets = <String, Color>{
    'Vermelho AP': Color(0xFFE31B23),
    'Turquesa': Color(0xFF34D6C4),
    'Azul': Color(0xFF4DA3FF),
    'Verde': Color(0xFF3DDC84),
    'Amarelo': Color(0xFFFFC542),
    'Laranja': Color(0xFFFF8A3D),
    'Vermelho': Color(0xFFFF4D5E),
    'Rosa': Color(0xFFFF6FB5),
    'Roxo': Color(0xFFA78BFA),
    'Branco': Color(0xFFE6E7EE),
  };

  Color accent = defaultAccent;

  Future<void> init() async {
    final v = (await SharedPreferences.getInstance()).getInt('app.accent');
    if (v != null) accent = Color(v);
    notifyListeners();
  }

  Future<void> setAccent(Color c) async {
    accent = c;
    notifyListeners();
    (await SharedPreferences.getInstance()).setInt('app.accent', c.toARGB32());
  }
}

/// SpeedDash color palette and theme (dark, automotive).
class SD {
  static const bg = Color(0xFF0A0A0C);
  static const surface = Color(0xFF17171B);
  static const surfaceHigh = Color(0xFF212127);
  static const outline = Color(0xFF2E2E36);
  static const text = Color(0xFFE6E7EE);
  static const textDim = Color(0xFF9497A8);
  static const textFaint = Color(0xFF5C5F70);

  /// User-selected accent (see [AppTheme]); not const, so it can change at runtime.
  static Color get accent => AppTheme.instance.accent;
  static Color get accentDim => Color.lerp(AppTheme.instance.accent, const Color(0xFF0A0A0C), 0.65)!;
  static const green = Color(0xFF3DDC84);
  static const yellow = Color(0xFFFFC542);
  static const red = Color(0xFFFF4D5E);
  static const blue = Color(0xFF4DA3FF);

  static const radius = 20.0;

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.dark,
      surface: surface,
    ).copyWith(primary: accent, onPrimary: Colors.black, error: red);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      dividerTheme: const DividerThemeData(color: outline, thickness: 1, space: 1),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: bg,
        indicatorColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? accent : textFaint,
              size: 28,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              color: s.contains(WidgetState.selected) ? accent : textFaint,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            )),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        thumbColor: accent,
        inactiveTrackColor: outline,
        trackHeight: 4,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
