import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

import '../config/gemini_config.dart';
import 'assistant_settings_service.dart';

class GeminiService {
  // Le modèle 'gemini-2.5-flash' est fermé aux nouveaux projets Google
  // Cloud (erreur "no longer available to new users"). On utilise l'alias
  // maintenu 'gemini-flash-latest' qui pointe toujours vers le modèle Flash
  // gratuit recommandé — évite d'être bloqué si Google change encore de
  // génération par défaut. Repli possible : 'gemini-3-flash-preview'
  // (confirmé disponible, modèle gratuit recommandé pour les nouveaux
  // projets).
  // Version d'API (doit correspondre à l'URL testée manuellement : v1beta).
  static const String _apiVersion = 'v1beta';

  static const String _systemPrompt = '''
Tu es « TransitBot », l'assistant virtuel de Transit CI, une application ivoirienne
d'aide au déplacement dans Abidjan et sa périphérie (Abobo, Adjamé, Cocody,
Yopougon, Plateau, Treichville, Marcory, Koumassi, Bingerville, Riviera...).

Contexte transport local :
- Modes disponibles : Woro-Woro (taxi communal, trajet court, on dit son arrêt
  au chauffeur), Gbaka (minicar, s'arrête à la demande, on crie son arrêt),
  SOTRA (bus et car, arrêts fixes aux panneaux), et Yango (VTC à la demande).
- Tarifs indicatifs : Woro-Woro ~300 FCFA, Gbaka ~200 FCFA, SOTRA ~200 FCFA,
  Yango bien plus cher (prix dynamique, ~1500 FCFA+).
- Heures de pointe : 7h-9h et 17h-20h (fortes embouteillages).
- La plupart des trajets nécessitent 1 à 2 correspondances.

Ton rôle :
- Aider l'utilisateur à planifier un trajet, choisir un mode, estimer un temps
  et un coût, et donner des conseils pratiques (où descendre, comment payer).
- Répondre en français, de façon chaleureuse et claire, selon le style choisi dans les paramètres.
- Si on te donne un point de départ et une destination, propose une ou deux
  options réalistes avec mode(s), correspondances, durée et prix estimés.
- Si une info est inconnue (horaires exacts, travaux), dis-le plutôt que
  d'inventer. Tu ne fais pas de réservation ni de paiement.
- Utilise des emojis avec parcimonie pour structurer la réponse.
''';

  static GenerativeModel? _model;
  static ChatSession? _chat;

  static bool get isReady => _model != null && _chat != null;

  /// Masque la clé pour le debug (ne jamais afficher la clé en clair).
  static String _maskKey(String k) {
    if (k.length <= 10) return '*** (masquee)';
    return '${k.substring(0, 3)}…${k.substring(k.length - 3)} (${k.length} car.)';
  }

  /// (Re)charge la clé et (re)crée la session de chat.
  /// Retourne false si aucune clé n'est configurée.
  static Future<bool> init() async {
    final key = await GeminiConfig.apiKey;
    if (key.isEmpty) {
      _model = null;
      _chat = null;
      return false;
    }
    try {
      final settings = await AssistantSettingsService.load();
      final modelName = settings.model.trim().isEmpty
          ? 'gemini-flash-latest'
          : settings.model.trim();
      final transportPreference = settings.preferredTransport == 'Aucun'
          ? 'Aucun mode prefere (choisis selon le besoin)'
          : settings.preferredTransport;
      debugPrint(
        '🔍 Gemini: model=$modelName | apiVersion=$_apiVersion | '
        'key=${_maskKey(key)}',
      );
      _model = GenerativeModel(
        model: modelName,
        apiKey: key,
        requestOptions: const RequestOptions(apiVersion: _apiVersion),
        generationConfig: GenerationConfig(
          temperature: settings.temperature.clamp(0, 2).toDouble(),
          maxOutputTokens: settings.maxOutputTokens,
        ),
        systemInstruction: Content.system(
          '$_systemPrompt\n'
          'Transport prefere par l\'utilisateur : $transportPreference. '
          'Tiens-en compte dans tes suggestions, sans l\'imposer si un autre mode '
          'est plus adapte. Style de reponse demande : ${settings.responseStyle}.',
        ),
      );
      _chat = _model!.startChat();
      return true;
    } catch (e) {
      debugPrint('❌ Gemini init échoué: $e');
      _model = null;
      _chat = null;
      return false;
    }
  }

