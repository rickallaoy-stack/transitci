import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/gare.dart';
import '../services/cluster_service.dart';

/// Affiche les gares sur la carte d'accueil.
///
/// Tout passe par **une seule** source GeoJSON et quatre couches natives
/// (halo, pastille, anneau de terminus, libellés). Mettre à jour la carte
/// revient donc à un unique `setGeoJsonSource`, au lieu d'ajouter puis de
/// supprimer des centaines de `Symbol` à chaque déplacement — c'est ce qui
/// rendait la carte lourde et provoquait le crash au rafraîchissement.
///
/// Les libellés sont dessinés par MapLibre : il gère lui-même les collisions,
/// donc les noms restent lisibles sans surcharger la carte.
class GaresMapLayer {
  GaresMapLayer(this.controller, {required bool isNight}) : _isNight = isNight;

  static const String sourceId = 'gares_source';
  static const String circleLayerId = 'gares_cercle';
  static const String labelLayerId = 'gares_label';
  static const String _haloLayerId = 'gares_halo';
  static const String _terminusLayerId = 'gares_terminus';

  static const List<String> _hitLayerIds = [circleLayerId, labelLayerId];

  /// Zooms sous lesquels les libellés ne sont pas affichés : à l'échelle de la
  /// ville ils se chevaucheraient, les pastilles suffisent.
  static const double _zoomLibelles = 12.5;

  /// Couleur de chaque type de transport, partagée par les couches MapLibre.
  static const List<Object> _couleurParType = [
    'match',
    ['get', 'type'],
    'woroWoro',
    '#FF6B2B',
    'gbaka',
    '#00C896',
    'sotra',
    '#2196F3',
    'yango',
    '#FFCC00',
    '#9E9E9E',
  ];

  final MapLibreMapController controller;
  final bool _isNight;

  bool _installed = false;
  bool _updating = false;
  List<ArretClusterItem> _derniereListe = const [];
  bool _sale = false;
  String _signatureEnvoyee = '';

