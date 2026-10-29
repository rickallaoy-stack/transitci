import 'dart:convert';

import 'package:flutter/services.dart';
import 'theme/explorer_theme.dart';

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

  static Future<String> loadExplorerStyle(
    ExplorerAmbience ambience, {
    bool includeBuildings = true,
  }) async {
    final palette = ExplorerTheme.paletteFor(ambience);
    final style = await rootBundle.loadString('assets/map_style/explorer.json');
    final replacements = <String, String>{
      '{{MAPTILER_API_KEY}}': Uri.encodeQueryComponent(_mapTilerKey),
      '{{MAP_BACKGROUND}}': palette.background,
      '{{MAP_LAND}}': palette.land,
      '{{MAP_LANDUSE}}': palette.landUse,
      '{{MAP_VEGETATION}}': palette.vegetation,
      '{{MAP_WATER}}': palette.water,
      '{{MAP_WATERWAY}}': palette.waterway,
      '{{MAP_ROAD_CASING}}': palette.roadCasing,
      '{{MAP_ROAD}}': palette.road,
      '{{MAP_BUILDING}}': palette.building,
      '{{MAP_LABEL}}': palette.label,
      '{{MAP_HALO}}': palette.halo,
    };

    var resolvedStyle = style;
    for (final entry in replacements.entries) {
      resolvedStyle = resolvedStyle.replaceAll(entry.key, entry.value);
    }
    final styleJson = jsonDecode(resolvedStyle) as Map<String, dynamic>;
    if (!includeBuildings) {
      (styleJson['layers'] as List).removeWhere(
        (layer) => layer is Map && layer['id'] == 'explorer-buildings-3d',
      );
    }
    return jsonEncode(styleJson);
  }

  static const String defaultCenter = '5.3600,-4.0083';
  static const double defaultZoom = 13;
}
