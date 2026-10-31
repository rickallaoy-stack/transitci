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
}
