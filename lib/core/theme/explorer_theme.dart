import 'package:flutter/material.dart';

enum ExplorerAmbience { day, twilight, night }

enum ExplorerGraphicsQuality { auto, high, economical }

class ExplorerMapPalette {
  const ExplorerMapPalette({
    required this.background,
    required this.land,
    required this.landUse,
    required this.vegetation,
    required this.water,
    required this.waterway,
    required this.roadCasing,
    required this.road,
    required this.building,
    required this.label,
    required this.halo,
  });

  final String background;
  final String land;
  final String landUse;
  final String vegetation;
  final String water;
  final String waterway;
  final String roadCasing;
  final String road;
  final String building;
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

  static const ExplorerMapPalette day = ExplorerMapPalette(
    background: '#EEF5E9',
    land: '#F7F7E9',
    landUse: '#F0EBDD',
    vegetation: '#B6D8A7',
    water: '#70CFD3',
    waterway: '#38B9C2',
    roadCasing: '#D6C7A8',
    road: '#FFF9E8',
    building: '#E9DFC7',
    label: '#173941',
    halo: '#FFFFFF',
  );

  static const ExplorerMapPalette twilight = ExplorerMapPalette(
    background: '#E8E8DF',
    land: '#F0E7D9',
    landUse: '#E9DEC9',
    vegetation: '#91BC9C',
    water: '#59B9C5',
    waterway: '#38A6B3',
    roadCasing: '#B8AA9E',
    road: '#F7EBDD',
    building: '#D8C9B9',
    label: '#273B4A',
    halo: '#FFE5A6',
  );

  static const ExplorerMapPalette night = ExplorerMapPalette(
    background: '#132A33',
    land: '#1B353C',
    landUse: '#203B3C',
    vegetation: '#285745',
    water: '#145C68',
    waterway: '#218391',
    roadCasing: '#40575A',
    road: '#829B8D',
    building: '#526B68',
    label: '#E7F5F2',
    halo: '#A7F0DE',
  );

  static ExplorerAmbience ambienceAt(DateTime time) {
    final hour = time.toUtc().hour;
    if (hour >= 6 && hour < 17) return ExplorerAmbience.day;
    if ((hour >= 17 && hour < 20) || (hour >= 5 && hour < 6)) {
      return ExplorerAmbience.twilight;
    }
    return ExplorerAmbience.night;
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
