import 'package:flutter/services.dart' show rootBundle;

class MapConfig {
  static const String _assetEnv = 'assets/env/.env';
  static const String _envKey = String.fromEnvironment(
    'MAPTILER_API_KEY',
    defaultValue: '',
  );

  static String _mapTilerKey = '';

  static String get mapTilerKey => _mapTilerKey;

  static String get styleUrl =>
      'https://api.maptiler.com/maps/dataviz/style.json?key=$_mapTilerKey';

  static String get styleUrlDark =>
      'https://api.maptiler.com/maps/dataviz-dark/style.json?key=$_mapTilerKey';

  static const String defaultCenter = '5.3600,-4.0083';
  static const double defaultZoom = 13;

  static Future<void> init() async {
    _mapTilerKey = _envKey;
    if (_mapTilerKey.isNotEmpty) return;

    try {
      final content = await rootBundle.loadString(_assetEnv);
      for (final raw in content.split('\n')) {
        final line = raw.trim();
        if (line.startsWith('MAPTILER_API_KEY') && line.contains('=')) {
          final value = line.split('=').skip(1).join('=').trim();
          final clean = value.length >= 2 &&
                  ((value.startsWith("'") && value.endsWith("'")) ||
                      (value.startsWith('"') && value.endsWith('"')))
              ? value.substring(1, value.length - 1)
              : value;
          if (clean.isNotEmpty) {
            _mapTilerKey = clean;
            return;
          }
        }
      }
    } catch (_) {
      // asset absent ou non renseigné
    }
  }
}