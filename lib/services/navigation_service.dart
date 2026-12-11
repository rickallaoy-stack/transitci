import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/trajet.dart';
import 'location_service.dart';

class NavigationSnapshot {
  final LatLng position;
  final LatLng? snappedPosition;
  final String nextInstruction;
  final int remainingMinutes;
  final double remainingMeters;
  final bool hasArrived;
  final double? bearing;
  final int activeSegmentIndex;
  final int routePointIndex;

  const NavigationSnapshot({
    required this.position,
    this.snappedPosition,
    required this.nextInstruction,
    required this.remainingMinutes,
    required this.remainingMeters,
    required this.hasArrived,
    this.bearing,
    this.activeSegmentIndex = 0,
    this.routePointIndex = 0,
  });

  bool get isOnRoute => snappedPosition != null;
}

class NavigationService {
  static final NavigationService _instance = NavigationService._();
  factory NavigationService() => _instance;
  NavigationService._();

  /// Vitesse moyenne de marche (m/min) : ~4,5 km/h.
  static const double _walkingMetersPerMinute = 75.0;

  /// Vitesse moyenne transport urbain Abidjan (m/min) : ~20 km/h.
  static const double _transportMetersPerMinute = 333.0;

  StreamSubscription<NavigationSnapshot>? _subscription;
  Timer? _simulationTimer;
  StreamController<NavigationSnapshot>? _simulationController;
  NavigationSnapshot? _lastSnapshot;

  LatLng? _destination;
  List<LatLng> _routePoints = const [];
  List<Segment> _segments = const [];
  Segment? _activeSegment;
  int _activeSegmentIndex = 0;
  int _currentRouteIndex = 0;
  bool _isNavigating = false;
  bool _isSimulating = false;
  bool _autoRecenter = true;

  NavigationSnapshot? get lastSnapshot => _lastSnapshot;
  bool get isNavigating => _isNavigating;
  bool get isSimulating => _isSimulating;
  bool get autoRecenter => _autoRecenter;
  int get activeSegmentIndex => _activeSegmentIndex;

  void configure({
    required LatLng destination,
    required List<LatLng> routePoints,
    Segment? activeSegment,
    List<Segment> segments = const [],
    int initialSegmentIndex = 0,
  }) {
    _destination = destination;
    _routePoints = routePoints;
    _segments = segments;
    if (segments.isNotEmpty) {
      _activeSegmentIndex = initialSegmentIndex.clamp(0, segments.length - 1);
      _activeSegment = segments[_activeSegmentIndex];
    } else {
      _activeSegmentIndex = 0;
      _activeSegment = activeSegment;
    }
    _currentRouteIndex = 0;
  }

  /// Met à jour manuellement l'étape active (ex. clic sur « Étape suivante »).
  void setActiveSegmentIndex(int index) {
    if (_segments.isEmpty) return;
    _activeSegmentIndex = index.clamp(0, _segments.length - 1);
    _activeSegment = _segments[_activeSegmentIndex];
  }

