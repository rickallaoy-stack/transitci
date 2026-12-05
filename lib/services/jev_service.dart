import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

/// Réponse d'une question Jev de type `choice`.
class JevChoiceResult {
  const JevChoiceResult({
    required this.choice,
    required this.confidence,
    required this.probabilities,
  });

  final String choice;
  final double confidence;
  final Map<String, double> probabilities;

  factory JevChoiceResult.fromJson(Map<String, dynamic> json) {
    final rawProbabilities = json['probabilities'];
    return JevChoiceResult(
      choice: json['choice']?.toString() ?? '',
      confidence: _asDouble(json['confidence']),
      probabilities: rawProbabilities is Map
          ? {
              for (final entry in rawProbabilities.entries)
                entry.key.toString(): _asDouble(entry.value),
            }
          : const <String, double>{},
    );
  }
}

/// Réponse d'une question Jev de type `score`.
class JevScoreResult {
  const JevScoreResult({
    required this.score,
    required this.confidence,
    required this.legend,
    required this.probabilities,
  });

  final double score;
  final double confidence;
  final Map<String, String> legend;
  final Map<String, double> probabilities;

  factory JevScoreResult.fromJson(Map<String, dynamic> json) {
    final rawLegend = json['legend'];
    final rawProbabilities = json['probabilities'];
    return JevScoreResult(
      score: _asDouble(json['score']),
      confidence: _asDouble(json['confidence']),
      legend: rawLegend is Map
          ? {
              for (final entry in rawLegend.entries)
                entry.key.toString(): entry.value.toString(),
            }
          : const <String, String>{},
      probabilities: rawProbabilities is Map
          ? {
              for (final entry in rawProbabilities.entries)
                entry.key.toString(): _asDouble(entry.value),
            }
          : const <String, double>{},
    );
  }
}

/// Option classée par [JevService.rank].
class JevRankedOption {
  const JevRankedOption({
    required this.id,
    required this.score,
    required this.confidence,
  });

  final String id;
  final double score;
  final double confidence;
}

/// Client de l'Edge Function `jev-proxy` (TypeSafe AI — System One).
///
/// Jev ne génère pas de texte : il rend des décisions structurées avec une
/// probabilité/confiance. Il complète donc Gemini (chat) mais ne le remplace
/// pas. Le service est inactif par défaut ; il s'active avec :
///
/// ```
/// flutter run --dart-define=JEV_ENABLED=true
/// ```
///
/// La clé `JEV_API_KEY` vit uniquement côté Supabase Edge Function.
class JevService {
  JevService._();

  static const String defaultModel = 'jev-latest';
  static const bool _featureEnabled = bool.fromEnvironment('JEV_ENABLED');

  /// Vrai si le flag de compilation est actif ET qu'un projet Supabase est
  /// configuré. Sinon, tous les appels renvoient `null` sans réseau.
  static bool get isEnabled => _featureEnabled && SupabaseConfig.isConfigured;

  /// Envoie des questions typées à Jev et renvoie la map `answers`.
  ///
  /// Retourne `null` si le service est désactivé ou en cas d'erreur : les
  /// appelants doivent alors conserver leur logique locale (fallback).
  static Future<Map<String, dynamic>?> ask({
    required Object state,
    required Map<String, Map<String, Object>> questions,
    String model = defaultModel,
  }) async {
    if (!isEnabled || questions.isEmpty) return null;
    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            'jev-proxy',
            body: {
              'model': model,
              'state': state,
              'questions': questions,
            },
          )
          .timeout(const Duration(seconds: 22));

      final data = response.data;
      if (data is Map && data['answers'] is Map) {
        return Map<String, dynamic>.from(data['answers'] as Map);
      }
      debugPrint('⚠️ Jev: réponse inattendue (${data.runtimeType})');
    } catch (e) {
      debugPrint('⚠️ Jev indisponible (${e.runtimeType})');
    }
    return null;
  }

  /// Question oui/non : renvoie la probabilité que la réponse soit « oui ».
  static Future<double?> noul({
    required Object state,
    required String instructions,
    String question = 'answer',
    String model = defaultModel,
  }) async {
    final answers = await ask(
      state: state,
      model: model,
      questions: {
        question: {'type': 'noul', 'instructions': instructions},
      },
    );
    final raw = answers?[question];
    if (raw is Map) {
      return _asDouble(raw['noul']).clamp(0.0, 1.0).toDouble();
    }
    return null;
  }

  /// Question à choix unique : renvoie l'option retenue et sa confiance.
  static Future<JevChoiceResult?> choice({
    required Object state,
    required String instructions,
    required Map<String, String> criteria,
    String question = 'answer',
    String model = defaultModel,
  }) async {
    final answers = await ask(
      state: state,
      model: model,
      questions: {
        question: {
          'type': 'choice',
          'instructions': instructions,
          'criteria': criteria,
        },
      },
    );
    final raw = answers?[question];
    if (raw is Map) {
      return JevChoiceResult.fromJson(Map<String, dynamic>.from(raw));
    }
    return null;
  }

  /// Question de notation : renvoie le score pondéré et la confiance.
  static Future<JevScoreResult?> score({
    required Object state,
    required String instructions,
    required List<String> criteria,
    String question = 'answer',
    String model = defaultModel,
  }) async {
    final answers = await ask(
      state: state,
      model: model,
      questions: {
        question: {
          'type': 'score',
          'instructions': instructions,
          'criteria': criteria,
        },
      },
    );
    final raw = answers?[question];
    if (raw is Map) {
      return JevScoreResult.fromJson(Map<String, dynamic>.from(raw));
    }
    return null;
  }

  /// Classe plusieurs options de la meilleure à la moins bonne.
  ///
  /// Une seule requête Jev est envoyée (une question `score` par option).
  /// [options] associe un identifiant stable à une description lisible.
  static Future<List<JevRankedOption>?> rank({
    required Object state,
    required Map<String, String> options,
    String instructions = 'Évalue la pertinence de chaque option.',
    List<String> criteria = const ['Inadaptée', 'Moyenne', 'Bonne', 'Excellente'],
    String model = defaultModel,
  }) async {
    if (options.length < 2) return null;

    final validIds = options.keys
        .where((id) => RegExp(r'^[a-zA-Z0-9_-]{1,40}$').hasMatch(id))
        .toList(growable: false);
    if (validIds.length < 2) return null;

    final questions = <String, Map<String, Object>>{
      for (final id in validIds)
        'option_$id': {
          'type': 'score',
          'instructions': '$instructions Option « ${options[id]} ».',
          'criteria': criteria,
        },
    };

    final answers = await ask(state: state, questions: questions, model: model);
    if (answers == null) return null;

    final ranked = <JevRankedOption>[];
    for (final id in validIds) {
      final raw = answers['option_$id'];
      if (raw is! Map) continue;
      final result = JevScoreResult.fromJson(Map<String, dynamic>.from(raw));
      ranked.add(JevRankedOption(
        id: id,
        score: result.score,
        confidence: result.confidence,
      ));
    }
    if (ranked.length < 2) return null;
    ranked.sort((a, b) => b.score.compareTo(a.score));
    return ranked;
  }
}
