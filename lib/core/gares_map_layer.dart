import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/gare.dart';
import '../services/cluster_service.dart';
import '../services/crowdsourcing_service.dart';
import 'map_annotation_manager.dart';
import 'theme/explorer_theme.dart';

/// Affiche les gares et arrêts communautaires sur la carte via **une seule**
/// source GeoJSON (`gares_source`) et quatre `SymbolLayer` natifs, empilés
/// de bas en haut pour le placement inverse de MapLibre :
/// - `gares_label` : noms des arrêts ordinaires (zoom ≥ 14.5) ;
/// - `gares_terminus_label` : noms des terminus/hubs (zoom ≥ 13.0) ;
/// - `gares_badges` : badges des arrêts standards et communautaires (`icon`) ;
/// - `gares_terminus` : badges agrandis (double anneau + socle) des terminus.
///
/// Gestion des collisions : MapLibre résout les collisions de la couche haute
/// vers la couche basse (`gares_terminus` → `gares_badges` → libellés) avec
/// `AllowOverlap: false`, donc les terminus gagnent toujours, aucun badge ne
/// disparaît sous son propre libellé à zoom 17 et les zones denses restent nettes.
class GaresMapLayer {
  GaresMapLayer(
    this.controller, {
    MapAnnotationManager? annotationManager,
    ExplorerAmbience? ambience,
    bool isNight = false,
    ExplorerGraphicsQuality graphicsQuality = ExplorerGraphicsQuality.auto,
    double devicePixelRatio = 2.0,
  }) : _annotationManager = annotationManager ?? MapAnnotationManager(controller),
       _ambience = ambience ?? (isNight ? ExplorerAmbience.night : ExplorerAmbience.day),
       _graphicsQuality = graphicsQuality,
       _pixelRatio = MapAnnotationManager.badgePixelRatioFor(devicePixelRatio);

  static const String sourceId = 'gares_source';
  static const String badgeLayerId = 'gares_badges';
  static const String terminusLayerId = 'gares_terminus';
  static const String terminusLabelLayerId = 'gares_terminus_label';
  static const String labelLayerId = 'gares_label';

  /// Couches interrogées par [hitTest] par ordre de priorité tactile.
  static const List<String> hitLayerIds = [
    terminusLayerId,
    badgeLayerId,
    terminusLabelLayerId,
    labelLayerId,
  ];

  /// Zooms d'apparition des libellés : terminus dès 13.0, autres arrêts à 14.5
  /// afin de garder la carte totalement épurée à l'échelle de la ville (zoom 11).
  static const double _zoomLibellesTerminus = 13.0;
  static const double _zoomLibellesArrets = 14.5;

  final MapLibreMapController controller;
  final MapAnnotationManager _annotationManager;
  final ExplorerAmbience _ambience;
  final ExplorerGraphicsQuality _graphicsQuality;
  final int _pixelRatio;

  GareBadgeRegistrationStats? _lastRegistrationStats;
  GareBadgeRegistrationStats? get lastRegistrationStats =>
      _lastRegistrationStats;

  bool get _economical =>
      _graphicsQuality == ExplorerGraphicsQuality.economical;

  bool _installed = false;
  bool _updating = false;
  List<ArretClusterItem> _derniereListe = const [];
  List<ArretSignale> _derniersArretsSignales = const [];
  bool _sale = false;
  String _signatureEnvoyee = '';

