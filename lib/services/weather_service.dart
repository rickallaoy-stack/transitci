import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/openweather_config.dart';
import '../models/conditions_trafic.dart';
import '../models/weather_snapshot.dart';

/// Service météo connecté à OpenWeatherMap (Current Weather API).
///
/// Remplace les anciennes bascules manuelles pluie / embouteillage :
/// les [ConditionsTrafic] sont dérivées des conditions météo réelles.
class WeatherService {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  static const String _baseUrl =
      'https://api.openweathermap.org/data/2.5/weather';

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

    final apiKey = await OpenWeatherConfig.apiKey;
    if (apiKey.isEmpty) {
      _lastError =
          'Clé OpenWeatherMap manquante (OPENWEATHER_API_KEY dans .env.dev)';
      debugPrint('⚠️ WeatherService: $_lastError');
      return null;
    }

    final uri = Uri.parse(_baseUrl).replace(queryParameters: {
      'lat': queryLat.toStringAsFixed(5),
      'lon': queryLon.toStringAsFixed(5),
      'appid': apiKey,
      'units': 'metric',
      'lang': 'fr',
    });

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 12));

      if (response.statusCode == 401) {
        _lastError = 'Clé OpenWeatherMap invalide (401)';
        debugPrint('⚠️ WeatherService: $_lastError');
        return null;
      }
      if (response.statusCode == 429) {
        _lastError = 'Quota OpenWeatherMap dépassé (429)';
        debugPrint('⚠️ WeatherService: $_lastError');
        return _cache; // meilleur effort
      }
      if (response.statusCode != 200) {
        _lastError =
            'Erreur météo HTTP ${response.statusCode}: ${response.body}';
        debugPrint('⚠️ WeatherService: $_lastError');
        return null;
      }

      final json = jsonDecode(response.body) as Map<String, dynamic>;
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
    } catch (e, st) {
      _lastError = 'Impossible de joindre OpenWeatherMap: $e';
      debugPrint('⚠️ WeatherService: $_lastError\n$st');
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
