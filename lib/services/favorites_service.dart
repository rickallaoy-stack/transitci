import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class DestinationHistory {
  final String name;
  final double lat;
  final double lon;
  final DateTime visitedAt;

  const DestinationHistory({
    required this.name,
    required this.lat,
    required this.lon,
    required this.visitedAt,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'lat': lat,
        'lon': lon,
        'visitedAt': visitedAt.toIso8601String(),
      };

  factory DestinationHistory.fromJson(Map<String, dynamic> json) {
    return DestinationHistory(
      name: json['name']?.toString() ?? '',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
      visitedAt: DateTime.tryParse(json['visitedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class FavoriteRoute {
  final String id;
  final String destinationName;
  final double destLat;
  final double destLon;
  final String resume;
  final int prixTotal;
  final int dureeTotal;
  final DateTime createdAt;

  const FavoriteRoute({
    required this.id,
    required this.destinationName,
    required this.destLat,
    required this.destLon,
    required this.resume,
    required this.prixTotal,
    required this.dureeTotal,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'destinationName': destinationName,
        'destLat': destLat,
        'destLon': destLon,
        'resume': resume,
        'prixTotal': prixTotal,
        'dureeTotal': dureeTotal,
        'createdAt': createdAt.toIso8601String(),
      };

  factory FavoriteRoute.fromJson(Map<String, dynamic> json) {
    return FavoriteRoute(
      id: json['id']?.toString() ?? '',
      destinationName: json['destinationName']?.toString() ?? '',
      destLat: (json['destLat'] as num?)?.toDouble() ?? 0.0,
      destLon: (json['destLon'] as num?)?.toDouble() ?? 0.0,
      resume: json['resume']?.toString() ?? '',
      prixTotal: (json['prixTotal'] as num?)?.toInt() ?? 0,
      dureeTotal: (json['dureeTotal'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }
}

class FavoritesService {
  FavoritesService._();
  static final FavoritesService instance = FavoritesService._();

  static const String _keyHistory = 'destination_history';
  static const String _keyFavorites = 'favorite_routes';
  static const int _maxHistory = 10;
  static const int _maxFavorites = 20;

  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<List<DestinationHistory>> getHistory() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyHistory);
    if (raw == null) return <DestinationHistory>[];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => e is Map<String, dynamic> ? DestinationHistory.fromJson(e) : null)
          .whereType<DestinationHistory>()
          .toList();
    } catch (_) {
      return <DestinationHistory>[];
    }
  }

  Future<void> addToHistory(DestinationHistory destination) async {
    final prefs = await _prefs;
    final history = await getHistory();
    history.removeWhere((item) => item.name == destination.name);
    history.insert(0, destination);
    final trimmed = history.take(_maxHistory).toList();
    final encoded = jsonEncode(trimmed.map((e) => e.toJson()).toList());
    await prefs.setString(_keyHistory, encoded);
  }

  Future<void> clearHistory() async {
    final prefs = await _prefs;
    await prefs.remove(_keyHistory);
  }

  Future<List<FavoriteRoute>> getFavorites() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyFavorites);
    if (raw == null) return <FavoriteRoute>[];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => e is Map<String, dynamic> ? FavoriteRoute.fromJson(e) : null)
          .whereType<FavoriteRoute>()
          .toList();
    } catch (_) {
      return <FavoriteRoute>[];
    }
  }

  Future<void> addFavorite(FavoriteRoute route) async {
    final prefs = await _prefs;
    final favorites = await getFavorites();
    favorites.removeWhere((item) => item.id == route.id);
    favorites.insert(0, route);
    final trimmed = favorites.take(_maxFavorites).toList();
    final encoded = jsonEncode(trimmed.map((e) => e.toJson()).toList());
    await prefs.setString(_keyFavorites, encoded);
  }

  Future<void> removeFavorite(String routeId) async {
    final prefs = await _prefs;
    final favorites = await getFavorites();
    favorites.removeWhere((item) => item.id == routeId);
    final encoded = jsonEncode(favorites.map((e) => e.toJson()).toList());
    await prefs.setString(_keyFavorites, encoded);
  }

  Future<bool> isFavorite(String routeId) async {
    final favorites = await getFavorites();
    return favorites.any((item) => item.id == routeId);
  }
}
