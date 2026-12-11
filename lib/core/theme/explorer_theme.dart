import 'package:flutter/material.dart';

enum ExplorerAmbience { day, twilight, night }

enum ExplorerAmbienceMode { auto, day, twilight, night }

enum ExplorerGraphicsQuality { auto, high, economical }

class ExplorerMapPalette {
  const ExplorerMapPalette({
    required this.background,
    required this.land,
    required this.landUse,
    required this.vegetation,
    required this.forest,
    required this.sport,
    required this.beach,
    required this.water,
    required this.waterway,
    required this.roadCasing,
    required this.road,
    required this.roadMotorway,
    required this.roadMotorwayCasing,
    required this.roadPrimary,
    required this.roadPrimaryCasing,
    required this.roadSecondary,
    required this.roadResidential,
    required this.roadPedestrian,
    required this.roadRail,
    required this.roadRailDash,
    required this.bridgeCasing,
    required this.building,
    required this.buildingLow,
    required this.buildingMid,
    required this.buildingHigh,
    required this.buildingOutline,
    required this.label,
    required this.halo,
  });

  final String background;
  final String land;
  final String landUse;
  final String vegetation;
  final String forest;
  final String sport;
  final String beach;
  final String water;
  final String waterway;
  final String roadCasing;
  final String road;
  final String roadMotorway;
  final String roadMotorwayCasing;
  final String roadPrimary;
  final String roadPrimaryCasing;
  final String roadSecondary;
  final String roadResidential;
  final String roadPedestrian;
  final String roadRail;
  final String roadRailDash;
  final String bridgeCasing;
  final String building;
  final String buildingLow;
  final String buildingMid;
  final String buildingHigh;
  final String buildingOutline;
  final String label;
  final String halo;
}

/// Single source of visual tokens for the original TransitCI explorer look.
class ExplorerTheme {
  ExplorerTheme._();

  static const Color lagoon = Color(0xFF18AFC0);
  static const Color lagoonDeep = Color(0xFF087E8B);
  static const Color leaf = Color(0xFF30A878);
  static const Color leafDeep = Color(0xFF176B4D);
  static const Color mango = Color(0xFFF5A742);
  static const Color ink = Color(0xFF16343B);
  static const Color paper = Color(0xFFF5FBF8);
  static const Color nightInk = Color(0xFF10252E);
  static const Color nightSurface = Color(0xFF193641);
  static const Color nightLabel = Color(0xFFE7F5F2);
  static const Color routeWalking = Color(0xFF30A878);
  static const Color routeBus = Color(0xFF238FC2);
  static const Color routeMinibus = Color(0xFF30A878);
  static const Color routeTaxi = Color(0xFFE69A35);
  static const Color routeBoat = Color(0xFF18AFC0);
  static const Color routeTrain = Color(0xFF8066C9);
  static const Color danger = Color(0xFFB83F3C);

  static const double radiusSmall = 12;
  static const double radiusCard = 20;
  static const double radiusSheet = 30;
  static const double hitTarget = 48;
  static const double mapButtonSize = 52;
  static const double mapPanelHorizontal = 18;
  static const double maxAnimatedMapMarkers = 40;
  static const Duration motionFast = Duration(milliseconds: 180);
  static const Duration motionStandard = Duration(milliseconds: 320);
  static const Duration motionAmbient = Duration(milliseconds: 1400);
  static const Duration ambientCheckInterval = Duration(minutes: 5);
  static const Duration avatarInterpolation = Duration(milliseconds: 850);
  static const String arenaConcept = 'Relais';

  /// Plages horaires fixes d'Abidjan (UTC / GMT+0 toute l'année),
  /// exprimées en minutes depuis minuit UTC.
  static const int dawnStartMinutesUtc = 5 * 60 + 30; // 05:30 — aube
  static const int dayStartMinutesUtc = 6 * 60 + 30; // 06:30 — plein jour
  static const int duskStartMinutesUtc = 17 * 60 + 30; // 17:30 — coucher
  static const int nightStartMinutesUtc = 19 * 60; // 19:00 — nuit

  static const ExplorerMapPalette day = ExplorerMapPalette(
    background: '#E6EAE6',
    land: '#ECEFEB',
    landUse: '#E2E6E1',
    vegetation: '#B8DDB0',
    forest: '#89BF88',
    sport: '#9FD49B',
    beach: '#EFE0B9',
    water: '#5FC7D8',
    waterway: '#33AFC4',
    roadCasing: '#C5CDD2',
    road: '#FFFFFF',
    roadMotorway: '#F4C47C',
    roadMotorwayCasing: '#C8924C',
    roadPrimary: '#FFF0C2',
    roadPrimaryCasing: '#CFB67B',
    roadSecondary: '#FFFFFF',
    roadResidential: '#FFFFFF',
    roadPedestrian: '#809986',
    roadRail: '#758891',
    roadRailDash: '#ECEFEB',
    bridgeCasing: '#7E8A91',
    building: '#BAC6D1',
    buildingLow: '#CDD5DC',
    buildingMid: '#BAC6D1',
    buildingHigh: '#9FB2C2',
    buildingOutline: '#B1BCC6',
    label: '#183640',
    halo: '#FFFFFF',
  );