  /// Enregistre les sprites de badges au Canvas une seule fois puis crée la
  /// source et les 4 couches `SymbolLayer`. À appeler dans `_onStyleLoaded`
  /// (ne jamais appeler `removeLayer` pendant un changement de style).
  Future<void> install() async {
    _installed = false;
    _sale = false;
    _signatureEnvoyee = '';

    try {
      _lastRegistrationStats = await _annotationManager.registerGareBadges(
        ambience: _ambience,
        economical: _economical,
        pixelRatio: _pixelRatio,
      );
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer: enregistrement des badges échoué ($e)');
    }

    try {
      await controller.addGeoJsonSource(sourceId, _collectionVide());
    } catch (e) {
      // La source peut déjà exister (style rechargé ou double callback).
      debugPrint('ℹ️ GaresMapLayer: source déjà présente ($e)');
    }

    // Certaines plateformes rappellent `onStyleLoaded` deux fois : on ne
    // recrée que les couches réellement absentes.
    Set<String> couchesExistantes = <String>{};
    try {
      couchesExistantes = (await controller.getLayerIds())
          .map((e) => e.toString())
          .toSet();
    } catch (_) {}

    final invPr = 1.0 / _pixelRatio;
    final palette = ExplorerTheme.paletteFor(_ambience);

    // Ordre des couches (bas → haut) crucial pour MapLibre qui résout les
    // collisions de haut en bas : les libellés sont ajoutés EN DESSOUS des
    // badges afin qu'un nom ne masque jamais un badge à zoom élevé (zoom 17),
    // et `gares_terminus` est tout en haut pour rester prioritaire.
    if (!couchesExistantes.contains(labelLayerId)) {
      await _ajouterCouche(
        labelLayerId,
        () => controller.addSymbolLayer(
          sourceId,
          labelLayerId,
          SymbolLayerProperties(
            textField: const ['get', 'nom'],
            textFont: const ['Open Sans Regular'],
            textSize: const [
              'interpolate',
              ['linear'],
              ['zoom'],
              14.5,
              10.5,
              16.5,
              12,
              18.5,
              13.5,
            ],
            textColor: palette.label,
            textHaloColor: palette.halo,
            textHaloWidth: _economical ? 1.4 : 1.8,
            textAnchor: 'top',
            textOffset: const [0, 1.75],
            textMaxWidth: 8,
            textLineHeight: 1.1,
            textPadding: 2,
            textOptional: true,
            textAllowOverlap: false,
            textIgnorePlacement: false,
          ),
          minzoom: _zoomLibellesArrets,
          enableInteraction: false,
          filter: const [
            '!=',
            ['get', 'terminus'],
            1,
          ],
        ),
      );
    }

    if (!couchesExistantes.contains(terminusLabelLayerId)) {
      await _ajouterCouche(
        terminusLabelLayerId,
        () => controller.addSymbolLayer(
          sourceId,
          terminusLabelLayerId,
          SymbolLayerProperties(
            textField: const ['get', 'nom'],
            textFont: const ['Open Sans Regular'],
            textSize: const [
              'interpolate',
              ['linear'],
              ['zoom'],
              13.0,
              11,
              15.5,
              13,
              18.0,
              15,
            ],
            textColor: palette.label,
            textHaloColor: palette.halo,
            textHaloWidth: _economical ? 1.5 : 2.0,
            textAnchor: 'top',
            textOffset: const [0, 2.1],
            textMaxWidth: 9,
            textLineHeight: 1.1,
            textPadding: 3,
            textOptional: true,
            textAllowOverlap: false,
            textIgnorePlacement: false,
            symbolSortKey: 10,
          ),
          minzoom: _zoomLibellesTerminus,
          enableInteraction: false,
          filter: const [
            '==',
            ['get', 'terminus'],
            1,
          ],
        ),
      );
    }

    if (!couchesExistantes.contains(badgeLayerId)) {
      await _ajouterCouche(
        badgeLayerId,
        () => controller.addSymbolLayer(
          sourceId,
          badgeLayerId,
          SymbolLayerProperties(
            iconImage: const ['get', 'icon'],
            iconSize: [
              'interpolate',
              ['linear'],
              ['zoom'],
              10,
              0.52 * invPr,
              11,
              0.62 * invPr,
              14,
              0.96 * invPr,
              17,
              1.22 * invPr,
              19,
              1.34 * invPr,
            ],
            iconAnchor: 'center',
            iconAllowOverlap: false,
            iconIgnorePlacement: false,
            iconPadding: 2,
            symbolSortKey: const [
              'case',
              ['==', ['get', 'community'], 1],
              5,
              1,
            ],
          ),
          enableInteraction: false,
          filter: const [
            '!=',
            ['get', 'terminus'],
            1,
          ],
        ),
      );
    }

    if (!couchesExistantes.contains(terminusLayerId)) {
      await _ajouterCouche(
        terminusLayerId,
        () => controller.addSymbolLayer(
          sourceId,
          terminusLayerId,
          SymbolLayerProperties(
            iconImage: const ['get', 'icon'],
            iconSize: [
              'interpolate',
              ['linear'],
              ['zoom'],
              10,
              0.58 * invPr,
              11,
              0.68 * invPr,
              14,
              1.00 * invPr,
              17,
              1.24 * invPr,
              19,
              1.34 * invPr,
            ],
            iconAnchor: 'center',
            iconAllowOverlap: false,
            iconIgnorePlacement: false,
            iconPadding: 1,
            symbolSortKey: 10,
          ),
          enableInteraction: false,
          filter: const [
            '==',
            ['get', 'terminus'],
            1,
          ],
        ),
      );
    }

    _installed = true;

    if (_derniereListe.isNotEmpty || _derniersArretsSignales.isNotEmpty) {
      await _appliquer(_derniereListe, _derniersArretsSignales);
    }
  }

