import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:transit_ci/core/gares_map_layer.dart';
import 'package:transit_ci/core/map_annotation_manager.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/services/cluster_service.dart';
import 'package:transit_ci/services/crowdsourcing_service.dart';

void main() {
  group('ClusterService.construireItems', () {
    const ligneA = Ligne(
      id: 'A',
      nom: 'Ligne A',
      type: TransportType.sotra,
      terminusDepart: Arret(nom: 'Gare Nord', latitude: 5.35, longitude: -4.01),
      terminusArrivee: Arret(nom: 'Gare Sud', latitude: 5.36, longitude: -4.02),
      prix: 300,
      couleurVehicule: '0xFF2196F3',
    );
    const ligneB = Ligne(
      id: 'B',
      nom: 'Ligne B',
      type: TransportType.gbaka,
      terminusDepart: Arret(
        nom: 'Gare Nord',
        latitude: 5.3501,
        longitude: -4.0101,
      ),
      terminusArrivee: Arret(nom: 'Gare Est', latitude: 5.37, longitude: -4.03),
      prix: 200,
      couleurVehicule: '0xFF00C896',
    );

    test('fusionne une même gare desservie par plusieurs lignes', () {
      final items = ClusterService.construireItems(
        lignes: const [ligneA, ligneB],
      );

      final gareNord = items.where((i) => i.nom == 'Gare Nord').toList();
      expect(gareNord.length, 1);
      expect(gareNord.single.estTerminus, isTrue);
      // Tarif le plus bas retenu et lignes regroupées.
      expect(gareNord.single.prix, 200);
      expect(gareNord.single.ligneNom, contains('Ligne A'));
      expect(gareNord.single.ligneNom, contains('Ligne B'));
      expect(gareNord.single.ligneIds, containsAll(['A', 'B']));
      expect(items.length, 3);
    });

    test('ignore les coordonnées absentes ou invalides', () {
      final items = ClusterService.construireItems(
        lignes: const [],
        arretsSupabase: const [
          {'nom': 'Point zéro', 'latitude': 0, 'longitude': 0, 'prix': 100},
          {'nom': 'Hors bornes', 'latitude': 120, 'longitude': -4, 'prix': 100},
          {'nom': 'Valide', 'latitude': 5.31, 'longitude': -4.02, 'prix': 150},
        ],
      );

      expect(items.length, 1);
      expect(items.single.nom, 'Valide');
    });
  });

  group('GaresMapLayer.hitLayerIds', () {
    test('inclut toutes les nouvelles couches SymbolLayer dans l\'ordre de priorité', () {
      expect(
        GaresMapLayer.hitLayerIds,
        equals([
          GaresMapLayer.terminusLayerId,
          GaresMapLayer.badgeLayerId,
          GaresMapLayer.terminusLabelLayerId,
          GaresMapLayer.labelLayerId,
        ]),
      );
      expect(GaresMapLayer.hitLayerIds, isNot(contains('gares_cercle')));
      expect(GaresMapLayer.hitLayerIds, isNot(contains('gares_halo')));
    });
  });

  group('GaresMapLayer.construireGeoJson', () {
    test('produit une FeatureCollection avec coordonnées [lon, lat] et propriété icon', () {
      final item = ArretClusterItem(
        position: const LatLng(5.35, -4.01),
        nom: 'Gare Test',
        type: TransportType.sotra,
        ligneNom: 'Ligne 1',
        prix: 250,
        estTerminus: true,
        ligneIds: const ['sotra_1_A', 'sotra_1_R'],
      );

      final geojson = GaresMapLayer.construireGeoJson([item]);

      expect(geojson['type'], 'FeatureCollection');
      final features = geojson['features'] as List;
      expect(features.length, 1);

      final feature = features.single as Map;
      expect(feature['id'], item.id);
      expect(feature['geometry']['type'], 'Point');
      final coords = feature['geometry']['coordinates'] as List;
      expect(coords[0] as double, closeTo(-4.01, 1e-9));
      expect(coords[1] as double, closeTo(5.35, 1e-9));
      expect(feature['properties'], {
        'nom': 'Gare Test',
        'type': 'sotra',
        'ligne': 'Ligne 1',
        'ligneIds': 'sotra_1_A|sotra_1_R',
        'prix': 250,
        'terminus': 1,
        'community': 0,
        'statut': '',
        'icon': 'badge_sotra_terminus',
      });
    });

    test('marque les arrêts non terminus avec terminus: 0 et badge standard', () {
      final item = ArretClusterItem(
        position: const LatLng(5.35, -4.01),
        nom: 'Arrêt',
        type: TransportType.gbaka,
        ligneNom: '',
        prix: 0,
      );

      final feature =
          (GaresMapLayer.construireGeoJson([item])['features'] as List).single
              as Map;

      expect(feature['properties']['terminus'], 0);
      expect(feature['properties']['icon'], 'badge_gbaka');
    });

    test('utilise le badge neutre pour un mode absent de la table (yango)', () {
      final item = ArretClusterItem(
        position: const LatLng(5.34, -4.02),
        nom: 'Point Yango',
        type: TransportType.yango,
        ligneNom: '',
        prix: 500,
      );

      final feature =
          (GaresMapLayer.construireGeoJson([item])['features'] as List).single
              as Map;

      expect(feature['properties']['type'], 'yango');
      expect(feature['properties']['icon'], 'badge_neutral');
    });

    test('ajoute les arrêts communautaires vérifiés et en attente avec leurs badges dédiés', () {
      final geojson = GaresMapLayer.construireGeoJson(
        const [],
        arretsSignales: const [
          ArretSignale(
            id: 'c1',
            nom: 'Carrefour Vérifié',
            latitude: 5.355,
            longitude: -4.015,
            typeTransport: TransportType.woroWoro,
            statut: 'valide',
          ),
          ArretSignale(
            id: 'c2',
            nom: 'Arrêt En Attente',
            latitude: 5.356,
            longitude: -4.016,
            typeTransport: TransportType.gbaka,
            statut: 'en_attente',
          ),
          ArretSignale(
            id: 'c3',
            nom: 'Coordonnées nulles',
            latitude: 0,
            longitude: 0,
            typeTransport: TransportType.sotra,
            statut: 'valide',
          ),
        ],
      );

      final features = geojson['features'] as List;
      expect(features.length, 2);

      final verified = (features[0] as Map)['properties'] as Map;
      expect(verified['community'], 1);
      expect(verified['statut'], 'valide');
      expect(verified['icon'], MapAnnotationManager.communityVerifiedImageId);

      final pending = (features[1] as Map)['properties'] as Map;
      expect(pending['community'], 1);
      expect(pending['statut'], 'en_attente');
      expect(pending['icon'], MapAnnotationManager.communityPendingImageId);
    });

    test('gère une liste vide', () {
      final geojson = GaresMapLayer.construireGeoJson(const []);
      expect(geojson['type'], 'FeatureCollection');
      expect(geojson['features'], isEmpty);
    });
  });

  group('GaresMapLayer.hitTest', () {
    test('bascule sur queryRenderedFeatures(point) si la requête rect renvoie vide',
        () async {
      final fake = _HitTestFakeController(
        rectResult: const [],
        pointResult: const [
          {
            'geometry': {
              'type': 'Point',
              'coordinates': [-4.01, 5.35],
            },
            'properties': {
              'nom': 'Carrefour la Vie',
              'type': 'woroWoro',
              'ligne': 'Cocody',
              'ligneIds': 'route-1_A|route-1_R|route-2_A',
              'prix': 300,
              'terminus': 1,
            },
          },
        ],
      );
      final layer = GaresMapLayer(fake);
      await layer.install();

      final hit = await layer.hitTest(const math.Point<double>(120, 240));
      expect(hit, isNotNull);
      expect(hit!.nom, 'Carrefour la Vie');
      expect(hit.type, TransportType.woroWoro);
      expect(hit.ligneIds, ['route-1_A', 'route-1_R', 'route-2_A']);
      expect(fake.rectCalls, 1);
      expect(fake.pointCalls, 1);
      expect(fake.interactionFlags, [false, false, false, false]);
    });
  });
}

class _HitTestFakeController extends Fake implements MapLibreMapController {
  _HitTestFakeController({
    required this.rectResult,
    required this.pointResult,
  });

  final List<dynamic> rectResult;
  final List<dynamic> pointResult;
  int rectCalls = 0;
  int pointCalls = 0;
  final List<bool> interactionFlags = [];

  @override
  Future<void> addImage(String name, Uint8List bytes, [bool sdf = false]) async {}

  @override
  Future<void> addGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson, {
    String? promoteId,
  }) async {}

  @override
  Future<void> addSymbolLayer(
    String sourceId,
    String layerId,
    SymbolLayerProperties properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    bool enableInteraction = true,
  }) async {
    interactionFlags.add(enableInteraction);
  }

  @override
  Future<List<dynamic>> queryRenderedFeaturesInRect(
    Rect rect,
    List<String> layerIds,
    String? filter,
  ) async {
    rectCalls++;
    return rectResult;
  }

  @override
  Future<List<dynamic>> queryRenderedFeatures(
    math.Point<double> point,
    List<String> layerIds,
    List<Object>? filter,
  ) async {
    pointCalls++;
    return pointResult;
  }
}
