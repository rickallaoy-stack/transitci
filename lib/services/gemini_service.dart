import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'assistant_settings_service.dart';

/// Client for the server-side Gemini proxy. No Gemini credential is read or
/// stored on the device.
class GeminiService {
  static bool _initialized = false;
  static final List<Map<String, String>> _history = [];

  static bool get isReady => _initialized;

  static Future<bool> init() async {
    try {
      await AssistantSettingsService.load();
      _initialized = true;
      return true;
    } catch (error) {
      debugPrint('Assistant settings unavailable (${error.runtimeType}).');
      _initialized = false;
      return false;
    }
  }

  static void resetChat() => _history.clear();

  /// Sends the prompt and saved response preferences to the Edge Function.
  /// The 42-second request limit leaves room for the UI's 45-second timeout.
  static Stream<String> sendMessage(String text) async* {
    if (!_initialized && !await init()) {
      yield _messageIndisponible;
      return;
    }

    final prompt = text.trim();
    if (prompt.isEmpty) return;
    if (prompt.length > 6000) {
      yield 'Ta question est trop longue. Raccourcis-la puis réessaie.';
      return;
    }

    try {
      final settings = await AssistantSettingsService.load();
      final response = await Supabase.instance.client.functions
          .invoke(
            'gemini-proxy',
            body: {
              'prompt': prompt,
              'history': _history.takeLast(10).toList(),
              'model': settings.model,
              'temperature': settings.temperature,
              'maxOutputTokens': settings.maxOutputTokens,
              'preferredTransport': settings.preferredTransport,
              'responseStyle': settings.responseStyle,
            },
          )
          .timeout(const Duration(seconds: 42));

      final data = response.data;
      if (data is! Map || data['text'] is! String) {
        yield _messageIndisponible;
        return;
      }

      final answer = (data['text'] as String).trim();
      if (answer.isEmpty) {
        yield _messageIndisponible;
        return;
      }

      _history
        ..add({'role': 'user', 'text': prompt})
        ..add({'role': 'assistant', 'text': answer});
      if (_history.length > 10) {
        _history.removeRange(0, _history.length - 10);
      }

      // Preserve the existing progressive chat UI after the proxy response
      // arrives, while the provider credential remains on the server.
      for (var start = 0; start < answer.length; start += 80) {
        final end = (start + 80).clamp(0, answer.length).toInt();
        yield answer.substring(start, end);
      }
    } on TimeoutException {
      yield _messageTimeout;
    } catch (error) {
      final message = error.toString().toLowerCase();
      debugPrint('Gemini proxy request failed (${error.runtimeType}).');
      if (message.contains('429') || message.contains('rate_limited')) {
        yield _messageQuota;
      } else if (message.contains('model_not_found') ||
          message.contains('404')) {
        yield _messageModeleIntrouvable;
      } else if (message.contains('provider_key_invalid')) {
        yield _messageCleServeurInvalide;
      } else {
        yield _messageIndisponible;
      }
    }
  }

  static const String _messageModeleIntrouvable =
      'Le modèle Gemini sélectionné est indisponible. Vérifie son nom dans les paramètres.';
  static const String _messageCleServeurInvalide =
      'Le service IA est mal configuré côté serveur. Réessaie plus tard.';
  static const String _messageQuota =
      'Le service IA est momentanément limité. Réessaie dans un instant.';
  static const String _messageTimeout =
      'La réponse prend trop de temps. Réessaie dans un instant.';
  static const String _messageIndisponible =
      'TransitBot est momentanément indisponible. Vérifie ta connexion puis réessaie.';
}

extension _TakeLast<T> on Iterable<T> {
  List<T> takeLast(int count) {
    final values = toList(growable: false);
    return values
        .skip((values.length - count).clamp(0, values.length).toInt())
        .toList();
  }
}
