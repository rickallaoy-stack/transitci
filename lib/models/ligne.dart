import 'gare.dart';
import '../services/location_service.dart';

class Arret {
  final String nom;
  final double latitude;
  final double longitude;

  const Arret({
    required this.nom,
    required this.latitude,
    required this.longitude,
  });

  factory Arret.fromJson(Map<String, dynamic> json) {
    return Arret(
      nom: json['nom']?.toString() ?? '',
      latitude: (json['latitude'] is String)
          ? double.tryParse(json['latitude']) ?? 0.0
          : (json['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (json['longitude'] is String)
          ? double.tryParse(json['longitude']) ?? 0.0
          : (json['longitude'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'nom': nom,
        'latitude': latitude,
        'longitude': longitude,
      };
}

/// Résultat d'une recherche d'arrêt le plus proche, avec sa position
/// dans la séquence ordonnée de la ligne (utile pour valider le sens).
class ArretAvecIndex {
  final Arret arret;
  final int index;

  const ArretAvecIndex({required this.arret, required this.index});
}

/// Famille métier d'un taxi partagé (woro-woro / warren).
///
/// - [communautaire] : 4 places, arrêtable partout sur la ligne, limité à une
///   commune (couleur propre à la commune).
/// - [gare] : 6 places, charge en gare et dessert des arrêts fixes, non limité
///   à une commune ([Ligne.commune] est alors toujours `null`).
/// - [inconnue] : famille non établie avec certitude (ex. lignes Supabase avant
///   migration T3, lignes non woro-woro ou `Woro-woro Banalisé` tant que non
///   confirmé terrain).
enum FamilleTaxiPartage { communautaire, gare, inconnue }

class Ligne {
  /// Table `cleCommuneNormalisee -> couleurHex` (ex. `'port-bouet': '#...'`).
  ///
  /// Volontairement vide : les couleurs réelles de chaque commune d'Abidjan
  /// seront renseignées depuis le terrain (aucune couleur inventée).
  static const Map<String, String> communeCouleurs = <String, String>{};

  final String id;
  final String nom;
  final TransportType type;
  final Arret terminusDepart;
  final Arret terminusArrivee;
  final List<Arret> arretsPossibles;
  final int prix;
  final String couleurVehicule;
  final String conseil;
  final FamilleTaxiPartage famille;
  final String? commune;
  final String? shapeId;

  const Ligne({
    required this.id,
    required this.nom,
    required this.type,
    required this.terminusDepart,
    required this.terminusArrivee,
    this.arretsPossibles = const [],
    required this.prix,
    required this.couleurVehicule,
    this.conseil = 'Demandez au chauffeur si il dessert votre arrêt.',
    this.famille = FamilleTaxiPartage.inconnue,
    String? commune,
    this.shapeId,
  }) : commune = famille == FamilleTaxiPartage.gare ? null : commune;

  /// Identifiant de route indépendant du sens aller/retour (`_A` / `_R`),
  /// utilisé pour compter les correspondances par ligne distincte (route)
  /// et jamais par direction.
  String get routeKey {
    if (id.endsWith('_A') || id.endsWith('_R')) {
      return id.substring(0, id.length - 2);
    }
    return id;
  }

  /// Capacité déduite de [famille] (jamais stockée dans `toJson`/`fromJson`) :
  /// 4 places pour un communautaire, 6 pour un taxi de gare, `null` si inconnue.
  int? get places => switch (famille) {
    FamilleTaxiPartage.communautaire => 4,
    FamilleTaxiPartage.gare => 6,
    FamilleTaxiPartage.inconnue => null,
  };

  /// Normalise un nom de commune pour servir de clé stable dans [communeCouleurs]
  /// (minuscules, sans accents, tirets/espaces/apostrophes unifiés).
  /// L'affichage utilisateur conserve toujours [commune] tel quel.
  static String normaliserCleCommune(String commune) {
    var s = commune.trim().toLowerCase();
    const accents = <String, String>{
      'à': 'a',
      'á': 'a',
      'â': 'a',
      'ä': 'a',
      'ã': 'a',
      'ç': 'c',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'î': 'i',
      'ï': 'i',
      'ì': 'i',
      'í': 'i',
      'ô': 'o',
      'ö': 'o',
      'ò': 'o',
      'ó': 'o',
      'õ': 'o',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ú': 'u',
      'ÿ': 'y',
      'œ': 'oe',
      'æ': 'ae',
    };
    final buf = StringBuffer();
    for (final rune in s.runes) {
      final ch = String.fromCharCode(rune);
      buf.write(accents[ch] ?? ch);
    }
    s = buf.toString();
    s = s.replaceAll(RegExp(r"[\s\-_'’]+"), '-');
    return s.replaceAll(RegExp(r'^-+|-+$'), '');
  }

  /// Recherche la couleur hex associée à [commune] dans [table] (par défaut
  /// [communeCouleurs]) en utilisant la clé normalisée.
  static String? couleurHexPourCommune(
    String? commune, {
    Map<String, String>? table,
  }) {
    if (commune == null || commune.trim().isEmpty) return null;
    final key = normaliserCleCommune(commune);
    if (key.isEmpty) return null;
    return (table ?? communeCouleurs)[key];
  }

  factory Ligne.fromJson(Map<String, dynamic> json) {
    final typeString = json['type']?.toString() ?? '';
    final famille = _familleFromString(json['famille']?.toString());
    final rawCommune = json['commune']?.toString().trim();
    final rawShapeId = json['shape_id']?.toString().trim();
    return Ligne(
      id: json['id']?.toString() ?? '',
      nom: json['nom']?.toString() ?? '',
      type: _typeFromString(typeString),
      terminusDepart: Arret.fromJson(json['depart'] as Map<String, dynamic>? ?? {}),
      terminusArrivee: Arret.fromJson(json['arrivee'] as Map<String, dynamic>? ?? {}),
      arretsPossibles: (json['arrets_possibles'] as List<dynamic>?)
              ?.map((entry) => Arret.fromJson(entry as Map<String, dynamic>))
              .toList() ??
          [],
      prix: json['prix'] is int
          ? json['prix'] as int
          : int.tryParse(json['prix']?.toString() ?? '') ?? 0,
      couleurVehicule: json['couleur_vehicule']?.toString() ?? '0xFFFF6B00',
      conseil: json['conseil']?.toString() ?? 'Demandez au chauffeur si il dessert votre arrêt.',
      famille: famille,
      commune: (rawCommune == null || rawCommune.isEmpty) ? null : rawCommune,
      shapeId: (rawShapeId == null || rawShapeId.isEmpty) ? null : rawShapeId,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nom': nom,
        'type': _typeToString(type),
        'depart': terminusDepart.toJson(),
        'arrivee': terminusArrivee.toJson(),
        'arrets_possibles': arretsPossibles.map((a) => a.toJson()).toList(),
        'prix': prix,
        'couleur_vehicule': couleurVehicule,
        'conseil': conseil,
        'famille': famille.name,
        'commune': commune,
        'shape_id': shapeId,
      };

  static FamilleTaxiPartage _familleFromString(String? raw) {
    if (raw == null || raw.isEmpty) return FamilleTaxiPartage.inconnue;
    return FamilleTaxiPartage.values.firstWhere(
      (f) => f.name == raw,
      orElse: () => FamilleTaxiPartage.inconnue,
    );
  }

  /// Séquence ORDONNÉE et dans le sens réel de circulation de la ligne.
  /// Ne jamais mélanger deux directions dans une même instance de Ligne —
  /// créer deux Ligne distinctes (aller / retour) à la source si besoin.
  List<Arret> get tousLesArrets => [
        terminusDepart,
        ...arretsPossibles,
        terminusArrivee,
      ];

  bool peutDesservir(double lat, double lon, {double rayonMetres = 1000}) {
    return tousLesArrets.any((a) {
      final dist = _distance(lat, lon, a.latitude, a.longitude);
      return dist <= rayonMetres;
    });
  }

  /// Conservé pour compatibilité — préférer [arretLePlusProcheAvecIndex]
  /// partout où l'ordre de passage doit être vérifié (routing).
  Arret arretLePlusProche(double lat, double lon) {
    return arretLePlusProcheAvecIndex(lat, lon).arret;
  }

  /// Retourne l'arrêt le plus proche ET sa position dans la séquence,
  /// pour permettre de vérifier que deux arrêts sont dans le bon ordre
  /// (départ AVANT arrivée) dans le sens réel de circulation.
  ArretAvecIndex arretLePlusProcheAvecIndex(double lat, double lon) {
    final tous = tousLesArrets;
    var meilleurIndex = 0;
    var meilleureDistance =
        _distance(lat, lon, tous[0].latitude, tous[0].longitude);

    for (int i = 1; i < tous.length; i++) {
      final d = _distance(lat, lon, tous[i].latitude, tous[i].longitude);
      if (d < meilleureDistance) {
        meilleureDistance = d;
        meilleurIndex = i;
      }
    }
    return ArretAvecIndex(arret: tous[meilleurIndex], index: meilleurIndex);
  }

  double _distance(double lat1, double lon1, double lat2, double lon2) {
    return LocationService.distanceEnMetres(
      lat1: lat1,
      lon1: lon1,
      lat2: lat2,
      lon2: lon2,
    );
  }

  static TransportType _typeFromString(String type) {
    switch (type.toLowerCase()) {
      case 'gbaka':
        return TransportType.gbaka;
      case 'sotra':
        return TransportType.sotra;
      case 'yango':
        return TransportType.yango;
      case 'woro_woro':
      case 'woro-woro':
      case 'woro':
        return TransportType.woroWoro;
      default:
        return TransportType.gbaka;
    }
  }

  static String _typeToString(TransportType type) {
    switch (type) {
      case TransportType.woroWoro:
        return 'woro_woro';
      case TransportType.gbaka:
        return 'gbaka';
      case TransportType.sotra:
        return 'sotra';
      case TransportType.yango:
        return 'yango';
    }
  }
}