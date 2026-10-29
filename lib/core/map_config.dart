class MapConfig {
  /// Client-side MapTiler token. Restrict it by application and quota.
  /// Supply locally with --dart-define=MAPTILER_API_KEY=...
  static const String _mapTilerKey = String.fromEnvironment(
    'MAPTILER_API_KEY',
    defaultValue: '',
  );

  static String get mapTilerKey => _mapTilerKey;

  static String get styleUrl =>
      'https://api.maptiler.com/maps/dataviz/style.json?key=$_mapTilerKey';

  static String get styleUrlDark =>
      'https://api.maptiler.com/maps/dataviz-dark/style.json?key=$_mapTilerKey';

  static String get styleUrlHybrid =>
      'https://api.maptiler.com/maps/hybrid/style.json?key=$_mapTilerKey';

  static String get styleUrlSatellite =>
      'https://api.maptiler.com/maps/satellite/style.json?key=$_mapTilerKey';

  static String get styleUrlAuto {
    final hour = DateTime.now().hour;
    return hour >= 6 && hour < 18 ? styleUrlHybrid : styleUrlDark;
  }

  static const String defaultCenter = '5.3600,-4.0083';
  static const double defaultZoom = 13;
}
