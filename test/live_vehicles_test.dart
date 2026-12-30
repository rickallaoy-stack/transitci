import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:transit_ci/core/map_annotation_manager.dart';
import 'package:transit_ci/core/theme/explorer_theme.dart';
import 'package:transit_ci/screens/home/home_header.dart';

class _FakeMapLibreController extends Fake implements MapLibreMapController {
  int _nextId = 1;
  final List<Symbol> addedSymbols = [];
  final List<({Symbol symbol, SymbolOptions changes})> updatedSymbols = [];
  final List<Symbol> removedSymbols = [];
  final Map<String, Uint8List> registeredImages = {};

  @override
  Future<void> addImage(String name, Uint8List bytes, [bool sdf = false]) async {
    registeredImages[name] = bytes;
  }

  @override
  Future<Symbol> addSymbol(
    SymbolOptions options, [
    Map<dynamic, dynamic>? data,
  ]) async {
    final symbol = Symbol(
      'sym_${_nextId++}',
      options,
      data?.cast<String, dynamic>(),
    );
    addedSymbols.add(symbol);
    return symbol;
  }

  @override
  Future<void> updateSymbol(Symbol symbol, SymbolOptions changes) async {
    updatedSymbols.add((symbol: symbol, changes: changes));
  }

  @override
  Future<void> removeSymbol(Symbol symbol) async {
    removedSymbols.add(symbol);
  }
}

