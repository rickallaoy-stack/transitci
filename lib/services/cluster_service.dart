import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/gare.dart';
import '../models/ligne.dart';

/// Une gare (ou un arrêt) affichable sur la carte d'accueil.
///
/// Les doublons (une même gare desservie par plusieurs lignes) sont fusionnés
/// par [ClusterService.construireItems] : [ligneNom] regroupe alors les lignes
/// concernées et [prix] retient le tarif le plus bas.
class ArretClusterItem {
  ArretClusterItem({
    required LatLng position,
    required this.nom,
    required this.type,
    required this.ligneNom,
    required this.prix,
    this.estTerminus = false,
    List<String> ligneIds = const [],
  }) : _position = position,
       ligneIds = List<String>.unmodifiable(ligneIds);

  final String nom;
  final TransportType type;
  final String ligneNom;
  final int prix;
  final bool estTerminus;
  final List<String> ligneIds;
  final LatLng _position;

  LatLng get location => _position;

  /// Identifiant stable, utilisé comme `id` de la feature GeoJSON.
  String get id {
    final slug = nom
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return 'gare-${slug.isEmpty ? 'arret' : slug}-'
        '${_position.latitude.toStringAsFixed(4)}-'
        '${_position.longitude.toStringAsFixed(4)}';
  }
}

/// Prépare les gares à afficher et prévient l'écran quand la liste visible
/// change (déplacement ou zoom de la caméra).
///
/// Le rendu n'utilise plus un `Symbol` par gare : l'écran pousse une seule
/// `FeatureCollection` GeoJSON dans une source MapLibre. C'est ce qui évite
/// les centaines d'appels `addSymbol`/`removeSymbol` qui saturaient la carte
/// et faisaient planter l'application au rafraîchissement.
class ClusterService {
  static const int _maxLignesCarte = 80;
  static const int _maxArretsParLigne = 20;
  static const int _maxItemsCarte = 1200;

  /// Nombre maximum de gares envoyées à MapLibre selon le zoom.
  /// En dessous de 12, on garde la carte lisible et légère.
  static int _plafondPourZoom(double zoom) {
    if (zoom < 11) return 180;
    if (zoom < 12.5) return 260;
    if (zoom < 15) return 450;
    return 650;
  }

  static Function(List<ArretClusterItem>)? _onItemsUpdated;
  static CameraPosition? _cameraPosition;
  static List<ArretClusterItem> _items = const [];
  static List<dynamic> _arretsSupabase = const [];
  static List<Ligne> _lignes = const [];
  static bool _initialise = false;

  /// Vrai dès qu'une première liste de gares a été poussée vers la carte.
  static bool get estInitialise => _initialise;

  /// Liste en lecture seule des gares déjà dédoublonnées en mémoire (utile
  /// pour les écrans secondaires comme la navigation sans perturber le
  /// callback de l'écran d'accueil).
  static List<ArretClusterItem> get itemsCourants => List.unmodifiable(_items);

  static void initialiser({
    required Function(List<ArretClusterItem>) onItemsUpdated,
    required List<Ligne> lignes,
    List<dynamic> arretsSupabase = const [],
  }) {
    _onItemsUpdated = onItemsUpdated;
    _lignes = lignes;
    _arretsSupabase = arretsSupabase;
    _initialise = true;
    _items = construireItems(lignes: lignes, arretsSupabase: arretsSupabase);
    _mettreAJourMarqueurs();
  }

  /// Recalcule les gares quand de nouvelles lignes arrivent (cache puis réseau)
  /// sans attendre un déplacement de la caméra.
  static void mettreAJourLignes(List<Ligne> lignes) {
    if (!_initialise) return;
    if (identical(lignes, _lignes)) return;
    _lignes = lignes;
    _items = construireItems(lignes: lignes, arretsSupabase: _arretsSupabase);
    _mettreAJourMarqueurs();
  }

  static void mettreAJourCamera(CameraPosition position) {
    _cameraPosition = position;
  }

  static void onCameraIdle() {
    _mettreAJourMarqueurs();
  }

