import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/explorer_theme.dart';

class SettingsService {
  static const _keyAutoTheme = 'auto_theme';
  static const _keyNightMode = 'night_mode';
  static const _keyExplorerGraphicsQuality = 'explorer_graphics_quality';

  static Future<bool> getNightMode() async {
    final prefs = await SharedPreferences.getInstance();
    final storedMode = prefs.getBool(_keyNightMode);
    if (storedMode != null) return storedMode;

    // Migrate the previous automatic switch to the mode visible right now.
    final wasAutomatic = prefs.getBool(_keyAutoTheme) ?? false;
    final hour = DateTime.now().hour;
    final migratedMode = wasAutomatic && (hour >= 19 || hour < 6);
    await prefs.setBool(_keyNightMode, migratedMode);
    await prefs.remove(_keyAutoTheme);
    return migratedMode;
  }

  static Future<void> setNightMode(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNightMode, value);
    await prefs.remove(_keyAutoTheme);
  }

  static Future<ExplorerGraphicsQuality> getExplorerGraphicsQuality() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_keyExplorerGraphicsQuality);
    return ExplorerGraphicsQuality.values.firstWhere(
      (quality) => quality.name == value,
      orElse: () => ExplorerGraphicsQuality.auto,
    );
  }

  static Future<void> setExplorerGraphicsQuality(
    ExplorerGraphicsQuality quality,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyExplorerGraphicsQuality, quality.name);
  }
}
