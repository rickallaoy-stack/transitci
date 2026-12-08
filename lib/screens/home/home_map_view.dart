import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

class HomeMapView extends StatelessWidget {
  const HomeMapView({
    super.key,
    required this.initialCameraPosition,
    required this.onMapCreated,
    required this.onCameraMove,
    required this.onCameraIdle,
    required this.onStyleLoaded,
    required this.styleString,
    this.onMapClick,
    this.onMapLongClick,
  });

  final CameraPosition initialCameraPosition;
  final String styleString;
  final ValueChanged<MapLibreMapController> onMapCreated;
  final ValueChanged<CameraPosition> onCameraMove;
  final VoidCallback onCameraIdle;
  final VoidCallback onStyleLoaded;
  final OnMapClickCallback? onMapClick;
  final OnMapLongClickCallback? onMapLongClick;

  @override
  Widget build(BuildContext context) {
    return MapLibreMap(
      key: const ValueKey('home_maplibre_map'),
      initialCameraPosition: initialCameraPosition,
      styleString: styleString,
      onMapCreated: onMapCreated,
      onStyleLoadedCallback: onStyleLoaded,
      onCameraMove: onCameraMove,
      onCameraIdle: onCameraIdle,
      onMapClick: onMapClick,
      onMapLongClick: onMapLongClick,
      // Le point de position est dessiné par l'app (symbole dédié) : activer
      // celui de MapLibre ajoutait un second point et un bouton « localisation »
      // inutile sur la carte.
      myLocationEnabled: false,
      compassEnabled: false,
      logoEnabled: false,
      scaleControlEnabled: false,
      // L'attribution reste obligatoire, mais remonte au-dessus de la barre de
      // navigation pour ne plus la chevaucher.
      attributionButtonMargins: const math.Point(10, 96),
    );
  }
}