  static const ExplorerMapPalette twilight = ExplorerMapPalette(
    background: '#E2CBB0',
    land: '#ECD6BA',
    landUse: '#DFC3A5',
    vegetation: '#97AC74',
    forest: '#688456',
    sport: '#87A269',
    beach: '#F2CA85',
    water: '#3D7F99',
    waterway: '#2B6A85',
    roadCasing: '#AD8D74',
    road: '#FFF6E8',
    roadMotorway: '#F3A252',
    roadMotorwayCasing: '#A9612A',
    roadPrimary: '#FFD285',
    roadPrimaryCasing: '#C48E48',
    roadSecondary: '#FFF6E8',
    roadResidential: '#FFF3E2',
    roadPedestrian: '#8C7265',
    roadRail: '#76666B',
    roadRailDash: '#ECD6BA',
    bridgeCasing: '#6D544C',
    building: '#B0887D',
    buildingLow: '#C8A392',
    buildingMid: '#B0887D',
    buildingHigh: '#8D6A70',
    buildingOutline: '#9B786F',
    label: '#3B2624',
    halo: '#FFF0D6',
  );

  static const ExplorerMapPalette night = ExplorerMapPalette(
    background: '#11222A',
    land: '#162A33',
    landUse: '#1B313B',
    vegetation: '#1E4A3D',
    forest: '#173B31',
    sport: '#245746',
    beach: '#353D3B',
    water: '#0D4655',
    waterway: '#196C80',
    roadCasing: '#0E1C22',
    road: '#587580',
    roadMotorway: '#B58E54',
    roadMotorwayCasing: '#1C2D35',
    roadPrimary: '#839B8F',
    roadPrimaryCasing: '#17272E',
    roadSecondary: '#587580',
    roadResidential: '#3A5460',
    roadPedestrian: '#4B7069',
    roadRail: '#698490',
    roadRailDash: '#11222A',
    bridgeCasing: '#0A161C',
    building: '#385B6D',
    buildingLow: '#2C4957',
    buildingMid: '#385B6D',
    buildingHigh: '#4B768B',
    buildingOutline: '#1E3540',
    label: '#E6F4F1',
    halo: '#0F222A',
  );

  static ExplorerAmbience ambienceAt(DateTime time) {
    final utc = time.toUtc();
    final minutes = utc.hour * 60 + utc.minute;
    if (minutes >= dayStartMinutesUtc && minutes < duskStartMinutesUtc) {
      return ExplorerAmbience.day;
    }
    if ((minutes >= dawnStartMinutesUtc && minutes < dayStartMinutesUtc) ||
        (minutes >= duskStartMinutesUtc && minutes < nightStartMinutesUtc)) {
      return ExplorerAmbience.twilight;
    }
    return ExplorerAmbience.night;
  }

  /// Retourne la nouvelle ambiance si et seulement si elle diffère de [current].
  static ExplorerAmbience? nextAmbienceIfChanged({
    required ExplorerAmbience current,
    required ExplorerAmbienceMode mode,
    DateTime? now,
  }) {
    final next = mode.resolve(now);
    return next == current ? null : next;
  }

  static ExplorerMapPalette paletteFor(ExplorerAmbience ambience) =>
      switch (ambience) {
        ExplorerAmbience.day => day,
        ExplorerAmbience.twilight => twilight,
        ExplorerAmbience.night => night,
      };

  static Color get textOnMap => ink;
  static Color get textOnNightMap => nightLabel;
}

extension ExplorerAmbienceLabel on ExplorerAmbience {
  String get label => switch (this) {
    ExplorerAmbience.day => 'Jour',
    ExplorerAmbience.twilight => 'Crépuscule',
    ExplorerAmbience.night => 'Nuit',
  };

  IconData get icon => switch (this) {
    ExplorerAmbience.day => Icons.light_mode_rounded,
    ExplorerAmbience.twilight => Icons.wb_twilight_rounded,
    ExplorerAmbience.night => Icons.dark_mode_rounded,
  };
}

extension ExplorerAmbienceModeX on ExplorerAmbienceMode {
  String get label => switch (this) {
    ExplorerAmbienceMode.auto => 'Auto',
    ExplorerAmbienceMode.day => 'Jour',
    ExplorerAmbienceMode.twilight => 'Crépuscule',
    ExplorerAmbienceMode.night => 'Nuit',
  };

  IconData get icon => switch (this) {
    ExplorerAmbienceMode.auto => Icons.brightness_auto_rounded,
    ExplorerAmbienceMode.day => Icons.light_mode_rounded,
    ExplorerAmbienceMode.twilight => Icons.wb_twilight_rounded,
    ExplorerAmbienceMode.night => Icons.dark_mode_rounded,
  };

  ExplorerAmbience resolve([DateTime? now]) => switch (this) {
    ExplorerAmbienceMode.auto => ExplorerTheme.ambienceAt(now ?? DateTime.now()),
    ExplorerAmbienceMode.day => ExplorerAmbience.day,
    ExplorerAmbienceMode.twilight => ExplorerAmbience.twilight,
    ExplorerAmbienceMode.night => ExplorerAmbience.night,
  };

  String descriptionFor([DateTime? now]) => switch (this) {
    ExplorerAmbienceMode.auto =>
      'Automatique selon Abidjan (${resolve(now).label})',
    ExplorerAmbienceMode.day => 'Carte claire en permanence',
    ExplorerAmbienceMode.twilight => 'Ambiance dorée aube / coucher',
    ExplorerAmbienceMode.night => 'Carte sombre en permanence',
  };
}

extension ExplorerGraphicsQualityLabel on ExplorerGraphicsQuality {
  String get label => switch (this) {
    ExplorerGraphicsQuality.auto => 'Auto',
    ExplorerGraphicsQuality.high => 'Élevée',
    ExplorerGraphicsQuality.economical => 'Économe',
  };

  String get description => switch (this) {
    ExplorerGraphicsQuality.auto =>
      'Adapte les effets aux réglages d’accessibilité et au contexte.',
    ExplorerGraphicsQuality.high =>
      'Active les animations et les détails visuels.',
    ExplorerGraphicsQuality.economical =>
      'Réduit les animations et les effets de carte.',
  };
}
