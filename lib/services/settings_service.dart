import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/explorer_theme.dart';

class SettingsService {
  static const _keyAutoTheme = 'auto_theme';
  static const _keyExplorerGraphicsQuality = 'explorer_graphics_quality';

  static Future<bool> getAutoTheme() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAutoTheme) ?? false; // défaut : OFF
  }

  static Future<void> setAutoTheme(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoTheme, value);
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
