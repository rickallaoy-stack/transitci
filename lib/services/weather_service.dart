import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/conditions_trafic.dart';
import '../models/weather_snapshot.dart';

/// Service météo connecté à OpenWeatherMap (Current Weather API).
///
/// Remplace les anciennes bascules manuelles pluie / embouteillage :
/// les [ConditionsTrafic] sont dérivées des conditions météo réelles.
class WeatherService {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  /// Coordonnées par défaut : centre d'Abidjan (Plateau / Adjamé).
  static const double defaultLat = 5.3600;
  static const double defaultLon = -4.0083;

  /// Cache court pour éviter de spammer l'API gratuite.
  static const Duration cacheTtl = Duration(minutes: 10);

  WeatherSnapshot? _cache;
  DateTime? _cacheAt;
  String? _lastError;

  WeatherSnapshot? get lastSnapshot => _cache;
  String? get lastError => _lastError;

  bool get hasValidCache {
    if (_cache == null || _cacheAt == null) return false;
    return DateTime.now().difference(_cacheAt!) < cacheTtl;
  }

  /// Récupère la météo courante pour [lat]/[lon] (ou Abidjan par défaut).
  ///
  /// Utilise le cache si encore frais, sauf si [forceRefresh] est true.
  Future<WeatherSnapshot?> fetchCurrent({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    final queryLat = lat ?? defaultLat;
    final queryLon = lon ?? defaultLon;

    if (!forceRefresh && hasValidCache && _cache != null) {
      // Même zone approximative (± ~2 km)
      final dLat = (_cache!.lat - queryLat).abs();
      final dLon = (_cache!.lon - queryLon).abs();
      if (dLat < 0.02 && dLon < 0.02) {
        return _cache;
      }
    }

    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            'weather-proxy',
            body: {'lat': queryLat, 'lon': queryLon},
          )
          .timeout(const Duration(seconds: 12));
      if (response.data is! Map) {
        _lastError = 'Réponse météo invalide.';
        return _cache;
      }
      final json = Map<String, dynamic>.from(response.data as Map);
      final snapshot = WeatherSnapshot.fromOpenWeatherJson(
        json,
        lat: queryLat,
        lon: queryLon,
      );

      _cache = snapshot;
      _cacheAt = DateTime.now();
      _lastError = null;

      debugPrint(
        '🌤️ Météo OWM: ${snapshot.emoji} ${snapshot.description} '
        '${snapshot.temperatureLabel} · pluie=${snapshot.isRaining} '
        'trafic=${snapshot.impliesTrafficJam}',
      );

      return snapshot;
    } catch (error) {
      final details = error.toString().toLowerCase();
      if (details.contains('429') || details.contains('rate_limited')) {
        _lastError = 'Limite météo atteinte. Réessaie plus tard.';
      } else if (details.contains('weather_provider_key_invalid')) {
        _lastError = 'Le service météo est mal configuré côté serveur.';
      } else {
        _lastError = 'Impossible de joindre le service météo.';
      }
      debugPrint('Weather proxy failed (${error.runtimeType}).');
      return _cache;
    }
  }

  /// Raccourci : conditions de trafic dérivées de la météo live.
  Future<ConditionsTrafic> fetchConditions({
    double? lat,
    double? lon,
    bool forceRefresh = false,
  }) async {
    final snap = await fetchCurrent(
      lat: lat,
      lon: lon,
      forceRefresh: forceRefresh,
    );
    return snap?.toConditions ?? const ConditionsTrafic();
  }

  void clearCache() {
    _cache = null;
    _cacheAt = null;
  }
}