  static List<ArretClusterItem> construireItems({
    required List<Ligne> lignes,
    List<dynamic> arretsSupabase = const [],
  }) {
    final parCle = <String, _GareAccumulee>{};

    void ajouter({
      required double latitude,
      required double longitude,
      required String nom,
      required TransportType type,
      required String ligne,
      String ligneId = '',
      required int prix,
      required bool terminus,
      bool seulementSiExistante = false,
    }) {
      if (!_positionValide(latitude, longitude)) return;

      final libelle = nom.trim().isEmpty ? 'Gare' : nom.trim();
      // 3 décimales ≈ 110 m : assez large pour fusionner les doublons de
      // coordonnées d'une même gare, assez fin pour ne pas mélanger deux gares.
      final cle =
          '${libelle.toLowerCase()}|'
          '${latitude.toStringAsFixed(3)}|'
          '${longitude.toStringAsFixed(3)}';
      final existante = parCle[cle];
      if (existante == null) {
        if (seulementSiExistante || parCle.length >= _maxItemsCarte) return;
        parCle[cle] = _GareAccumulee(
          position: LatLng(latitude, longitude),
          nom: libelle,
          type: type,
          ligne: ligne,
          ligneId: ligneId,
          prix: prix,
          estTerminus: terminus,
        );
      } else {
        existante.fusionner(
          ligne: ligne,
          ligneId: ligneId,
          prix: prix,
          terminus: terminus,
        );
      }
    }

    // Équilibrage entre types : on évite qu'un type (les woro-woro) sature la
    // carte avant que les SOTRA n'aient la moindre chance d'apparaître.
    final parType = <TransportType, List<Ligne>>{};
    for (final ligne in lignes) {
      parType.putIfAbsent(ligne.type, () => []).add(ligne);
    }

    final typesPresents = parType.keys.toList();
    final lignesEquilibrees = <Ligne>[];
    int index = 0;
    while (lignesEquilibrees.length < _maxLignesCarte) {
      bool auMoinsUnAjout = false;
      for (final type in typesPresents) {
        final liste = parType[type]!;
        if (index < liste.length) {
          lignesEquilibrees.add(liste[index]);
          auMoinsUnAjout = true;
          if (lignesEquilibrees.length >= _maxLignesCarte) break;
        }
      }
      if (!auMoinsUnAjout) break;
      index++;
    }

    for (final ligne in lignesEquilibrees) {
      if (parCle.length >= _maxItemsCarte) break;

      ajouter(
        latitude: ligne.terminusDepart.latitude,
        longitude: ligne.terminusDepart.longitude,
        nom: ligne.terminusDepart.nom,
        type: ligne.type,
        ligne: ligne.nom,
        ligneId: ligne.id,
        prix: ligne.prix,
        terminus: true,
      );
      ajouter(
        latitude: ligne.terminusArrivee.latitude,
        longitude: ligne.terminusArrivee.longitude,
        nom: ligne.terminusArrivee.nom,
        type: ligne.type,
        ligne: ligne.nom,
        ligneId: ligne.id,
        prix: ligne.prix,
        terminus: true,
      );

      for (final arret in ligne.arretsPossibles.take(_maxArretsParLigne)) {
        ajouter(
          latitude: arret.latitude,
          longitude: arret.longitude,
          nom: arret.nom,
          type: ligne.type,
          ligne: ligne.nom,
          ligneId: ligne.id,
          prix: ligne.prix,
          terminus: false,
        );
      }
    }

    // Enrichit les ligneIds des gares déjà retenues avec le reste du réseau
    // sans ajouter de nouveaux points sur la carte.
    final idsDejaParcourues = {for (final l in lignesEquilibrees) l.id};
    for (final ligne in lignes) {
      if (idsDejaParcourues.contains(ligne.id)) continue;
      for (final arret in ligne.tousLesArrets) {
        ajouter(
          latitude: arret.latitude,
          longitude: arret.longitude,
          nom: arret.nom,
          type: ligne.type,
          ligne: ligne.nom,
          ligneId: ligne.id,
          prix: ligne.prix,
          terminus:
              identical(arret, ligne.terminusDepart) ||
              identical(arret, ligne.terminusArrivee),
          seulementSiExistante: true,
        );
      }
    }

    for (final arret in arretsSupabase) {
      try {
        ajouter(
          latitude: (arret['latitude'] as num).toDouble(),
          longitude: (arret['longitude'] as num).toDouble(),
          nom: arret['nom']?.toString() ?? 'Arrêt',
          type: TransportType.sotra,
          ligne: arret['ligne']?.toString() ?? '',
          ligneId:
              arret['ligneId']?.toString() ??
              arret['id']?.toString() ??
              '',
          prix: int.tryParse(arret['prix']?.toString() ?? '') ?? 200,
          terminus: false,
        );
      } catch (_) {}
    }

    final items = parCle.values.map((g) => g.toItem()).toList();
    // Les terminus passent en premier : ils sont prioritaires pour l'affichage
    // des libellés et pour le plafonnement par zoom.
    items.sort((a, b) {
      if (a.estTerminus != b.estTerminus) return a.estTerminus ? -1 : 1;
      return a.nom.toLowerCase().compareTo(b.nom.toLowerCase());
    });

    debugPrint(
      '📍 Gares cartographiées : ${items.length} '
      '(depuis ${lignesEquilibrees.length} lignes, '
      '${arretsSupabase.length} arrêts Supabase)',
    );
    return List<ArretClusterItem>.unmodifiable(items);
  }

