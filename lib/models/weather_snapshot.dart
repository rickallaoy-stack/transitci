import 'conditions_trafic.dart';

/// Instantané météo OpenWeatherMap, mappé vers les conditions de trajet.
class WeatherSnapshot {
  /// Description courte (ex. "légère pluie"), en français si `lang=fr`.
  final String description;

  /// Code condition OWM (ex. 500 = light rain).
  final int weatherId;

  /// Identifiant d'icône OWM (ex. "10d").
  final String iconCode;

  /// Température en °C.
  final double temperatureC;

  /// Humidité relative 0–100.
  final int humidity;

  /// Visibilité en mètres (null si absente).
  final int? visibilityM;

  /// Précipitations sur 1 h en mm (null si absentes).
  final double? rain1hMm;

  /// Vitesse du vent en m/s.
  final double windSpeedMs;

  /// Nom de la zone (ville) renvoyée par l'API.
  final String? locationName;

  /// Instant de la mesure (UTC).
  final DateTime fetchedAt;

  /// Latitude / longitude interrogées.
  final double lat;
  final double lon;

  const WeatherSnapshot({
    required this.description,
    required this.weatherId,
    required this.iconCode,
    required this.temperatureC,
    required this.humidity,
    required this.fetchedAt,
    required this.lat,
    required this.lon,
    this.visibilityM,
    this.rain1hMm,
    this.windSpeedMs = 0,
    this.locationName,
  });

  /// Pluie / bruine / orage (codes 2xx, 3xx, 5xx) ou volume de pluie > 0.
  bool get isRaining {
    if (rain1hMm != null && rain1hMm! > 0) return true;
    return weatherId >= 200 && weatherId < 600;
  }

  /// Conditions de circulation dégradées dérivées de la météo :
  /// orage, forte pluie, faible visibilité sous précipitations.
  /// (OpenWeatherMap ne fournit pas le trafic routier ; on approxime
  /// l'impact Abidjan : pluie forte / orage → embouteillages.)
  bool get impliesTrafficJam {
    // Orage
    if (weatherId >= 200 && weatherId < 300) return true;
    // Forte pluie / pluie extrême / averse violente
    if (weatherId == 502 ||
        weatherId == 503 ||
        weatherId == 504 ||
        weatherId == 511 ||
        weatherId == 522 ||
        weatherId == 531) {
      return true;
    }
    // Volume de pluie élevé (> 4 mm/h)
    if (rain1hMm != null && rain1hMm! >= 4.0) return true;
    // Visibilité réduite sous la pluie
    if (isRaining && visibilityM != null && visibilityM! < 3000) return true;
    return false;
  }

  ConditionsTrafic get toConditions => ConditionsTrafic(
        pluie: isRaining,
        embouteillage: impliesTrafficJam,
      );

  /// Emoji approximatif selon le code condition OWM.
  String get emoji {
    if (weatherId >= 200 && weatherId < 300) return '⛈️';
    if (weatherId >= 300 && weatherId < 400) return '🌦️';
    if (weatherId >= 500 && weatherId < 600) return '🌧️';
    if (weatherId >= 600 && weatherId < 700) return '🌨️';
    if (weatherId >= 700 && weatherId < 800) return '🌫️';
    if (weatherId == 800) return '☀️';
    if (weatherId > 800) return '☁️';
    return '🌡️';
  }

  String get temperatureLabel => '${temperatureC.round()}°C';

  factory WeatherSnapshot.fromOpenWeatherJson(
    Map<String, dynamic> json, {
    required double lat,
    required double lon,
  }) {
    final weatherList = json['weather'] as List<dynamic>? ?? const [];
    final weather = weatherList.isNotEmpty
        ? weatherList.first as Map<String, dynamic>
        : <String, dynamic>{};
    final main = json['main'] as Map<String, dynamic>? ?? const {};
    final rain = json['rain'] as Map<String, dynamic>?;
    final wind = json['wind'] as Map<String, dynamic>?;

    final rain1h = rain?['1h'];
    final rain3h = rain?['3h'];

    return WeatherSnapshot(
      description: (weather['description'] as String?)?.trim().isNotEmpty == true
          ? (weather['description'] as String).trim()
          : (weather['main'] as String? ?? 'Conditions inconnues'),
      weatherId: (weather['id'] as num?)?.toInt() ?? 800,
      iconCode: weather['icon'] as String? ?? '01d',
      temperatureC: (main['temp'] as num?)?.toDouble() ?? 0,
      humidity: (main['humidity'] as num?)?.toInt() ?? 0,
      visibilityM: (json['visibility'] as num?)?.toInt(),
      rain1hMm: (rain1h as num?)?.toDouble() ??
          ((rain3h as num?)?.toDouble() != null
              ? (rain3h as num).toDouble() / 3
              : null),
      windSpeedMs: (wind?['speed'] as num?)?.toDouble() ?? 0,
      locationName: json['name'] as String?,
      fetchedAt: DateTime.now().toUtc(),
      lat: lat,
      lon: lon,
    );
  }
}
