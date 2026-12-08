import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final sharedPreferencesProvider = Provider<SharedPreferences?>(
  (ref) => null,
);

final themeModeProvider =
    StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  return ThemeModeNotifier(ref.watch(sharedPreferencesProvider));
});

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  ThemeModeNotifier(this._preferences)
      : super(
          (_preferences?.getBool(_darkModeKey) ?? true)
              ? ThemeMode.dark
              : ThemeMode.light,
        );

  static const _darkModeKey = 'pickapp_dark_mode';

  final SharedPreferences? _preferences;

  Future<void> setDarkMode(bool enabled) async {
    final prefs = _preferences ?? await SharedPreferences.getInstance();
    final saved = await prefs.setBool(_darkModeKey, enabled);
    if (!saved) {
      throw StateError('Could not save the appearance setting.');
    }
    state = enabled ? ThemeMode.dark : ThemeMode.light;
  }
}
