import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/gare.dart';
import '../models/ligne.dart';

/// Arrêt principal sélectionné pour l'aperçu d'une ligne (« Voir le trajet »).
class ArretPrincipalPreview {
  const ArretPrincipalPreview({
    required this.arret,
    required this.indexDansLigne,
    required this.estTerminus,
    required this.nbLignes,
  });

  final Arret arret;
  final int indexDansLigne;
  final bool estTerminus;

  /// Nombre de **routes distinctes** (aller/retour comptés une seule fois)
  /// passant par ce nœud d'arrêt.
  final int nbLignes;

  /// Libellé factuel strict (`"1 ligne à moins de 200 m"` ou
  /// `"N lignes à moins de 200 m"`, jamais « affluence »).
  String get libelleCorrespondances =>
      LinePreviewService.libelleNombreLignes(nbLignes);
}

/// Regroupe les sens aller et retour d'une même route ([Ligne.routeKey])
/// desservant une gare.
class RouteDirectionGroup {
  const RouteDirectionGroup({
    required this.routeKey,
    required this.lignes,
    this.aller,
    this.retour,
  });

  final String routeKey;

  /// Toutes les directions connues pour cette route (en général 1 ou 2).
  final List<Ligne> lignes;
  final Ligne? aller;
  final Ligne? retour;

  /// Direction affichée par défaut : préfère une direction dont le tracé est
  /// exploitable, puis l'aller, sinon la première disponible.
  Ligne get principale {
    if (aller != null && LinePreviewService.aTraceExploitable(aller!)) {
      return aller!;
    }
    if (retour != null && LinePreviewService.aTraceExploitable(retour!)) {
      return retour!;
    }
    return aller ?? retour ?? lignes.first;
  }

  /// Vrai si les deux sens (aller et retour) sont présents pour cette route.
  bool get aAllerEtRetour => aller != null && retour != null;

  /// Vrai si au moins une direction de cette route dispose d'un tracé
  /// exploitable pour « Voir le trajet ».
  bool get aTraceExploitable =>
      lignes.any(LinePreviewService.aTraceExploitable);

  /// Courte explication affichée quand la route est désactivée, ou `null`.
  String? get raisonIndisponible => aTraceExploitable
      ? null
      : LinePreviewService.raisonTraceIndisponible(principale);

  TransportType get type => principale.type;
  int get prix => principale.prix;
  String get nomAffiche => principale.nom;

  /// Texte de recherche normalisé (nom, terminus et mode).
  String get texteRechercheNormalise {
    final buffer = StringBuffer(nomAffiche)
      ..write(' ')
      ..write(principale.terminusDepart.nom)
      ..write(' ')
      ..write(principale.terminusArrivee.nom)
      ..write(' ')
      ..write(LinePreviewService.libelleMode(type));
    if (retour != null) {
      buffer
        ..write(' ')
        ..write(retour!.nom);
    }
    return LinePreviewService.normaliserRecherche(buffer.toString());
  }
}

/// Service pur (sans dépendance UI ni carte) pour préparer l'aperçu d'une ligne :
/// - disponibilité du tracé (garde SOTRA sans arrêts intermédiaires),
/// - sélection des arrêts principaux et comptage des correspondances par route
///   distincte (`Ligne.routeKey`),
/// - calcul des bornes géographiques (`LatLngBounds`) pour le zoom caméra.
class LinePreviewService {
  LinePreviewService._();

  /// Distance minimale entre deux terminus pour accepter un repli sans arrêts
  /// intermédiaires (en dessous de 300 m, les coordonnées sont suspectes).
  static const double distanceMinTerminusMetres = 300.0;

  /// Libellé factuel strict (`"1 ligne à moins de 200 m"` ou
  /// `"N lignes à moins de 200 m"`, jamais « affluence »).
  static String libelleNombreLignes(int nbLignes) => nbLignes <= 1
      ? '1 ligne à moins de 200 m'
      : '$nbLignes lignes à moins de 200 m';

  /// Libellé lisible du mode de transport.
  static String libelleMode(TransportType type) => switch (type) {
    TransportType.sotra => 'SOTRA',
    TransportType.gbaka => 'Gbaka',
    TransportType.woroWoro => 'Woro-Woro',
    TransportType.yango => 'Transport',
  };