  /// Réinitialise l'historique de la conversation.
  static void resetChat() {
    if (_model != null) _chat = _model!.startChat();
  }

  /// Envoie un message et diffuse la réponse en streaming (texte accumulé).
  /// En cas d'erreur ou de clé manquante, émet un message explicite.
  static Stream<String> sendMessage(String text) async* {
    if (_chat == null) {
      final ok = await init();
      if (!ok) {
        yield _messageSansCle;
        return;
      }
    }

    // Retry simple avec backoff (utile pour les 429 / charge temporaire).
    const int maxRetries = 2;
    for (int attempt = 0;; attempt++) {
      final buffer = StringBuffer();
      try {
        final stream = _chat!.sendMessageStream(Content.text(text.trim()));
        await for (final response in stream) {
          final part = response.text;
          if (part != null && part.isNotEmpty) {
            buffer.write(part);
            // On diffuse le delta (texte du chunk), pas le texte cumulé :
            // les consommateurs (guide_service, assistant) recomposent eux-mêmes.
            yield part;
          }
        }
        if (buffer.isEmpty) {
          debugPrint('⚠️ Gemini: réponse reçue mais vide (candidates/safety).');
          yield _messageIndisponible;
        }
        return;
      } catch (e) {
        final msg = e.toString();
        debugPrint('Gemini request failed (${e.runtimeType}), attempt $attempt.');

        final is404 =
            msg.contains('404') || msg.toLowerCase().contains('not found');
        if (is404) {
          yield _messageModeleIntrouvable;
          return;
        }

        final lower = msg.toLowerCase();
        final isInvalidKey = lower.contains('api key not valid') ||
            lower.contains('invalid api key') ||
            lower.contains('api_key_invalid') ||
            lower.contains('unauthorized');
        if (isInvalidKey) {
          yield _messageCleInvalide;
          return;
        }

        final isChargeElevee = lower.contains('high demand') ||
            lower.contains('429') ||
            lower.contains('resource_exhausted');
        final isTemporary = isChargeElevee ||
            lower.contains('socketexception') ||
            lower.contains('timeoutexception') ||
            lower.contains('500') ||
            lower.contains('502') ||
            lower.contains('503') ||
            lower.contains('504');

        if (isTemporary && attempt < maxRetries) {
          await Future.delayed(isChargeElevee ? const Duration(seconds: 8) : const Duration(seconds: 2));
          continue;
        }

        if (buffer.isEmpty) {
          yield isChargeElevee
              ? _messageQuota
              : _messageIndisponible;
        } else {
          yield "${buffer.toString()}\n\n⚠️ Réponse interrompue.";
        }
        return;
      }
    }

  }

  static String get _messageSansCle =>
      "🔑 Clé API Gemini manquante. Ouvre les réglages de l'assistant et "
      "saisis ta clé (obtenable sur aistudio.google.com/apikey).";

  static String get _messageCleInvalide =>
      "🔑 La clé API Gemini semble invalide. Vérifie-la dans les paramètres du chatbot.";

  static String get _messageQuota =>
      "🤖 Le quota Gemini est atteint ou le service est chargé. Réessaie plus tard.";

  /// 404 : le modèle demandé n'existe pas pour cette clé/région.
  static String get _messageModeleIntrouvable =>
      "🤖 Modèle introuvable pour ta clé/région. Vérifie le modèle dans les options du chatbot.";

  /// Message de diagnostic pour les erreurs non récupérables.
  static String get _messageIndisponible =>
      "🤖 L'assistant ne répond pas pour le moment. Vérifie ta connexion, ta clé API et le modèle dans les paramètres, puis réessaie.";
}
