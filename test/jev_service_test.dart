import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/services/jev_service.dart';

void main() {
  group('JevChoiceResult', () {
    test('lit le choix, la confiance et les probabilités', () {
      final result = JevChoiceResult.fromJson({
        'type': 'choice',
        'choice': 'itineraire',
        'confidence': 0.82,
        'probabilities': {
          'itineraire': 0.82,
          'signaler': 0.12,
          'aide': 0.06,
        },
      });

      expect(result.choice, 'itineraire');
      expect(result.confidence, closeTo(0.82, 1e-9));
      expect(result.probabilities['signaler'], closeTo(0.12, 1e-9));
    });

    test('tolère une réponse incomplète', () {
      final result = JevChoiceResult.fromJson(const {});
      expect(result.choice, '');
      expect(result.confidence, 0);
      expect(result.probabilities, isEmpty);
    });
  });

  group('JevScoreResult', () {
    test('lit le score, la légende et les probabilités', () {
      final result = JevScoreResult.fromJson({
        'type': 'score',
        'score': 2.4,
        'confidence': 0.66,
        'legend': {'0': 'Inadaptée', '1': 'Moyenne', '2': 'Bonne'},
        'probabilities': {'0': 0.05, '1': 0.15, '2': 0.8},
      });

      expect(result.score, closeTo(2.4, 1e-9));
      expect(result.confidence, closeTo(0.66, 1e-9));
      expect(result.legend['2'], 'Bonne');
      expect(result.probabilities['0'], closeTo(0.05, 1e-9));
    });
  });

  test('Jev est désactivé par défaut (aucun appel réseau)', () {
    expect(JevService.isEnabled, isFalse);
  });

  test('rank renvoie null sans réseau', () async {
    final ranked = await JevService.rank(
      state: const {'test': true},
      options: const {'a': 'Option A', 'b': 'Option B'},
    );
    expect(ranked, isNull);
  });
}
