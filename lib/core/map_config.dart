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
    bool navigationMode = false,
  }) async {
    final palette = ExplorerTheme.paletteFor(ambience);
    final style = await rootBundle.loadString('assets/map_style/explorer.json');
    final replacements = <String, String>{
      '{{MAPTILER_API_KEY}}': Uri.encodeQueryComponent(_mapTilerKey),
      '{{MAP_BACKGROUND}}': palette.background,
      '{{MAP_LAND}}': palette.land,
      '{{MAP_LANDUSE}}': palette.landUse,
      '{{MAP_VEGETATION}}': palette.vegetation,
      '{{MAP_FOREST}}': palette.forest,
      '{{MAP_SPORT}}': palette.sport,
      '{{MAP_BEACH}}': palette.beach,
      '{{MAP_WATER}}': palette.water,
      '{{MAP_WATERWAY}}': palette.waterway,
      '{{MAP_ROAD_CASING}}': palette.roadCasing,
      '{{MAP_ROAD}}': palette.road,
      '{{MAP_ROAD_MOTORWAY}}': palette.roadMotorway,
      '{{MAP_ROAD_MOTORWAY_CASING}}': palette.roadMotorwayCasing,
      '{{MAP_ROAD_PRIMARY}}': palette.roadPrimary,
      '{{MAP_ROAD_PRIMARY_CASING}}': palette.roadPrimaryCasing,
      '{{MAP_ROAD_SECONDARY}}': palette.roadSecondary,
      '{{MAP_ROAD_RESIDENTIAL}}': palette.roadResidential,
      '{{MAP_ROAD_PEDESTRIAN}}': palette.roadPedestrian,
      '{{MAP_ROAD_RAIL}}': palette.roadRail,
      '{{MAP_ROAD_RAIL_DASH}}': palette.roadRailDash,
      '{{MAP_BRIDGE_CASING}}': palette.bridgeCasing,
      '{{MAP_BUILDING}}': palette.building,
      '{{MAP_BUILDING_LOW}}': palette.buildingLow,
      '{{MAP_BUILDING_MID}}': palette.buildingMid,
      '{{MAP_BUILDING_HIGH}}': palette.buildingHigh,
      '{{MAP_BUILDING_OUTLINE}}': palette.buildingOutline,
      '{{MAP_LABEL}}': palette.label,
      '{{MAP_HALO}}': palette.halo,
    };

    var resolvedStyle = style;
    for (final entry in replacements.entries) {
      resolvedStyle = resolvedStyle.replaceAll(entry.key, entry.value);
    }
    final styleJson = jsonDecode(resolvedStyle) as Map<String, dynamic>;
    final layers = styleJson['layers'] as List;
    if (!includeBuildings) {
      layers.removeWhere(
        (layer) => layer is Map && layer['id'] == 'explorer-buildings-3d',
      );
    } else if (navigationMode) {
      for (final layer in layers) {
        if (layer is Map<String, dynamic> &&
            layer['id'] == 'explorer-buildings-3d') {
          final paint = layer['paint'] as Map<String, dynamic>?;
          if (paint != null) {
            paint['fill-extrusion-opacity'] = const [
              'interpolate',
              ['linear'],
              ['zoom'],
              13.8,
              0.0,
              14.6,
              0.24,
              16.0,
              0.44,
              17.5,
              0.52,
            ];
            paint['fill-extrusion-height'] = const [
              'interpolate',
              ['linear'],
              ['zoom'],
              13.8,
              0,
              15.8,
              [
                'min',
                [
                  '*',
                  [
                    'coalesce',
                    ['to-number', ['get', 'render_height']],
                    9,
                  ],
                  0.7,
                ],
                55,
              ],
            ];
          }
        }
      }
    }
    return jsonEncode(styleJson);
  }

  static const String defaultCenter = '5.3600,-4.0083';
  static const double defaultZoom = 13;
}