  Stream<NavigationSnapshot> startNavigation() {
    _stopSimulationInternal();
    _isNavigating = true;
    _isSimulating = false;
    _currentRouteIndex = 0;

    // `getPositionStream` ne peut être écouté qu'une fois : on diffuse le flux
    // pour que le service ET l'écran de navigation puissent s'y abonner.
    final stream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 3,
      ),
    ).asyncMap(_toSnapshot).asBroadcastStream();

    _subscription = stream.listen(
      _onPosition,
      onError: (_) {},
      cancelOnError: false,
    );

    return stream;
  }

  /// Simule un déplacement fluide le long du tracé OSRM configuré.
  /// Idéal pour tester ou démontrer le suivi 3D, le cap boussole, l'avancement
  /// automatique des étapes et l'arrivée sur Web / bureau.
  Stream<NavigationSnapshot> startSimulation({
    Duration tick = const Duration(milliseconds: 450),
    int targetSteps = 45,
  }) {
    _stopSimulationInternal();
    _subscription?.cancel();
    _subscription = null;

    _isNavigating = true;
    _isSimulating = true;
    _currentRouteIndex = 0;
    if (_segments.isNotEmpty) {
      _activeSegmentIndex = 0;
      _activeSegment = _segments.first;
    }

    final controller = StreamController<NavigationSnapshot>.broadcast();
    _simulationController = controller;

    final path = _sampleSimulationPath(targetSteps);
    if (path.isEmpty) {
      Future.microtask(() {
        if (!controller.isClosed) controller.close();
      });
      return controller.stream;
    }

    var cursor = 0;

    void emitStep() {
      if (!_isSimulating || controller.isClosed) {
        _stopSimulationInternal();
        return;
      }
      final current = path[cursor];
      final next = cursor + 1 < path.length ? path[cursor + 1] : null;
      final heading = next != null ? computeBearing(current, next) : null;
      final snapshot = processPoint(current, heading: heading);
      controller.add(snapshot);

      cursor++;
      if (cursor >= path.length || snapshot.hasArrived) {
        _stopSimulationInternal();
        if (!controller.isClosed) {
          controller.close();
        }
      }
    }

    // Premier point immédiat pour démarrer l'animation sans délai mort.
    Future.microtask(emitStep);
    _simulationTimer = Timer.periodic(tick, (_) => emitStep());

    return controller.stream;
  }

  List<LatLng> _sampleSimulationPath(int targetSteps) {
    if (_routePoints.isEmpty) {
      return _destination == null ? const [] : [_destination!];
    }
    if (_routePoints.length <= targetSteps || targetSteps <= 2) {
      return List<LatLng>.of(_routePoints);
    }
    final sampled = <LatLng>[];
    final maxIdx = _routePoints.length - 1;
    for (var i = 0; i < targetSteps; i++) {
      final idx = ((i * maxIdx) / (targetSteps - 1)).round().clamp(0, maxIdx);
      final point = _routePoints[idx];
      if (sampled.isEmpty || sampled.last != point) {
        sampled.add(point);
      }
    }
    if (sampled.last != _routePoints.last) {
      sampled.add(_routePoints.last);
    }
    return sampled;
  }

  Future<void> stopNavigation() async {
    await _subscription?.cancel();
    _subscription = null;
    _stopSimulationInternal();
    _isNavigating = false;
    _lastSnapshot = null;
  }

  void _stopSimulationInternal() {
    _simulationTimer?.cancel();
    _simulationTimer = null;
    _isSimulating = false;
    final ctrl = _simulationController;
    _simulationController = null;
    if (ctrl != null && !ctrl.isClosed) {
      unawaited(ctrl.close());
    }
  }

  void toggleRecenter() {
    _autoRecenter = !_autoRecenter;
  }

  void setAutoRecenter(bool value) {
    _autoRecenter = value;
  }

  Future<NavigationSnapshot> _toSnapshot(Position position) async {
    final current = LatLng(position.latitude, position.longitude);
    final gpsHeading = position.heading >= 0 ? position.heading : null;
    return processPoint(current, heading: gpsHeading);
  }

  /// Traite une position géographique et calcule projection, cap, étape active,
  /// distance et temps restants. Exposé pour les tests unitaires et la simulation.
  NavigationSnapshot processPoint(LatLng current, {double? heading}) {
    final snapped = _snapToRoute(current);
    final routeIndex = snapped == null
        ? _currentRouteIndex
        : _advanceRouteIndex(snapped).routeIndex;

    _advanceSegmentIfNeeded(snapped ?? current);

    final remainingMeters = _remainingFrom(routeIndex);
    final arrived = _hasArrived(current);
    final remainingMinutes = arrived
        ? 0
        : _estimateRemainingMinutes(
            position: snapped ?? current,
            remainingMeters: remainingMeters,
          );
    final resolvedBearing =
        (heading != null && heading >= 0) ? heading : _routeBearingAt(routeIndex);

    final next = arrived
        ? 'Tu es arrivé à destination !'
        : snapped == null
            ? 'Tu es hors itinéraire. Rejoins le tracé.'
            : _nextInstruction(routeIndex);

    final snapshot = NavigationSnapshot(
      position: current,
      snappedPosition: snapped,
      nextInstruction: next,
      remainingMinutes: remainingMinutes,
      remainingMeters: arrived ? 0 : remainingMeters,
      hasArrived: arrived,
      bearing: resolvedBearing,
      activeSegmentIndex: _activeSegmentIndex,
      routePointIndex: routeIndex,
    );

    _lastSnapshot = snapshot;
    return snapshot;
  }

  void _onPosition(NavigationSnapshot snapshot) {
    _lastSnapshot = snapshot;
  }

  void _advanceSegmentIfNeeded(LatLng current) {
    if (_segments.isEmpty) return;

    while (_activeSegmentIndex < _segments.length - 1) {
      final seg = _segments[_activeSegmentIndex];
      final distToEnd = LocationService.distanceEnMetres(
        lat1: current.latitude,
        lon1: current.longitude,
        lat2: seg.versLatitude,
        lon2: seg.versLongitude,
      );
      if (distToEnd <= 55) {
        _activeSegmentIndex++;
        _activeSegment = _segments[_activeSegmentIndex];
      } else {
        break;
      }
    }
  }

  int _estimateRemainingMinutes({
    required LatLng position,
    required double remainingMeters,
  }) {
    if (_segments.isNotEmpty) {
      final currentSeg = _segments[_activeSegmentIndex];
      final distCurrentEnd = LocationService.distanceEnMetres(
        lat1: position.latitude,
        lon1: position.longitude,
        lat2: currentSeg.versLatitude,
        lon2: currentSeg.versLongitude,
      );
      final speed = currentSeg.type == TypeSegment.transport
          ? _transportMetersPerMinute
          : _walkingMetersPerMinute;
      var totalMinutes = distCurrentEnd / speed;
      for (var i = _activeSegmentIndex + 1; i < _segments.length; i++) {
        totalMinutes += _segments[i].dureeMinutes;
      }
      return totalMinutes.round().clamp(1, 240);
    }

    if (remainingMeters <= 0) return 0;
    final speed = _activeSegment?.type == TypeSegment.transport
        ? _transportMetersPerMinute
        : _walkingMetersPerMinute;
    return (remainingMeters / speed).round().clamp(1, 240);
  }

  double? _routeBearingAt(int routeIndex) {
    if (_routePoints.length < 2) return null;
    final startIdx = routeIndex.clamp(0, _routePoints.length - 2);
    final origin = _routePoints[startIdx];
    for (var i = startIdx + 1; i < _routePoints.length; i++) {
      final candidate = _routePoints[i];
      final dist = LocationService.distanceEnMetres(
        lat1: origin.latitude,
        lon1: origin.longitude,
        lat2: candidate.latitude,
        lon2: candidate.longitude,
      );
      if (dist >= 5) {
        return computeBearing(origin, candidate);
      }
    }
    return computeBearing(origin, _routePoints.last);
  }

  /// Calcule le cap (azimut) en degrés `[0, 360)` de [from] vers [to].
  static double computeBearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dLon = (to.longitude - from.longitude) * math.pi / 180;

    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final rad = math.atan2(y, x);
    return (rad * 180 / math.pi + 360) % 360;
  }

  LatLng? _snapToRoute(LatLng current) {
    if (_routePoints.isEmpty) return null;
    if (_routePoints.length == 1) {
      final onlyPoint = _routePoints.first;
      final distance = LocationService.distanceEnMetres(
        lat1: current.latitude,
        lon1: current.longitude,
        lat2: onlyPoint.latitude,
        lon2: onlyPoint.longitude,
      );
      return distance <= 80 ? onlyPoint : null;
    }

    double minDist = double.infinity;
    LatLng? closest;
    int closestIndex = _currentRouteIndex;
    final firstIndex =
        (_currentRouteIndex - 2).clamp(0, _routePoints.length - 2).toInt();
    final lastIndex = (_currentRouteIndex + 60)
        .clamp(firstIndex, _routePoints.length - 2)
        .toInt();

    // Projette le GPS sur les segments proches du dernier point suivi. Cela
    // évite les sauts vers un autre tronçon proche ou vers une portion déjà passée.
    for (int i = firstIndex; i <= lastIndex; i++) {
      final a = _routePoints[i];
      final b = _routePoints[i + 1];
      final meanLat = (a.latitude + b.latitude + current.latitude) / 3;
      final cosLat = math.cos(meanLat * math.pi / 180);
      final ax = a.longitude * cosLat;
      final ay = a.latitude;
      final bx = b.longitude * cosLat;
      final by = b.latitude;
      final px = current.longitude * cosLat;
      final py = current.latitude;
      final dx = bx - ax;
      final dy = by - ay;
      final lengthSquared = dx * dx + dy * dy;
      final t = lengthSquared == 0
          ? 0.0
          : (((px - ax) * dx + (py - ay) * dy) / lengthSquared)
              .clamp(0.0, 1.0)
              .toDouble();
      final projected = LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
      final d = LocationService.distanceEnMetres(
        lat1: current.latitude,
        lon1: current.longitude,
        lat2: projected.latitude,
        lon2: projected.longitude,
      );
      if (d < minDist) {
        minDist = d;
        closest = projected;
        closestIndex = i;
      }
    }

    if (minDist > 80) return null;
    _currentRouteIndex = closestIndex;
    return closest;
  }

  ({int routeIndex, LatLng point}) _advanceRouteIndex(LatLng snapped) {
    if (_routePoints.isEmpty) return (routeIndex: 0, point: snapped);

    for (int i = _currentRouteIndex; i < _routePoints.length - 1; i++) {
      final p = _routePoints[i + 1];
      final d = LocationService.distanceEnMetres(
        lat1: snapped.latitude,
        lon1: snapped.longitude,
        lat2: p.latitude,
        lon2: p.longitude,
      );
      if (d <= 12) {
        _currentRouteIndex = i + 1;
      }
    }

    _currentRouteIndex = _currentRouteIndex.clamp(0, _routePoints.length - 1);
    return (routeIndex: _currentRouteIndex, point: _routePoints[_currentRouteIndex]);
  }

  String _nextInstruction(int routeIndex) {
    if (_routePoints.isEmpty) return 'Suis la route';
    if (routeIndex >= _routePoints.length - 1) {
      return _activeSegment?.description ?? 'Tu es arrivé';
    }

    if (_activeSegment != null) {
      if (_activeSegment!.type == TypeSegment.piedVersGare) {
        return 'Dirige-toi vers ${_activeSegment!.description.replaceFirst('Marche vers ', '')}';
      }
      if (_activeSegment!.type == TypeSegment.transport) {
        return _activeSegment!.description;
      }
      if (_activeSegment!.type == TypeSegment.piedVersDest) {
        return 'Marche vers ta destination';
      }
    }

    return 'Continue tout droit';
  }

  double _remainingFrom(int routeIndex) {
    if (_routePoints.isEmpty) return 0;
    double total = 0;
    for (int i = routeIndex; i < _routePoints.length - 1; i++) {
      total += LocationService.distanceEnMetres(
        lat1: _routePoints[i].latitude,
        lon1: _routePoints[i].longitude,
        lat2: _routePoints[i + 1].latitude,
        lon2: _routePoints[i + 1].longitude,
      );
    }
    return total;
  }

  bool _hasArrived(LatLng current) {
    if (_destination == null) return false;
    final d = LocationService.distanceEnMetres(
      lat1: current.latitude,
      lon1: current.longitude,
      lat2: _destination!.latitude,
      lon2: _destination!.longitude,
    );
    return d <= 40;
  }

  @visibleForTesting
  void resetForTest() {
    _stopSimulationInternal();
    _subscription?.cancel();
    _subscription = null;
    _destination = null;
    _routePoints = const [];
    _segments = const [];
    _activeSegment = null;
    _activeSegmentIndex = 0;
    _currentRouteIndex = 0;
    _isNavigating = false;
    _autoRecenter = true;
    _lastSnapshot = null;
  }
}
