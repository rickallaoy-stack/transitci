import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/explorer_theme.dart';

class SettingsService {
  static const _keyAutoTheme = 'auto_theme';
  static const _keyNightMode = 'night_mode';
  static const _keyAmbienceMode = 'explorer_ambience_mode';
  static const _keyExplorerGraphicsQuality = 'explorer_graphics_quality';

  /// Source de vérité unique partagée entre l'accueil, la navigation et les
  /// réglages pour éviter toute désynchronisation du mode d'ambiance.
  static final ValueNotifier<ExplorerAmbienceMode> ambienceModeNotifier =
      ValueNotifier<ExplorerAmbienceMode>(ExplorerAmbienceMode.auto);

  /// Source de vérité unique pour la qualité graphique (Élevée / Auto / Économe).
  static final ValueNotifier<ExplorerGraphicsQuality> graphicsQualityNotifier =
      ValueNotifier<ExplorerGraphicsQuality>(ExplorerGraphicsQuality.auto);

  static Future<ExplorerAmbienceMode> getAmbienceMode() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_keyAmbienceMode);
    if (stored != null) {
      final parsed = ExplorerAmbienceMode.values.firstWhere(
        (m) => m.name == stored,
        orElse: () => ExplorerAmbienceMode.auto,
      );
      ambienceModeNotifier.value = parsed;
      return parsed;
    }

    // Migration depuis l'ancien réglage booléen `night_mode` :
    // clé absente → Auto ; true → Nuit ; false → Jour.
    final legacyNight = prefs.getBool(_keyNightMode);
    final migrated = switch (legacyNight) {
      true => ExplorerAmbienceMode.night,
      false => ExplorerAmbienceMode.day,
      null => ExplorerAmbienceMode.auto,
    };
    await prefs.setString(_keyAmbienceMode, migrated.name);
    await prefs.remove(_keyNightMode);
    await prefs.remove(_keyAutoTheme);
    ambienceModeNotifier.value = migrated;
    return migrated;
  }

  static Future<void> setAmbienceMode(ExplorerAmbienceMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAmbienceMode, mode.name);
    await prefs.remove(_keyNightMode);
    await prefs.remove(_keyAutoTheme);
    ambienceModeNotifier.value = mode;
  }

  /// Façade rétrocompatible pour les écrans secondaires encore binaires.
  static Future<bool> getNightMode({DateTime? now}) async {
    final mode = await getAmbienceMode();
    return mode.resolve(now) == ExplorerAmbience.night;
  }

  static Future<void> setNightMode(bool value) async {
    await setAmbienceMode(
      value ? ExplorerAmbienceMode.night : ExplorerAmbienceMode.day,
    );
  }

  static Future<ExplorerGraphicsQuality> getExplorerGraphicsQuality() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_keyExplorerGraphicsQuality);
    final parsed = ExplorerGraphicsQuality.values.firstWhere(
      (quality) => quality.name == value,
      orElse: () => ExplorerGraphicsQuality.auto,
    );
    graphicsQualityNotifier.value = parsed;
    return parsed;
  }

  static Future<void> setExplorerGraphicsQuality(
    ExplorerGraphicsQuality quality,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyExplorerGraphicsQuality, quality.name);
    graphicsQualityNotifier.value = quality;
  }
}