  static bool _positionValide(double lat, double lon) {
    if (!lat.isFinite || !lon.isFinite) return false;
    if (lat.abs() > 90 || lon.abs() > 180) return false;
    return !(lat == 0 && lon == 0);
  }

  static void _mettreAJourMarqueurs() {
    final callback = _onItemsUpdated;
    if (callback == null || !_initialise) return;

    final center = _cameraPosition?.target;
    final zoom = _cameraPosition?.zoom ?? 14;

    var visibles = _items;
    if (center != null) {
      final distances = <ArretClusterItem, double>{
        for (final item in _items) item: _distance(item.location, center),
      };
      final tries = List<ArretClusterItem>.of(_items);
      tries.sort((a, b) {
        // Les terminus restent prioritaires pour le placement des libellés.
        if (a.estTerminus != b.estTerminus) return a.estTerminus ? -1 : 1;
        return distances[a]!.compareTo(distances[b]!);
      });
      visibles = tries;
    }

    callback(visibles.take(_plafondPourZoom(zoom)).toList(growable: false));
  }

  static double _distance(LatLng a, LatLng b) {
    return ((a.latitude - b.latitude).abs() +
        (a.longitude - b.longitude).abs());
  }
}

class _GareAccumulee {
  _GareAccumulee({
    required this.position,
    required this.nom,
    required this.type,
    required String ligne,
    required String ligneId,
    required this.prix,
    required this.estTerminus,
  }) : lignes = <String>{if (ligne.isNotEmpty) ligne},
       ligneIds = <String>{if (ligneId.isNotEmpty) ligneId};

  final LatLng position;
  final String nom;
  final TransportType type;
  final Set<String> lignes;
  final Set<String> ligneIds;
  int prix;
  bool estTerminus;

  void fusionner({
    required String ligne,
    required String ligneId,
    required int prix,
    required bool terminus,
  }) {
    if (ligne.isNotEmpty && lignes.length < 4) lignes.add(ligne);
    if (ligneId.isNotEmpty) ligneIds.add(ligneId);
    if (prix > 0 && (this.prix <= 0 || prix < this.prix)) this.prix = prix;
    estTerminus = estTerminus || terminus;
  }

  ArretClusterItem toItem() => ArretClusterItem(
    position: position,
    nom: nom,
    type: type,
    ligneNom: lignes.isEmpty ? '' : lignes.join(' · '),
    prix: prix,
    estTerminus: estTerminus,
    ligneIds: ligneIds.toList(growable: false),
  );
}
