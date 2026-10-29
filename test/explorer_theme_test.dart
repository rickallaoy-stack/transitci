import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/core/theme/explorer_theme.dart';

void main() {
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
}