  Future<void> _ajouterCouche(String id, Future<void> Function() ajout) async {
    try {
      await ajout();
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer: couche $id non créée ($e)');
    }
  }

  /// Remplace les gares réseau de la source (une seule opération native).
  Future<void> update(List<ArretClusterItem> items) async {
    _derniereListe = items;
    if (!_installed) {
      _sale = true;
      return;
    }
    if (_updating) {
      _sale = true;
      return;
    }
    await _appliquer(_derniereListe, _derniersArretsSignales);
  }

  /// Met à jour les arrêts signalés par la communauté dans la même source GeoJSON.
  Future<void> updateArretsSignales(List<ArretSignale> arrets) async {
    _derniersArretsSignales = arrets;
    if (!_installed) {
      _sale = true;
      return;
    }
    if (_updating) {
      _sale = true;
      return;
    }
    await _appliquer(_derniereListe, _derniersArretsSignales);
  }

  Future<void> _appliquer(
    List<ArretClusterItem> items,
    List<ArretSignale> arretsSignales,
  ) async {
    _updating = true;
    try {
      var courant = items;
      var courantSignales = arretsSignales;
      while (true) {
        _sale = false;
        // Inutile de renvoyer la même sélection : un simple déplacement de
        // caméra dans la même zone ne doit pas coûter un transfert natif.
        final signature = _signature(courant, courantSignales);
        if (signature != _signatureEnvoyee) {
          await controller.setGeoJsonSource(
            sourceId,
            construireGeoJson(courant, arretsSignales: courantSignales),
          );
          _signatureEnvoyee = signature;
        }
        if (!_sale ||
            (identical(courant, _derniereListe) &&
                identical(courantSignales, _derniersArretsSignales))) {
          break;
        }
        courant = _derniereListe;
        courantSignales = _derniersArretsSignales;
      }
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer.update erreur: $e');
    } finally {
      _updating = false;
    }
  }

  static String _signature(
    List<ArretClusterItem> items,
    List<ArretSignale> arretsSignales,
  ) {
    final garesSig = items
        .map(
          (e) =>
              '${e.id}\u0001${e.nom}\u0001${e.type.name}\u0001'
              '${e.prix}\u0001${e.ligneNom}\u0001${e.estTerminus ? 1 : 0}\u0001'
              '${e.ligneIds.join(',')}',
        )
        .join('\u0002');
    final commSig = arretsSignales
        .map(
          (a) =>
              '${a.id ?? ''}\u0001${a.nom}\u0001${a.typeTransport.name}\u0001'
              '${a.statut}\u0001${a.latitude.toStringAsFixed(4)}\u0001'
              '${a.longitude.toStringAsFixed(4)}',
        )
        .join('\u0002');
    return '$garesSig\u0003$commSig';
  }

  /// Retrouve la gare la plus proche du point touché, pour ouvrir sa fiche.
  Future<ArretClusterItem?> hitTest(math.Point<double> point) async {
    if (!_installed) return null;

    List features = const [];
    try {
      // Sur Web, maplibre_gl_web mappe `rect` vers [[left, bottom], [right, top]].
      // Avec `Rect.fromCircle` (top < bottom), y1 > y2 peut produire une boîte
      // inversée selon la version de MapLibre GL JS : on passe donc top >= bottom
      // sur Web pour envoyer [[x - r, y - r], [x + r, y + r]].
      final rect = kIsWeb
          ? Rect.fromLTRB(
              point.x - 22,
              point.y + 22,
              point.x + 22,
              point.y - 22,
            )
          : Rect.fromCircle(
              center: Offset(point.x, point.y),
              radius: 22,
            );
      features = await controller.queryRenderedFeaturesInRect(
        rect,
        hitLayerIds,
        null,
      );
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer.hitTest rect: $e');
    }

    // Repli sur le point exact si la requête par rectangle échoue ou renvoie vide
    // (ex. différence de convention y1/y2 ou version MapLibre GL JS).
    if (features.isEmpty) {
      try {
        features = await controller.queryRenderedFeatures(
          point,
          hitLayerIds,
          null,
        );
      } catch (e2) {
        debugPrint('⚠️ GaresMapLayer.hitTest point: $e2');
        return null;
      }
    }

    for (final raw in features) {
      final item = _itemDepuisFeature(raw);
      if (item != null) return item;
    }
    return null;
  }

