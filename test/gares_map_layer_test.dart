import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:transit_ci/core/gares_map_layer.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/services/cluster_service.dart';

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

  group('GaresMapLayer.construireGeoJson', () {
    test('produit une FeatureCollection avec coordonnées [lon, lat]', () {
      final item = ArretClusterItem(
        position: const LatLng(5.35, -4.01),
        nom: 'Gare Test',
        type: TransportType.sotra,
        ligneNom: 'Ligne 1',
        prix: 250,
        estTerminus: true,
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
        'prix': 250,
        'terminus': 1,
      });
    });

    test('marque les arrêts non terminus avec terminus: 0', () {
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
    });

    test('gère une liste vide', () {
      final geojson = GaresMapLayer.construireGeoJson(const []);
      expect(geojson['type'], 'FeatureCollection');
      expect(geojson['features'], isEmpty);
    });
  });
}
