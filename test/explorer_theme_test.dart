import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:transit_ci/core/theme/explorer_theme.dart';
import 'package:transit_ci/core/map_config.dart';
import 'package:transit_ci/services/settings_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ExplorerTheme', () {
    test('switches ambience at the Abidjan day and night boundaries', () {
      expect(
        ExplorerTheme.ambienceAt(DateTime.utc(2026, 1, 1, 12)),
        ExplorerAmbience.day,
      );
      expect(
        ExplorerTheme.ambienceAt(DateTime.utc(2026, 1, 1, 18)),
        ExplorerAmbience.twilight,
      );
      expect(
        ExplorerTheme.ambienceAt(DateTime.utc(2026, 1, 1, 22)),
        ExplorerAmbience.night,
      );
    });

    test('provides the same centralized palette for each ambience', () {
      expect(
        ExplorerTheme.paletteFor(ExplorerAmbience.day).water,
        ExplorerTheme.day.water,
      );
      expect(
        ExplorerTheme.paletteFor(ExplorerAmbience.twilight).label,
        ExplorerTheme.twilight.label,
      );
      expect(
        ExplorerTheme.paletteFor(ExplorerAmbience.night).background,
        ExplorerTheme.night.background,
      );
    });
  });

  test('graphics quality labels and defaults cover every option', () {
    expect(ExplorerGraphicsQuality.values, hasLength(3));
    expect(ExplorerGraphicsQuality.auto.label, 'Auto');
    expect(ExplorerGraphicsQuality.high.label, isNotEmpty);
    expect(ExplorerGraphicsQuality.economical.description, isNotEmpty);
  });

  test('night mode is an explicit persisted day/night choice', () async {
    SharedPreferences.setMockInitialValues({});

    expect(await SettingsService.getNightMode(), isFalse);
    await SettingsService.setNightMode(true);
    expect(await SettingsService.getNightMode(), isTrue);
    await SettingsService.setNightMode(false);
    expect(await SettingsService.getNightMode(), isFalse);
  });

  test('immersive day and night styles keep 3D buildings until 2D is chosen',
      () async {
    final day = jsonDecode(await MapConfig.loadExplorerStyle(
      ExplorerAmbience.day,
    )) as Map<String, dynamic>;
    final night = jsonDecode(await MapConfig.loadExplorerStyle(
      ExplorerAmbience.night,
    )) as Map<String, dynamic>;
    final flat = jsonDecode(await MapConfig.loadExplorerStyle(
      ExplorerAmbience.night,
      includeBuildings: false,
    )) as Map<String, dynamic>;

    bool has3DBuildings(Map<String, dynamic> style) =>
        (style['layers'] as List).any(
          (layer) => layer['id'] == 'explorer-buildings-3d',
        );

    expect(has3DBuildings(day), isTrue);
    expect(has3DBuildings(night), isTrue);
    expect(has3DBuildings(flat), isFalse);
    expect(day['layers'][0]['paint']['background-color'],
        isNot(night['layers'][0]['paint']['background-color']));
  });

  test('road hierarchy resolves all placeholders across day, twilight and night',
      () async {
    const expectedRoadLayers = [
      'explorer-roads-pedestrian',
      'explorer-roads-rail',
      'explorer-roads-rail-dash',
      'explorer-roads-residential-casing',
      'explorer-roads-residential',
      'explorer-roads-secondary-casing',
      'explorer-roads-secondary',
      'explorer-roads-primary-casing',
      'explorer-roads-primary',
      'explorer-roads-motorway-casing',
      'explorer-roads-motorway',
      'explorer-bridges-casing',
      'explorer-bridges-fill',
    ];

    for (final ambience in ExplorerAmbience.values) {
      final raw = await MapConfig.loadExplorerStyle(ambience);
      expect(raw, isNot(contains('{{')));

      final style = jsonDecode(raw) as Map<String, dynamic>;
      final layerIds = (style['layers'] as List)
          .map((layer) => (layer as Map<String, dynamic>)['id'] as String)
          .toList();

      for (final id in expectedRoadLayers) {
        expect(layerIds, contains(id));
      }
      expect(layerIds.indexOf('explorer-buildings-3d'),
          lessThan(layerIds.indexOf('explorer-roads-pedestrian')));
      expect(layerIds.indexOf('explorer-bridges-fill'),
          lessThan(layerIds.indexOf('explorer-road-labels')));
    }
  });

  test('terrain layers, filtered road labels, and subtle navigation buildings',
      () async {
    final explorer = jsonDecode(
      await MapConfig.loadExplorerStyle(ExplorerAmbience.day),
    ) as Map<String, dynamic>;
    final nav = jsonDecode(
      await MapConfig.loadExplorerStyle(
        ExplorerAmbience.day,
        navigationMode: true,
      ),
    ) as Map<String, dynamic>;

    Map<String, dynamic> findLayer(Map<String, dynamic> style, String id) =>
        (style['layers'] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((l) => l['id'] == id);

    expect(findLayer(explorer, 'explorer-forest')['filter'], contains('wood'));
    expect(findLayer(explorer, 'explorer-sand-beach')['filter'], contains('sand'));
    expect(findLayer(explorer, 'explorer-sport-pitch')['filter'], contains('pitch'));
    expect(findLayer(explorer, 'explorer-buildings-footprint')['minzoom'], 13.5);

    final roadLabels = findLayer(explorer, 'explorer-road-labels');
    expect(roadLabels['minzoom'], greaterThanOrEqualTo(14.5));
    expect(jsonEncode(roadLabels['filter']), contains('primary'));
    expect(jsonEncode(roadLabels['filter']), isNot(contains('minor')));

    final explorerOpacity =
        findLayer(explorer, 'explorer-buildings-3d')['paint']['fill-extrusion-opacity']
            as List;
    final navOpacity =
        findLayer(nav, 'explorer-buildings-3d')['paint']['fill-extrusion-opacity']
            as List;
    expect((navOpacity.last as num), lessThan(explorerOpacity.last as num));
  });
}