  /// Crée la source et les couches. À appeler après chaque chargement de style
  /// (MapLibre supprime les couches personnalisées quand le style change).
  Future<void> install() async {
    _installed = false;
    _sale = false;
    _signatureEnvoyee = '';

    try {
      await controller.addGeoJsonSource(sourceId, _collectionVide());
    } catch (e) {
      // La source peut déjà exister (style rechargé ou double callback).
      debugPrint('ℹ️ GaresMapLayer: source déjà présente ($e)');
    }

    // Certaines plateformes rappellent `onStyleLoaded` deux fois : on ne
    // recrée que les couches réellement absentes, sinon `addCircleLayer`
    // lèverait une exception et plus aucune mise à jour ne passerait.
    Set<String> couchesExistantes = <String>{};
    try {
      couchesExistantes = (await controller.getLayerIds())
          .map((e) => e.toString())
          .toSet();
    } catch (_) {}

    if (!couchesExistantes.contains(_haloLayerId)) {
      await _ajouterCouche(
        _haloLayerId,
        () => controller.addCircleLayer(
          sourceId,
          _haloLayerId,
          const CircleLayerProperties(
            circleColor: _couleurParType,
            circleOpacity: 0.16,
            circleBlur: 0.55,
            circleRadius: [
              'interpolate',
              ['linear'],
              ['zoom'],
              10,
              8,
              13,
              13,
              16,
              20,
              18,
              28,
            ],
          ),
        ),
      );
    }

    if (!couchesExistantes.contains(circleLayerId)) {
      await _ajouterCouche(
        circleLayerId,
        () => controller.addCircleLayer(
          sourceId,
          circleLayerId,
          CircleLayerProperties(
            circleColor: _couleurParType,
            circleRadius: const [
              'interpolate',
              ['linear'],
              ['zoom'],
              10,
              3,
              12,
              4,
              14,
              6,
              16,
              8,
              18,
              11,
            ],
            circleStrokeColor: _isNight ? '#101820' : '#FFFFFF',
            circleStrokeWidth: 1.4,
            circleStrokeOpacity: 0.95,
            circleSortKey: 1,
          ),
        ),
      );
    }

    if (!couchesExistantes.contains(_terminusLayerId)) {
      await _ajouterCouche(
        _terminusLayerId,
        () => controller.addCircleLayer(
          sourceId,
          _terminusLayerId,
          const CircleLayerProperties(
            circleColor: 'rgba(0,0,0,0)',
            circleRadius: [
              'interpolate',
              ['linear'],
              ['zoom'],
              10,
              6,
              14,
              10,
              18,
              16,
            ],
            circleStrokeColor: _couleurParType,
            circleStrokeWidth: 2,
            circleStrokeOpacity: 0.85,
          ),
          filter: const [
            '==',
            ['get', 'terminus'],
            1,
          ],
        ),
      );
    }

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
              12.5,
              10,
              15,
              12,
              18,
              14,
            ],
            textColor: _isNight ? '#F4F7FA' : '#0B1016',
            textHaloColor: _isNight ? '#0B1016' : '#FFFFFF',
            textHaloWidth: 1.8,
            textAnchor: 'top',
            textOffset: const [0, 0.75],
            textMaxWidth: 8,
            textLineHeight: 1.1,
            textPadding: 2,
            textOptional: true,
            textAllowOverlap: false,
            textIgnorePlacement: false,
          ),
          minzoom: _zoomLibelles,
        ),
      );
    }

    _installed = true;

    if (_derniereListe.isNotEmpty) {
      await _appliquer(_derniereListe);
    }
  }

  Future<void> _ajouterCouche(String id, Future<void> Function() ajout) async {
    try {
      await ajout();
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer: couche $id non créée ($e)');
    }
  }

  /// Remplace le contenu de la source par [items] (une seule opération native).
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
    await _appliquer(items);
  }

  Future<void> _appliquer(List<ArretClusterItem> items) async {
    _updating = true;
    try {
      var courant = items;
      while (true) {
        _sale = false;
        // Inutile de renvoyer la même sélection : un simple déplacement de
        // caméra dans la même zone ne doit pas coûter un transfert natif.
        final signature = _signature(courant);
        if (signature != _signatureEnvoyee) {
          await controller.setGeoJsonSource(
            sourceId,
            construireGeoJson(courant),
          );
          _signatureEnvoyee = signature;
        }
        if (!_sale || identical(courant, _derniereListe)) break;
        courant = _derniereListe;
      }
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer.update erreur: $e');
    } finally {
      _updating = false;
    }
  }

  static String _signature(List<ArretClusterItem> items) => items
      .map(
        (e) =>
            '${e.id}\u0001${e.nom}\u0001${e.type.name}\u0001'
            '${e.prix}\u0001${e.ligneNom}\u0001${e.estTerminus ? 1 : 0}',
      )
      .join('\u0002');

  /// Retrouve la gare la plus proche du point touché, pour ouvrir sa fiche.
  Future<ArretClusterItem?> hitTest(math.Point<double> point) async {
    if (!_installed) return null;

    List features = const [];
    try {
      // Une zone de 22 px rend les pastilles faciles à toucher.
      final rect = Rect.fromCircle(
        center: Offset(point.x, point.y),
        radius: 22,
      );
      features = await controller.queryRenderedFeaturesInRect(
        rect,
        _hitLayerIds,
        null,
      );
    } catch (e) {
      debugPrint('⚠️ GaresMapLayer.hitTest rect: $e');
      try {
        features = await controller.queryRenderedFeatures(
          point,
          _hitLayerIds,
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
    return ArretClusterItem(
      position: LatLng(lat, lon),
      nom: properties['nom']?.toString() ?? 'Gare',
      type: type,
      ligneNom: properties['ligne']?.toString() ?? '',
      prix: (properties['prix'] as num?)?.toInt() ?? 0,
      estTerminus: terminus == 1 || terminus == true || terminus == '1',
    );
  }

  static Map<String, dynamic> _collectionVide() => <String, dynamic>{
    'type': 'FeatureCollection',
    'features': const <Map<String, dynamic>>[],
  };

  /// Convertit les gares en `FeatureCollection` GeoJSON.
  ///
  /// Fonction pure (testable) : un point par gare, les propriétés portent le
  /// nom, le type, les lignes desservies, le tarif et le statut de terminus.
  static Map<String, dynamic> construireGeoJson(List<ArretClusterItem> items) {
    final features = <Map<String, dynamic>>[];
    for (final item in items) {
      features.add(<String, dynamic>{
        'type': 'Feature',
        'id': item.id,
        'properties': <String, dynamic>{
          'nom': item.nom,
          'type': item.type.name,
          'ligne': item.ligneNom,
          'prix': item.prix,
          'terminus': item.estTerminus ? 1 : 0,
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
    return <String, dynamic>{'type': 'FeatureCollection', 'features': features};
  }
}
