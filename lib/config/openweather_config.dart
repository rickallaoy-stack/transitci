import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

class OpenWeatherConfig {
  /// Clé injectée au build : --dart-define=OPENWEATHER_API_KEY=xxx
  static const String _envKey = String.fromEnvironment(
    'OPENWEATHER_API_KEY',
    defaultValue: '',
  );

  /// Chemin de l'asset .env embarqué (gitignoré) lu au runtime.
  static const String _assetEnv = 'assets/env/.env';

  static const String _prefsKey = 'openweather_api_key';

  /// Clé effective, par ordre de priorité :
  /// 1. SharedPreferences (saisie runtime éventuelle)
  /// 2. fichier .env embarqué
  /// 3. --dart-define
  static Future<String> get apiKey async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey);
    if (stored != null && stored.isNotEmpty) return stored;

    try {
      final content = await rootBundle.loadString(_assetEnv);
      for (final raw in content.split('\n')) {
        final line = raw.trim();
        if ((line.startsWith('OPENWEATHER_API_KEY') ||
                line.startsWith('OPENWEATHERMAP_API_KEY')) &&
            line.contains('=')) {
          final value = line.split('=').skip(1).join('=').trim();
          final clean = value.length >= 2 &&
                  ((value.startsWith("'") && value.endsWith("'")) ||
                      (value.startsWith('"') && value.endsWith('"')))
              ? value.substring(1, value.length - 1)
              : value;
          if (clean.isNotEmpty) return clean;
        }
      }
    } catch (_) {
      // asset absent ou non renseigné
    }

    return _envKey;
  }

  static Future<void> setApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, key.trim());
  }

  static Future<void> clearApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }
}