Future<ui.Image> _decodePng(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Véhicules live — icône par mode et orientation', () {
    test('résout les modes actifs, les alias woro_woro/warren et le fallback neutre', () {
      expect(
        MapAnnotationManager.liveVehicleImageIdForMode('sotra'),
        'live_vehicle_sotra',
      );
      expect(
        MapAnnotationManager.liveVehicleImageIdForMode('gbaka'),
        'live_vehicle_gbaka',
      );
      expect(
        MapAnnotationManager.liveVehicleImageIdForMode('woroWoro'),
        'live_vehicle_woroWoro',
      );
      expect(
        MapAnnotationManager.liveVehicleImageIdForMode('woro_woro'),
        'live_vehicle_woroWoro',
      );
      expect(
        MapAnnotationManager.liveVehicleImageIdForMode('warren'),
        'live_vehicle_woroWoro',
      );

      // Modes inconnus ou prévus inactifs -> neutre (sans Yango)
      for (final mode in [null, '', 'yango', 'metro', 'bateau_bus', 'inconnu']) {
        expect(
          MapAnnotationManager.liveVehicleImageIdForMode(mode),
          'live_vehicle_neutral',
          reason: 'Mode "$mode" doit retomber sur le sprite neutre',
        );
      }
    });

    test('calcule le cap (bearing) et normalise heading', () {
      const origin = LatLng(5.3500, -4.0000);
      expect(
        MapAnnotationManager.computeBearingDegrees(origin, const LatLng(5.3600, -4.0000)),
        closeTo(0.0, 0.5),
      );
      expect(
        MapAnnotationManager.computeBearingDegrees(origin, const LatLng(5.3500, -3.9900)),
        closeTo(90.0, 0.5),
      );
      expect(
        MapAnnotationManager.computeBearingDegrees(origin, const LatLng(5.3400, -4.0000)),
        closeTo(180.0, 0.5),
      );
      expect(
        MapAnnotationManager.computeBearingDegrees(origin, const LatLng(5.3500, -4.0100)),
        closeTo(270.0, 0.5),
      );
      expect(MapAnnotationManager.computeBearingDegrees(origin, origin), 0.0);

      expect(MapAnnotationManager.parseHeadingDegrees(45), 45.0);
      expect(MapAnnotationManager.parseHeadingDegrees('180.5'), 180.5);
      expect(MapAnnotationManager.parseHeadingDegrees(-90), 270.0);
      expect(MapAnnotationManager.parseHeadingDegrees(720), 0.0);
      expect(MapAnnotationManager.parseHeadingDegrees(null), isNull);
      expect(MapAnnotationManager.parseHeadingDegrees('invalide'), isNull);
      expect(MapAnnotationManager.parseHeadingDegrees(double.nan), isNull);
    });

    test('génère les 4 sprites Canvas en 2x et 3x, normal et Économe', () async {
      for (final dpr in [2.0, 3.0]) {
        final expectedPx = (MapAnnotationManager.liveVehicleLogicalSize * dpr).round();
        for (final quality in [
          ExplorerGraphicsQuality.auto,
          ExplorerGraphicsQuality.economical,
        ]) {
          for (final ambience in ExplorerAmbience.values) {
            final sprites = await MapAnnotationManager.buildLiveVehicleSprites(
              ambience: ambience,
              graphicsQuality: quality,
              devicePixelRatio: dpr,
            );
            expect(
              sprites.keys,
              containsAll(const [
                'live_vehicle_sotra',
                'live_vehicle_gbaka',
                'live_vehicle_woroWoro',
                'live_vehicle_neutral',
              ]),
            );
            expect(sprites.length, 4);
            final img = await _decodePng(sprites['live_vehicle_sotra']!);
            expect(img.width, expectedPx);
            expect(img.height, expectedPx);
            img.dispose();
          }
        }
      }
    });
  });

  group('Véhicules live — anti-fuite M-01 (syncLiveVehicles)', () {
    test('ajoute une fois, met à jour in-place sans doublon, retire les disparus', () async {
      final controller = _FakeMapLibreController();
      final manager = MapAnnotationManager(controller);

      // Marqueur utilisateur existant qui ne doit jamais être supprimé par syncLiveVehicles.
      await manager.addMarker(
        id: 'user_position',
        position: const LatLng(5.35, -4.00),
        imageName: 'user_position_marker',
      );
      expect(controller.addedSymbols.length, 1);

      // Cycle 1 : 2 véhicules apparaissent.
      final count1 = await manager.syncLiveVehicles(const [
        LiveVehicleSnapshot(
          id: 'v1',
          position: LatLng(5.351, -4.001),
          bearing: 45,
          mode: 'sotra',
        ),
        LiveVehicleSnapshot(
          id: 'v2',
          position: LatLng(5.352, -4.002),
          bearing: 120,
          mode: 'warren',
        ),
      ]);
      expect(count1, 2);
      expect(controller.addedSymbols.length, 3); // user + v1 + v2
      expect(controller.updatedSymbols.length, 0);
      expect(controller.removedSymbols.length, 0);
      expect(controller.addedSymbols[1].options.iconImage, 'live_vehicle_sotra');
      expect(controller.addedSymbols[2].options.iconImage, 'live_vehicle_woroWoro');

      // Cycle 2 : les mêmes 2 véhicules bougent -> 0 addSymbol, 2 updateSymbol !
      final count2 = await manager.syncLiveVehicles(const [
        LiveVehicleSnapshot(
          id: 'v1',
          position: LatLng(5.353, -4.001),
          bearing: 90,
          mode: 'sotra',
        ),
        LiveVehicleSnapshot(
          id: 'v2',
          position: LatLng(5.354, -4.003),
          bearing: 210,
          mode: 'woro_woro',
        ),
      ]);
      expect(count2, 2);
      expect(controller.addedSymbols.length, 3); // aucune fuite
      expect(controller.updatedSymbols.length, 2);
      expect(controller.updatedSymbols[0].changes.iconRotate, 90);
      expect(controller.updatedSymbols[1].changes.iconRotate, 210);
      expect(controller.removedSymbols.length, 0);

      // Cycle 3 : v2 disparaît, v3 arrive -> 1 removeSymbol, 1 addSymbol, 1 updateSymbol.
      final count3 = await manager.syncLiveVehicles(const [
        LiveVehicleSnapshot(
          id: 'v1',
          position: LatLng(5.355, -4.001),
          bearing: 95,
          mode: 'sotra',
        ),
        LiveVehicleSnapshot(
          id: 'v3',
          position: LatLng(5.360, -4.010),
          bearing: 15,
          mode: 'gbaka',
        ),
      ]);
      expect(count3, 2);
      expect(controller.addedSymbols.length, 4);
      expect(controller.removedSymbols.length, 1);
      expect(controller.removedSymbols.single.id, controller.addedSymbols[2].id);
      // user_position reste intact.
      expect(await manager.getMarker('user_position'), isNotNull);

      // Rechargement de style : resetTrackedMarkersAfterStyleReload ne doit pas
      // appeler removeSymbol sur le style détruit.
      manager.resetTrackedMarkersAfterStyleReload();
      expect(controller.removedSymbols.length, 1);
      final count4 = await manager.syncLiveVehicles(const [
        LiveVehicleSnapshot(
          id: 'v1',
          position: LatLng(5.355, -4.001),
          bearing: 95,
          mode: 'sotra',
        ),
      ]);
      expect(count4, 1);
      expect(controller.addedSymbols.length, 5);
    });
  });

  group('HomeHeader — indicateur LIVE', () {
    testWidgets('masque LIVE quand 0 véhicule et l\'affiche dans les 3 ambiances + Économe',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HomeHeader(
              ambienceMode: ExplorerAmbienceMode.day,
              resolvedAmbience: ExplorerAmbience.day,
              isLoading: false,
              isNight: false,
              liveVehicleCount: 0,
              onAmbienceModeChanged: (_) {},
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('home-live-vehicles-badge')), findsNothing);

      for (final ambience in ExplorerAmbience.values) {
        for (final quality in [
          ExplorerGraphicsQuality.auto,
          ExplorerGraphicsQuality.economical,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: HomeHeader(
                  ambienceMode: ExplorerAmbienceMode.auto,
                  resolvedAmbience: ambience,
                  isLoading: false,
                  isNight: ambience == ExplorerAmbience.night,
                  liveVehicleCount: 3,
                  graphicsQuality: quality,
                  onAmbienceModeChanged: (_) {},
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.byKey(const ValueKey('home-live-vehicles-badge')),
            findsOneWidget,
          );
          expect(find.text('LIVE · 3'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