  ArretClusterItem? _itemDepuisFeature(dynamic raw) {
    if (raw is! Map) return null;
    final properties = raw['properties'];
    final geometry = raw['geometry'];
    if (properties is! Map || geometry is! Map) return null;

    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;
    final lon = (coordinates[0] as num?)?.toDouble();
    final lat = (coordinates[1] as num?)?.toDouble();
    if (lat == null || lon == null) return null;

    final typeName = properties['type']?.toString();
    final type = TransportType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => TransportType.sotra,
    );

    final terminus = properties['terminus'];
    final ligneIds = _parseLigneIds(properties['ligneIds']);
    return ArretClusterItem(
      position: LatLng(lat, lon),
      nom: properties['nom']?.toString() ?? 'Gare',
      type: type,
      ligneNom: properties['ligne']?.toString() ?? '',
      prix: (properties['prix'] as num?)?.toInt() ?? 0,
      estTerminus: terminus == 1 || terminus == true || terminus == '1',
      ligneIds: ligneIds,
    );
  }

  static List<String> _parseLigneIds(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw
          .map((e) => e?.toString().trim() ?? '')
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return const [];
    return text
        .split('|')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  static Map<String, dynamic> _collectionVide() => <String, dynamic>{
    'type': 'FeatureCollection',
    'features': const <Map<String, dynamic>>[],
  };

  /// Convertit les gares (et les arrêts communautaires éventuels) en
  /// `FeatureCollection` GeoJSON.
  ///
  /// Fonction pure (testable) : la propriété `type` reste une chaîne libre et
  /// la propriété `icon` sélectionne directement le sprite Canvas via
  /// `MapAnnotationManager.badgeImageIdForMode`.
  static Map<String, dynamic> construireGeoJson(
    List<ArretClusterItem> items, {
    List<ArretSignale> arretsSignales = const [],
  }) {
    final features = <Map<String, dynamic>>[];
    for (final item in items) {
      final mode = item.type.name;
      features.add(<String, dynamic>{
        'type': 'Feature',
        'id': item.id,
        'properties': <String, dynamic>{
          'nom': item.nom,
          'type': mode,
          'ligne': item.ligneNom,
          'ligneIds': item.ligneIds.join('|'),
          'prix': item.prix,
          'terminus': item.estTerminus ? 1 : 0,
          'community': 0,
          'statut': '',
          'icon': MapAnnotationManager.badgeImageIdForMode(
            mode,
            isTerminus: item.estTerminus,
          ),
        },
        'geometry': <String, dynamic>{
          'type': 'Point',
          'coordinates': <double>[
            item.location.longitude,
            item.location.latitude,
          ],
        },
      });
    }

    for (var i = 0; i < arretsSignales.length; i++) {
      final arret = arretsSignales[i];
      if (!arret.latitude.isFinite ||
          !arret.longitude.isFinite ||
          (arret.latitude == 0 && arret.longitude == 0)) {
        continue;
      }
      final mode = arret.typeTransport.name;
      final isValide = arret.statut == 'valide';
      features.add(<String, dynamic>{
        'type': 'Feature',
        'id': 'community-${arret.id ?? i}',
        'properties': <String, dynamic>{
          'nom': arret.nom,
          'type': mode,
          'ligne': isValide
              ? 'Arrêt vérifié par la communauté'
              : 'Arrêt signalé (en attente)',
          'prix': 0,
          'terminus': 0,
          'community': 1,
          'statut': arret.statut,
          'icon': MapAnnotationManager.badgeImageIdForMode(
            mode,
            communityStatus: arret.statut,
          ),
        },
        'geometry': <String, dynamic>{
          'type': 'Point',
          'coordinates': <double>[arret.longitude, arret.latitude],
        },
      });
    }

    return <String, dynamic>{'type': 'FeatureCollection', 'features': features};
  }
}