  /// Normalise une chaîne pour une recherche tolérante aux accents et à la casse.
  static String normaliserRecherche(String valeur) {
    const remplacements = <String, String>{
      'à': 'a',
      'â': 'a',
      'ä': 'a',
      'á': 'a',
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'î': 'i',
      'ï': 'i',
      'í': 'i',
      'ô': 'o',
      'ö': 'o',
      'ó': 'o',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ú': 'u',
      'ç': 'c',
      'œ': 'oe',
      'æ': 'ae',
    };
    final lower = valeur.toLowerCase();
    final out = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      out.write(remplacements[ch] ?? ch);
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Regroupe par [Ligne.routeKey] (aller et retour réunis) toutes les routes
  /// desservant une gare donnée :
  /// - lignes explicitement liées par [ligneIds] (transportés via GeoJSON),
  /// - plus toute ligne de [toutesLesLignes] ayant au moins un arrêt à moins
  ///   de [rayonMetres] (200 m par défaut) de ([latitude], [longitude]).
  ///
  /// Les routes avec tracé exploitable sont triées en premier, puis par ordre
  /// alphabétique du nom.
  static List<RouteDirectionGroup> regrouperRoutesPourGare({
    required double latitude,
    required double longitude,
    required List<Ligne> toutesLesLignes,
    List<String> ligneIds = const [],
    double rayonMetres = 200.0,
  }) {
    if (toutesLesLignes.isEmpty) return const [];

    final idsCibles = ligneIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    // Indexe toutes les directions par routeKey pour regrouper A + R.
    final parRouteKey = <String, List<Ligne>>{};
    for (final ligne in toutesLesLignes) {
      parRouteKey.putIfAbsent(ligne.routeKey, () => <Ligne>[]).add(ligne);
    }

    final routeKeysRetenues = <String>{};
    for (final ligne in toutesLesLignes) {
      if (routeKeysRetenues.contains(ligne.routeKey)) continue;

      if (idsCibles.contains(ligne.id)) {
        routeKeysRetenues.add(ligne.routeKey);
        continue;
      }

      for (final arret in ligne.tousLesArrets) {
        if (distanceMetres(
              latitude,
              longitude,
              arret.latitude,
              arret.longitude,
            ) <=
            rayonMetres) {
          routeKeysRetenues.add(ligne.routeKey);
          break;
        }
      }
    }

    final groupes = <RouteDirectionGroup>[];
    for (final routeKey in routeKeysRetenues) {
      final directions = parRouteKey[routeKey];
      if (directions == null || directions.isEmpty) continue;

      Ligne? aller;
      Ligne? retour;
      for (final d in directions) {
        if (d.id.endsWith('_A')) {
          aller ??= d;
        } else if (d.id.endsWith('_R')) {
          retour ??= d;
        }
      }
      if (aller == null && retour == null && directions.length >= 2) {
        aller = directions[0];
        retour = directions[1];
      }

      groupes.add(
        RouteDirectionGroup(
          routeKey: routeKey,
          lignes: List<Ligne>.unmodifiable(directions),
          aller: aller,
          retour: retour,
        ),
      );
    }

    groupes.sort((a, b) {
      if (a.aTraceExploitable != b.aTraceExploitable) {
        return a.aTraceExploitable ? -1 : 1;
      }
      return normaliserRecherche(a.nomAffiche)
          .compareTo(normaliserRecherche(b.nomAffiche));
    });

    return List<RouteDirectionGroup>.unmodifiable(groupes);
  }

  /// Retourne `true` si la ligne dispose d'un tracé exploitable pour « Voir le trajet ».
  static bool aTraceExploitable(Ligne ligne) =>
      raisonTraceIndisponible(ligne) == null;

  /// Retourne une courte explication si le tracé de [ligne] n'est pas
  /// exploitable (ex. bouton désactivé sur SOTRA sans tracé), ou `null` si OK.
  static String? raisonTraceIndisponible(Ligne ligne) {
    final shapeId = ligne.shapeId?.trim();
    if (shapeId != null && shapeId.isNotEmpty) return null;

    final arrets = ligne.tousLesArrets;
    if (arrets.length >= 3) return null;

    if (ligne.type == TransportType.sotra) {
      return 'Tracé détaillé non disponible pour cette ligne SOTRA.';
    }

    final distTerminus = distanceMetres(
      ligne.terminusDepart.latitude,
      ligne.terminusDepart.longitude,
      ligne.terminusArrivee.latitude,
      ligne.terminusArrivee.longitude,
    );
    if (distTerminus < distanceMinTerminusMetres) {
      return 'Tracé détaillé non disponible pour cette ligne.';
    }

    return null;
  }

  /// Compte, pour un arrêt donné, le nombre de **routes distinctes**
  /// (`Ligne.routeKey`, indépendamment du sens aller `_A` / retour `_R`)
  /// ayant au moins un arrêt dans un rayon de [rayonNoeudMetres].
  static int compterLignesAuNoeud(
    Arret arret, {
    required List<Ligne> toutesLesLignes,
    double rayonNoeudMetres = 200.0,
  }) {
    final routes = <String>{};
    for (final autre in toutesLesLignes) {
      if (routes.contains(autre.routeKey)) continue;
      for (final candidat in autre.tousLesArrets) {
        if (distanceMetres(
              arret.latitude,
              arret.longitude,
              candidat.latitude,
              candidat.longitude,
            ) <=
            rayonNoeudMetres) {
          routes.add(autre.routeKey);
          break;
        }
      }
    }
    return routes.length;
  }

  /// Sélectionne les arrêts principaux de [ligne] dans l'ordre du trajet :
  /// 1) toujours le terminus de départ et le terminus d'arrivée ;
  /// 2) les meilleurs arrêts intermédiaires par nombre de routes distinctes en
  ///    correspondance (`nbLignes`), espacés d'au moins [espacementMinMetres] ;
  /// 3) plafonné à [maxArrets] (par défaut 7) et remis dans l'ordre de passage.
  static List<ArretPrincipalPreview> extraireArretsPrincipaux(
    Ligne ligne, {
    required List<Ligne> toutesLesLignes,
    double rayonNoeudMetres = 200.0,
    double espacementMinMetres = 400.0,
    int maxArrets = 7,
  }) {
    final arrets = ligne.tousLesArrets;
    if (arrets.isEmpty) return const [];

    // Assure que la ligne courante est toujours comptée même si l'appelant
    // ne l'a pas incluse dans toutesLesLignes.
    final corpus = toutesLesLignes.any((l) => l.routeKey == ligne.routeKey)
        ? toutesLesLignes
        : <Ligne>[ligne, ...toutesLesLignes];

    final evaluations = <ArretPrincipalPreview>[];
    for (var i = 0; i < arrets.length; i++) {
      final a = arrets[i];
      final count = compterLignesAuNoeud(
        a,
        toutesLesLignes: corpus,
        rayonNoeudMetres: rayonNoeudMetres,
      );
      evaluations.add(
        ArretPrincipalPreview(
          arret: a,
          indexDansLigne: i,
          estTerminus: i == 0 || i == arrets.length - 1,
          nbLignes: math.max(1, count),
        ),
      );
    }

    if (evaluations.length <= maxArrets) {
      return List<ArretPrincipalPreview>.unmodifiable(evaluations);
    }

    final choisis = <ArretPrincipalPreview>[
      evaluations.first,
      evaluations.last,
    ];

    final intermediaires = evaluations.sublist(1, evaluations.length - 1)
      ..sort((a, b) {
        final cmp = b.nbLignes.compareTo(a.nbLignes);
        if (cmp != 0) return cmp;
        return a.indexDansLigne.compareTo(b.indexDansLigne);
      });

    for (final candidat in intermediaires) {
      if (choisis.length >= maxArrets) break;
      final tropProche = choisis.any(
        (existant) =>
            distanceMetres(
              existant.arret.latitude,
              existant.arret.longitude,
              candidat.arret.latitude,
              candidat.arret.longitude,
            ) <
            espacementMinMetres,
      );
      if (!tropProche) {
        choisis.add(candidat);
      }
    }

    choisis.sort((a, b) => a.indexDansLigne.compareTo(b.indexDansLigne));
    return List<ArretPrincipalPreview>.unmodifiable(choisis);
  }

  /// Calcule la boîte englobante [LatLngBounds] d'un tracé pour le cadrage caméra.
  static LatLngBounds? calculerBounds(List<LatLng> points) {
    if (points.isEmpty) return null;

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLon = points.first.longitude;
    var maxLon = points.first.longitude;

    for (final p in points) {
      if (!p.latitude.isFinite || !p.longitude.isFinite) continue;
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }

    // Assure une boîte non dégénérée si tous les points sont identiques.
    const minSpan = 0.002;
    if ((maxLat - minLat) < minSpan) {
      minLat -= minSpan / 2;
      maxLat += minSpan / 2;
    }
    if ((maxLon - minLon) < minSpan) {
      minLon -= minSpan / 2;
      maxLon += minSpan / 2;
    }

    return LatLngBounds(
      southwest: LatLng(minLat, minLon),
      northeast: LatLng(maxLat, maxLon),
    );
  }

  /// Distance Haversine en mètres entre deux points GPS.
  static double distanceMetres(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return 2 * r * math.asin(math.sqrt(a.clamp(0.0, 1.0)));
  }
}
