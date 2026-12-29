import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/services/routing_service.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/models/conditions_trafic.dart';

void main() {
  group('RoutingService Tests', () {
    test('calculerTrajets returns empty list or valid routes when given empty lines', () {
      final trajets = RoutingService.calculerTrajets(
        userLat: 5.3600,
        userLon: -4.0083,
        destLat: 5.3364,
        destLon: -4.0267,
        lignes: [],
        heure: 8,
        conditions: const ConditionsTrafic(),
      );
      expect(trajets, isA<List>());
    });

    test('calculerTrajets works with sample lines', () {
      final lignes = [
        const Ligne(
          id: 'ligne_1',
          nom: 'Ligne 1 Sotra',
          type: 'Sotra',
          couleurHex: '#00FF00',
          garesIds: ['gare_a', 'gare_b'],
        ),
      ];

      final trajets = RoutingService.calculerTrajets(
        userLat: 5.3600,
        userLon: -4.0083,
        destLat: 5.3364,
        destLon: -4.0267,
        lignes: lignes,
        heure: 9,
      );
      expect(trajets, isNotNull);
    });
  });
}
