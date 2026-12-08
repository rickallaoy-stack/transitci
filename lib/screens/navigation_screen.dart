import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:http/http.dart' as http;
import '../core/map_annotation_manager.dart';
import '../core/map_config.dart';
import '../core/theme/explorer_theme.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import '../services/guide_service.dart';
import '../models/trajet.dart';
import '../models/gare.dart';
import '../services/settings_service.dart';
import '../services/weather_service.dart';
import '../models/weather_snapshot.dart';
import '../app_theme.dart';
import '../widgets/ai_guide_overlay.dart';

class NavigationScreen extends StatefulWidget {
  final Trajet trajet;
  final double destLat;
  final double destLon;
  final double? userLat;
  final double? userLon;

  const NavigationScreen({
    super.key,
    required this.trajet,
    required this.destLat,
    required this.destLon,
    this.userLat,
    this.userLon,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  MapLibreMapController? _mapController;
  MapAnnotationManager? _annotationManager;
  bool _styleLoaded = false;
  final Map<String, Symbol> _symbols = {};
  List<LatLng> _routePoints = [];
  bool _isLoading = true;
  String? _erreur;
  double? _userLat;
  double? _userLon;
  bool _settingsLoaded = false;
  bool _isNight = false;
  bool _panelExpanded = false;
  bool _isDisposed = false;
  String? _mapStyleString;
  ExplorerGraphicsQuality _graphicsQuality = ExplorerGraphicsQuality.auto;
  Timer? _avatarTimer;
  Timer? _stationPulseTimer;
  LatLng? _avatarFrom;
  LatLng? _avatarTarget;
  DateTime? _avatarMoveStarted;
  double _avatarBearing = 0;
  double _avatarFromBearing = 0;
  double _avatarTargetBearing = 0;
  bool _avatarUpdatePending = false;
  bool? _stationLabelsVisible;
  WeatherSnapshot? _weatherHud;
  DateTime _hudNow = DateTime.now();
  double? _currentHeading;
  Timer? _clockTimer;
  final ValueNotifier<DateTime> _hudClock = ValueNotifier(DateTime.now());
  final ValueNotifier<double?> _headingNotifier = ValueNotifier(null);
  final ValueNotifier<bool> _isBackgrounded = ValueNotifier(false);

  int _segmentActif = 0;

  late AnimationController _panelController;
  late AnimationController _pulseController;
  late Animation<double> _panelAnimation;
  late Animation<double> _pulseAnimation;

  final NavigationService _navService = NavigationService();
  StreamSubscription<NavigationSnapshot>? _navSubscription;
  bool _isNavigating = false;
  bool _autoRecenter = true;
  String _nextInstruction = 'Tape sur play pour démarrer le guidage';
  int _remainingMinutes = 0;
  double _remainingMeters = 0;
  bool _hasArrived = false;
  DateTime? _lastWalkingRoutingRequest;


  Color get _bgColor => _isNight ? AppTheme.darkBg : Colors.white;
  Color get _textColor => _isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);
  Color get _subTextColor => _isNight ? AppTheme.darkTextSecondary : Colors.grey.shade600;
  Color get _surfaceColor =>
      _isNight ? AppTheme.darkSurfaceBright : const Color(0xFFF5F5F5);

  Color get _couleurPrincipale {
    final resume = widget.trajet.resume;
    if (resume.contains('Woro')) return const Color(0xFFFF6B2B);
    if (resume.contains('Gbaka')) return const Color(0xFF00C896);
    if (resume.contains('SOTRA')) return const Color(0xFF2196F3);
    return const Color(0xFFFF6B2B);
  }

  List<Segment> get _segmentsTransport => widget.trajet.segments
      .where((s) => s.type == TypeSegment.transport)
      .toList();

  Segment get _segmentCourant => widget.trajet.segments[
      _segmentActif.clamp(0, widget.trajet.segments.length - 1)];

  int get _activeStationMarkerIndex {
    final currentIndex = widget.trajet.segments.indexOf(_segmentCourant);
    var transportIndex = 0;
    for (var i = 0; i < widget.trajet.segments.length; i++) {
      if (widget.trajet.segments[i].type != TypeSegment.transport) continue;
      if (i >= currentIndex) return transportIndex;
      transportIndex++;
    }
    return _segmentsTransport.isEmpty ? -1 : _segmentsTransport.length - 1;
  }

  Segment? _findActiveSegment() {
    if (_routePoints.isEmpty || widget.trajet.segments.isEmpty) return null;

    var best = widget.trajet.segments.first;
    var bestDist = double.infinity;
    for (final s in widget.trajet.segments) {
      final midLat = (s.deLatitude + s.versLatitude) / 2;
      final midLon = (s.deLongitude + s.versLongitude) / 2;
      final d = LocationService.distanceEnMetres(
        lat1: _userLat ?? widget.destLat,
        lon1: _userLon ?? widget.destLon,
        lat2: midLat,
        lon2: midLon,
      );
      if (d < bestDist) {
        bestDist = d;
        best = s;
      }
    }
    return best;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _panelController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _panelAnimation = CurvedAnimation(
      parent: _panelController,
      curve: Curves.easeOutCubic,
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadSettings();
    _initialiserNavigation();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && !_isBackgrounded.value) {
        _hudNow = DateTime.now();
        _hudClock.value = _hudNow;
      }
    });
    GuideService().start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      GuideService().triggerStep(GuideStep.navigating);
    });
  }

  Future<void> _loadSettings() async {
    var nightMode = false;
    var quality = ExplorerGraphicsQuality.auto;
    try {
      nightMode = await SettingsService.getNightMode();
      quality = await SettingsService.getExplorerGraphicsQuality();
    } catch (_) {
      // réglage illisible : thème jour par défaut
    }
    final ambience = nightMode ? ExplorerAmbience.night : ExplorerAmbience.day;
    String mapStyle;
    try {
      mapStyle = await MapConfig.loadExplorerStyle(ambience);
    } catch (_) {
      mapStyle = nightMode ? MapConfig.styleUrlDark : MapConfig.styleUrlHybrid;
    }
    if (!mounted) return;
    setState(() {
      _isNight = nightMode;
      _graphicsQuality = quality;
      _mapStyleString = mapStyle;
      _settingsLoaded = true;
    });
    if (_animationsAllowed) {
      _pulseController.repeat(reverse: true);
    } else {
      _pulseController.stop();
    }
  }

  bool get _animationsAllowed {
    if (_graphicsQuality == ExplorerGraphicsQuality.economical) return false;
    if (_graphicsQuality == ExplorerGraphicsQuality.high) return true;
    final reduceMotion = WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    return !reduceMotion;
  }

  Future<void> _initialiserNavigation() async {
    try {
      double? positionLat = widget.userLat;
      double? positionLon = widget.userLon;

      if (positionLat == null || positionLon == null) {
        final position = await LocationService.getCurrentPosition();
        positionLat = position.latitude;
        positionLon = position.longitude;
      }

      _userLat = positionLat;
      _userLon = positionLon;
      unawaited(_loadWeatherHud(positionLat, positionLon));

      // Attendre que le style soit chargé (20 s maximum)
      var tentatives = 0;
      while (!_styleLoaded && mounted && !_isDisposed && tentatives < 200) {
        await Future.delayed(const Duration(milliseconds: 100));
        tentatives++;
      }
      if (!mounted || _isDisposed) return;
      if (!_styleLoaded) {
        setState(() => _erreur =
            'Impossible de charger la carte. Vérifie ta connexion et réessaie.');
        return;
      }
      await _tracerTousLesSegments();
      await _placerMarqueurs();
      await _adaptStationLabelsToZoom();

      await Future.delayed(const Duration(milliseconds: 300));
      if (mounted) _panelController.forward();
    } catch (e) {
      if (mounted) setState(() => _erreur = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadWeatherHud(double? lat, double? lon) async {
    try {
      final snapshot = await WeatherService.instance.fetchCurrent(
        lat: lat,
        lon: lon,
      );
      if (mounted && snapshot != null) {
        setState(() => _weatherHud = snapshot);
      }
    } catch (_) {
      // Weather is supplementary; navigation remains usable without it.
    }
  }

Future<void> _tracerTousLesSegments() async {
  if (!_styleLoaded || _annotationManager == null || _isDisposed || !mounted) return;
  final allPoints = <LatLng>[];
  final segments = widget.trajet.segments;

  for (int i = 0; i < segments.length; i++) {
    final s = segments[i];

    final deLat = i == 0 ? (_userLat ?? s.deLatitude) : s.deLatitude;
    final deLon = i == 0 ? (_userLon ?? s.deLongitude) : s.deLongitude;
    final versLat = s.type == TypeSegment.piedVersDest
        ? widget.destLat
        : s.versLatitude;
    final versLon = s.type == TypeSegment.piedVersDest
        ? widget.destLon
        : s.versLongitude;

    final isWalking = s.type != TypeSegment.transport;
    final points = await _getRoutePoints(
      deLat, deLon, versLat, versLon,
      walking: isWalking,
    );

    if (points.isNotEmpty) {
      allPoints.addAll(points);

      // Couleur selon le type de transport
      final Color segColor;
      if (isWalking) {
        segColor = const Color(0xFF00C896); // vert marche
      } else {
        switch (s.gare?.type) {
          case TransportType.woroWoro:
            segColor = const Color(0xFFFF6B2B);
          case TransportType.gbaka:
            segColor = const Color(0xFF4CAF50);
          case TransportType.sotra:
            segColor = const Color(0xFF2196F3);
          case TransportType.yango:
            segColor = const Color(0xFFFFEB3B);
          default:
            segColor = _couleurPrincipale;
        }
      }

      final colorHex =
          '#${segColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

      if (isWalking) {
        // Marche : ligne fine en tirets simulés (opacity réduite + tirets)
        await _annotationManager?.addLine(
          id: 'segment_$i',
          points: points,
          color: colorHex,
          width: 3.0,
          opacity: 0.85,
          join: 'round',
        );
      } else {
        // Transport : contour sombre pour lisibilité sur fond clair
        final shadowHex = _isNight ? '#000000' : '#33333366';
        await _annotationManager?.addLine(
          id: 'shadow_$i',
          points: points,
          color: shadowHex,
          width: 7.0,
          opacity: _isNight ? 0.4 : 0.15,
          join: 'round',
        );
        // Ligne principale colorée
        await _annotationManager?.addLine(
          id: 'segment_$i',
          points: points,
          color: colorHex,
          width: 5.0,
          opacity: 1.0,
          join: 'round',
        );
      }
    }
  }

  if (mounted) setState(() => _routePoints = allPoints);

  final activeSegment = _findActiveSegment();
  _navService.configure(
    destination: LatLng(widget.destLat, widget.destLon),
    routePoints: allPoints,
    activeSegment: activeSegment,
  );

  await Future.delayed(const Duration(milliseconds: 300));
  _ajusterCamera();
}

  Future<List<LatLng>> _getRoutePoints(
      double fromLat, double fromLon, double toLat, double toLon,
      {bool walking = true}) async {
    try {
      if (walking && _lastWalkingRoutingRequest != null) {
        final elapsed = DateTime.now().difference(_lastWalkingRoutingRequest!);
        if (elapsed < const Duration(seconds: 1)) {
          await Future.delayed(const Duration(seconds: 1) - elapsed);
        }
      }
      // Le serveur OSRM public standard ne propose que le profil voiture :
      // /route/v1/foot y est malgré tout traité comme une route automobile.
      // FOSSGIS expose un serveur dédié au profil piéton.
      final baseUrl = walking
          ? 'https://routing.openstreetmap.de/routed-foot/route/v1/driving'
          : 'https://router.project-osrm.org/route/v1/driving';
      final url = Uri.parse(
        '$baseUrl/'
        '$fromLon,$fromLat;$toLon,$toLat'
        '?overview=full&geometries=geojson',
      );

      if (walking) _lastWalkingRoutingRequest = DateTime.now();
      final response = await http.get(url, headers: const {
        'User-Agent': 'TransitCI/0.1.0',
      }).timeout(
        const Duration(seconds: 6),
        onTimeout: () => http.Response('', 408),
      );
      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List;
      if (routes.isEmpty) return [];

      final coords = routes[0]['geometry']['coordinates'] as List;
      return coords
          .map((c) => LatLng(c[1].toDouble(), c[0].toDouble()))
          .toList();
    } catch (e) {
      return [];
    }
  }

Future<void> _placerMarqueurs() async {
  if (!_styleLoaded || _annotationManager == null || _isDisposed || !mounted) return;
  // Marqueur du joueur : sa position brute reste indépendante du tracé.
  if (_userLat != null && _userLon != null) {
    final s = await _annotationManager!.addMarker(
      id: 'player',
      position: LatLng(_userLat!, _userLon!),
      imageName: 'explorer_avatar',
      size: 0.72,
      anchor: 'center',
    );
    _symbols['player'] = s;
  }

  // Marqueurs GARES de correspondance
  final segmentsTransport = _segmentsTransport;
  final activeStationIndex = _activeStationMarkerIndex;
  for (int i = 0; i < segmentsTransport.length; i++) {
    final s = segmentsTransport[i];
    if (s.gare == null) continue;

    final imageName = switch (s.gare!.type) {
      TransportType.woroWoro => 'arena_orange',
      TransportType.gbaka    => 'arena_green',
      TransportType.sotra    => 'arena_blue',
      TransportType.yango    => 'arena_yellow',
    };

    final isVisited = i < activeStationIndex;
    final isActive = i == activeStationIndex;
    final baseSize = isVisited ? 0.7 : (isActive ? 1.0 : 0.82);
    final symbol = await _annotationManager!.addMarker(
      id: 'gare_$i',
      position: LatLng(s.deLatitude, s.deLongitude),
      imageName: isVisited ? 'arena_visited' : imageName,
      size: baseSize,
    );
    _symbols['gare_$i'] = symbol;

    final label = await _annotationManager!.addTextMarker(
      id: 'gare_label_$i',
      position: LatLng(s.deLatitude, s.deLongitude),
      text: '${s.gare!.nom}\n${isActive ? 'RELAIS ACTIF' : (isVisited ? 'RELAIS VISITÉ' : 'RELAIS')}',
      size: isActive ? 12.0 : 10.5,
      color: _isNight ? '#FFFFFF' : '#17212B',
      anchor: 'top',
    );
    _symbols['gare_label_$i'] = label;
  }
  _startStationPulse();

  // Marqueur DESTINATION
  final dest = await _annotationManager!.addMarker(
    id: 'destination',
    position: LatLng(widget.destLat, widget.destLon),
    imageName: 'pin_destination',
    size: 1.0,
    anchor: 'bottom',
  );
  _symbols['destination'] = dest;
}

  Future<void> _ajusterCamera() async {
    if (_routePoints.isEmpty || _mapController == null) return;

    double minLat = _routePoints.first.latitude;
    double maxLat = _routePoints.first.latitude;
    double minLon = _routePoints.first.longitude;
    double maxLon = _routePoints.first.longitude;

    for (final p in _routePoints) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }

    await _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.003, minLon - 0.003),
          northeast: LatLng(maxLat + 0.003, maxLon + 0.003),
        ),
        left: 100, top: 100, right: 100, bottom: 100,
      ),
    );
    final fitted = await _mapController!.queryCameraPosition();
    if (fitted != null && mounted && !_isDisposed) {
      await _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(CameraPosition(
          target: fitted.target,
          zoom: fitted.zoom,
          tilt: 55,
          bearing: -12,
        )),
      );
    }
  }

  void _segmentSuivant() {
    if (_segmentActif < widget.trajet.segments.length - 1) {
      HapticFeedback.mediumImpact();
      setState(() => _segmentActif++);
      _refreshStationStates();
      final s = _segmentCourant;
      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(s.deLatitude, s.deLongitude), 15,
        ),
      );
    }
  }

  void _refreshStationStates() {
    final manager = _annotationManager;
    if (manager == null || !_styleLoaded) return;
    final active = _activeStationMarkerIndex;
    final stations = _segmentsTransport;
    for (var i = 0; i < stations.length; i++) {
      final segment = stations[i];
      if (segment.gare == null) continue;
      final visited = i < active;
      final selected = i == active;
      final image = visited
          ? 'arena_visited'
          : switch (segment.gare!.type) {
              TransportType.woroWoro => 'arena_orange',
              TransportType.gbaka => 'arena_green',
              TransportType.sotra => 'arena_blue',
              TransportType.yango => 'arena_yellow',
            };
      unawaited(manager.updateMarkerAppearance(
        'gare_$i',
        imageName: image,
        size: visited ? 0.7 : (selected ? 1.0 : 0.82),
      ));
      unawaited(manager.updateMarkerAppearance(
        'gare_label_$i',
        text: '${segment.gare!.nom}\n${selected ? 'RELAIS ACTIF' : (visited ? 'RELAIS VISITÉ' : 'RELAIS')}',
        textSize: selected ? 12 : 10.5,
        textColor: _isNight ? '#FFFFFF' : '#173941',
      ));
    }
    _startStationPulse();
  }

  void _startStationPulse() {
    _stationPulseTimer?.cancel();
    if (!_animationsAllowed || _activeStationMarkerIndex < 0) return;
    var expanded = false;
    _stationPulseTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      final manager = _annotationManager;
      final active = _activeStationMarkerIndex;
      if (manager == null || !_styleLoaded || active < 0 || _isDisposed) return;
      expanded = !expanded;
      unawaited(manager.updateMarkerAppearance(
        'gare_$active',
        size: expanded ? 1.1 : 0.96,
      ));
    });
  }

  Future<void> _adaptStationLabelsToZoom() async {
    final controller = _mapController;
    final manager = _annotationManager;
    if (controller == null || manager == null || !_styleLoaded) return;
    try {
      final camera = await controller.queryCameraPosition();
      if (camera == null) return;
      final visible = camera.zoom >= 13;
      if (visible == _stationLabelsVisible) return;
      _stationLabelsVisible = visible;
      final stations = _segmentsTransport;
      for (var i = 0; i < stations.length; i++) {
        final station = stations[i];
        if (station.gare == null) continue;
        final active = i == _activeStationMarkerIndex;
        unawaited(manager.updateMarkerAppearance(
          'gare_label_$i',
          textSize: visible ? (active ? 12 : 10.5) : 0,
        ));
      }
    } catch (_) {
      // A camera query may race with a style reload; labels remain as rendered.
    }
  }

  Future<void> _startNavigation() async {
    if (_routePoints.isEmpty) return;
    if (_isNavigating) return;
    await _navSubscription?.cancel();
    _navSubscription = null;
    final active = _findActiveSegment();
    _navService.configure(
      destination: LatLng(widget.destLat, widget.destLon),
      routePoints: _routePoints,
      activeSegment: active,
    );

    setState(() {
      _isNavigating = true;
      _hasArrived = false;
    });

    _navSubscription = _navService.startNavigation().listen(
      _onNavigationSnapshot,
      onError: (e) {
        debugPrint('Navigation error: $e');
      },
    );
  }

  Future<void> _stopNavigation() async {
    await _navSubscription?.cancel();
    _navSubscription = null;
    _navService.stopNavigation();
    setState(() {
      _isNavigating = false;
      _hasArrived = false;
      _nextInstruction = 'Guidage arrêté';
      _remainingMinutes = 0;
      _remainingMeters = 0;
    });
  }

  void _onNavigationSnapshot(NavigationSnapshot snapshot) {
    if (!mounted || _isDisposed) return;
    setState(() {
      _nextInstruction = snapshot.nextInstruction;
      _remainingMinutes = snapshot.remainingMinutes;
      _remainingMeters = snapshot.remainingMeters;
      _hasArrived = snapshot.hasArrived;
    });
    if (snapshot.bearing != null && snapshot.bearing! >= 0) {
      _currentHeading = snapshot.bearing;
      _headingNotifier.value = _currentHeading;
    }

    if (snapshot.hasArrived) {
      _onArrived();
    }

    _animatePlayerAvatar(snapshot.position, snapshot.bearing);

    if (_autoRecenter && _mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: snapshot.snappedPosition ?? snapshot.position,
            zoom: 17.5,
            tilt: 55,
            bearing: snapshot.bearing ?? 0,
          ),
        ),
      );
    }
  }

  void _animatePlayerAvatar(LatLng position, double? bearing) {
    final manager = _annotationManager;
    if (manager == null || !_styleLoaded || _isDisposed) return;

    final currentPosition = _avatarTarget ??
        (_userLat != null && _userLon != null
            ? LatLng(_userLat!, _userLon!)
            : position);
    _avatarFrom = _avatarVisualPosition() ?? currentPosition;
    _avatarTarget = position;
    _avatarMoveStarted = DateTime.now();
    _avatarFromBearing = _avatarBearing;
    _avatarTargetBearing = bearing == null || bearing < 0 ? _avatarBearing : bearing;
    _avatarTimer?.cancel();

    if (!_animationsAllowed) {
      _avatarBearing = _avatarTargetBearing;
      unawaited(manager.updateMarkerPose(
        'player',
        position: position,
        bearing: _avatarBearing,
      ));
      return;
    }

    _avatarTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!mounted || _isDisposed || _avatarUpdatePending) return;
      final from = _avatarFrom;
      final target = _avatarTarget;
      final started = _avatarMoveStarted;
      if (from == null || target == null || started == null) {
        timer.cancel();
        return;
      }

      final elapsed = DateTime.now().difference(started).inMilliseconds;
      final progress = (elapsed / ExplorerTheme.avatarInterpolation.inMilliseconds)
          .clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(progress);
      final nextPosition = LatLng(
        from.latitude + (target.latitude - from.latitude) * eased,
        from.longitude + (target.longitude - from.longitude) * eased,
      );
      final turn = ((_avatarTargetBearing - _avatarFromBearing + 540) % 360) - 180;
      _avatarBearing = (_avatarFromBearing + turn * eased + 360) % 360;
      _avatarUpdatePending = true;
      manager
          .updateMarkerPose(
            'player',
            position: nextPosition,
            bearing: _avatarBearing,
          )
          .whenComplete(() {
            _avatarUpdatePending = false;
          });
      if (progress >= 1) timer.cancel();
    });
  }

  LatLng? _avatarVisualPosition() {
    final from = _avatarFrom;
    final target = _avatarTarget;
    final started = _avatarMoveStarted;
    if (from == null || target == null || started == null) return null;
    final progress = (DateTime.now().difference(started).inMilliseconds /
            ExplorerTheme.avatarInterpolation.inMilliseconds)
        .clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(progress);
    return LatLng(
      from.latitude + (target.latitude - from.latitude) * eased,
      from.longitude + (target.longitude - from.longitude) * eased,
    );
  }

  void _onArrived() {
    _stopNavigation();
    GuideService().triggerStep(GuideStep.arrived);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Color(0xFF00C896), size: 28),
            SizedBox(width: 10),
            Text('Tu es arrivé'),
          ],
        ),
        content: Text(
          'Tu as atteint ${widget.trajet.segments.last.description}.',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _toggleRecenter() {
    setState(() => _autoRecenter = !_autoRecenter);
    _navService.toggleRecenter();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    final backgrounded = state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached;
    _isBackgrounded.value = backgrounded;
    if (backgrounded) {
      _pulseController.stop();
      _stationPulseTimer?.cancel();
      return;
    }
    if (_animationsAllowed) {
      _pulseController.repeat(reverse: true);
      _startStationPulse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          if (_settingsLoaded) MapLibreMap(
            key: const ValueKey('navigation_maplibre_map'),
            initialCameraPosition: CameraPosition(
              target: LatLng(
                _userLat ?? widget.destLat,
                _userLon ?? widget.destLon,
              ),
              zoom: 14,
              tilt: 52,
              bearing: -12,
            ),
            styleString: _mapStyleString ??
                (_isNight ? MapConfig.styleUrlDark : MapConfig.styleUrlHybrid),
            onMapCreated: (controller) {
              _mapController = controller;
              _annotationManager = MapAnnotationManager(controller);
            },
            onStyleLoadedCallback: () async {
              await _annotationManager?.addColoredCircleImage('circle_orange', const Color(0xFFFF6B2B), 36);
              await _annotationManager?.addColoredCircleImage('circle_green',  const Color(0xFF4CAF50), 36);
              await _annotationManager?.addColoredCircleImage('circle_blue',   const Color(0xFF2196F3), 36);
              await _annotationManager?.addColoredCircleImage('circle_red',    const Color(0xFFF44336), 40);
              await _annotationManager?.addColoredCircleImage('circle_white',  const Color(0xFFFFFFFF), 44);
              await _annotationManager?.addColoredCircleImage('circle_depart', const Color(0xFF00C896), 40);
              await _annotationManager?.addColoredCircleImage('circle_transfer_ring', const Color(0xFF222222), 52);
              await _annotationManager?.addStationArenaImage('arena_orange', const Color(0xFFFF6B2B));
              await _annotationManager?.addStationArenaImage('arena_green', const Color(0xFF00C896));
              await _annotationManager?.addStationArenaImage('arena_blue', const Color(0xFF2196F3));
              await _annotationManager?.addStationArenaImage('arena_yellow', const Color(0xFFFFCC00));
              await _annotationManager?.addStationArenaImage(
                'arena_visited',
                ExplorerTheme.leafDeep,
              );

              await _annotationManager?.addPinImage('pin_depart', const Color(0xFF00C896));
              await _annotationManager?.addPinImage('pin_destination', const Color(0xFFFF6B2B));
              await _annotationManager?.addExplorerAvatarImage('explorer_avatar');

              if (mounted && _mapController != null) {
                final pos = await _mapController!.queryCameraPosition();
                if (pos != null) {
                  _mapController!.animateCamera(
                    CameraUpdate.newCameraPosition(
                      CameraPosition(
                        target: pos.target,
                        zoom: pos.zoom,
                        tilt: 52,
                        bearing: -12,
                      ),
                    ),
                  );
                }
              }

              _stationLabelsVisible = null;
              setState(() => _styleLoaded = true);
              if (_routePoints.isNotEmpty && mounted && !_isDisposed) {
                await _tracerTousLesSegments();
                await _placerMarqueurs();
                await _adaptStationLabelsToZoom();
              }
            },
            onCameraMove: (position) {},
            onCameraIdle: _adaptStationLabelsToZoom,
            myLocationEnabled: false,
            compassEnabled: false,
            logoEnabled: false,
            scaleControlEnabled: false,
          ),

          Positioned(
            top: 0, left: 0, right: 0,
            height: 120,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    _isNight
                        ? AppTheme.darkOverlay
                        : const Color(0xCCFFFFFF),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 16, right: 16,
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: ExplorerTheme.hitTarget,
                    height: ExplorerTheme.hitTarget,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _bgColor.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: _isNight
                              ? AppTheme.darkStroke
                              : Colors.black.withValues(alpha: 0.2),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Icon(Icons.arrow_back,
                        color: _textColor, size: 20),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: _bgColor.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: _isNight
                              ? AppTheme.darkStroke
                              : Colors.black.withValues(alpha: 0.15),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Text(
                      widget.trajet.resume,
                      style: TextStyle(
                        color: _couleurPrincipale,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                 const SizedBox(width: 10),
                 GestureDetector(
                   onTap: () {
                     HapticFeedback.lightImpact();
                     _ajusterCamera();
                   },
                   child: Container(
                     width: ExplorerTheme.hitTarget,
                     height: ExplorerTheme.hitTarget,
                     alignment: Alignment.center,
                     padding: const EdgeInsets.all(10),
                     decoration: BoxDecoration(
                       color: _bgColor.withValues(alpha: 0.9),
                       shape: BoxShape.circle,
                       boxShadow: [
                         BoxShadow(
                           color: _isNight
                               ? AppTheme.darkStroke
                               : Colors.black.withValues(alpha: 0.2),
                           blurRadius: 8,
                         ),
                       ],
                     ),
                     child: Icon(Icons.zoom_out_map,
                         color: _couleurPrincipale, size: 20),
                   ),
                 ),
                 if (_mapController != null) ...[
                   const SizedBox(width: 8),
                   GestureDetector(
                     onTap: _isNavigating ? _stopNavigation : _startNavigation,
                     child: Container(
                       width: ExplorerTheme.hitTarget,
                       height: ExplorerTheme.hitTarget,
                       alignment: Alignment.center,
                       padding: const EdgeInsets.all(10),
                       decoration: BoxDecoration(
                         color: _isNavigating
                             ? Colors.red.shade600
                             : AppTheme.primary,
                         shape: BoxShape.circle,
                         boxShadow: [
                           BoxShadow(
                             color: (_isNavigating ? Colors.red : AppTheme.primary)
                                 .withValues(alpha: 0.4),
                             blurRadius: 12,
                             offset: const Offset(0, 3),
                           ),
                         ],
                       ),
                       child: Icon(
                         _isNavigating ? Icons.stop_rounded : Icons.navigation_rounded,
                         color: Colors.white,
                         size: 20,
                       ),
                     ),
                   ),
                   if (_isNavigating)
                     GestureDetector(
                       onTap: _toggleRecenter,
                       child: Container(
                         width: ExplorerTheme.hitTarget,
                         height: ExplorerTheme.hitTarget,
                         alignment: Alignment.center,
                         padding: const EdgeInsets.all(10),
                         decoration: BoxDecoration(
                           color: _bgColor.withValues(alpha: 0.9),
                           shape: BoxShape.circle,
                           border: Border.all(
                             color: _autoRecenter ? AppTheme.primary : Colors.transparent,
                             width: 1.5,
                           ),
                           boxShadow: [
                             BoxShadow(
                               color: _isNight
                                   ? AppTheme.darkStroke
                                   : Colors.black.withValues(alpha: 0.2),
                               blurRadius: 8,
                             ),
                           ],
                         ),
                         child: Icon(
                           _autoRecenter ? Icons.gps_fixed : Icons.gps_off,
                           color: _autoRecenter ? AppTheme.primary : _textColor,
                           size: 20,
                         ),
                       ),
                     ),
                 ],
              ],
            ),
          ),

          Positioned(
            top: MediaQuery.of(context).padding.top + 68,
            left: ExplorerTheme.mapPanelHorizontal,
            right: ExplorerTheme.mapPanelHorizontal,
            child: ValueListenableBuilder<DateTime>(
              valueListenable: _hudClock,
              builder: (context, now, _) {
                return Row(
                  children: [
                    _buildHudChip(
                      icon: Icons.access_time_rounded,
                      label: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildHudChip(
                        icon: Icons.wb_cloudy_rounded,
                        label: _weatherHud == null
                            ? 'Météo ···'
                            : '${_weatherHud!.emoji} ${_weatherHud!.temperatureLabel}',
                        tooltip: _weatherHud?.description ?? 'Météo indisponible',
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<double?>(
                      valueListenable: _headingNotifier,
                      builder: (context, heading, _) {
                        return _buildHudChip(
                          icon: Icons.navigation_rounded,
                          label: heading == null ? '--°' : '${heading.round()}°',
                          heading: heading,
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ),

          if (_isLoading)
            Container(
              color: _bgColor.withValues(alpha: 0.85),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ScaleTransition(
                      scale: _pulseAnimation,
                      child: Container(
                        width: 64, height: 64,
                        decoration: BoxDecoration(
                          color: _couleurPrincipale.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: _couleurPrincipale, width: 2),
                        ),
                        child: Icon(Icons.directions,
                            color: _couleurPrincipale, size: 30),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Calcul du trajet...',
                      style: TextStyle(
                        color: _textColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          if (_erreur != null && !_isLoading)
            Positioned(
              top: MediaQuery.of(context).padding.top + 80,
              left: 16, right: 16,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.red.shade900.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.red.shade700),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber,
                        color: Colors.orange, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_erreur!,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ),

          Positioned(
            bottom: 0, left: 0, right: 0,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(_panelAnimation),
              child: _buildBottomPanel(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPanel() {
    return GestureDetector(
      onTap: () {
        setState(() => _panelExpanded = !_panelExpanded);
        HapticFeedback.selectionClick();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: _bgColor,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: _isNight
                  ? AppTheme.darkStroke
                  : Colors.black.withValues(alpha: 0.25),
              blurRadius: 30,
              offset: const Offset(0, -8),
            ),
          ],
        ),
        padding: EdgeInsets.fromLTRB(
          20, 16, 20,
          MediaQuery.of(context).padding.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36, height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: _isNight ? AppTheme.darkStroke : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            if (_isNavigating) _buildNavigationGuidance(),

            _buildEtapeCourante(),

            if (widget.trajet.segments.isNotEmpty) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (_segmentActif + 1) / widget.trajet.segments.length,
                  minHeight: 4,
                  backgroundColor: _surfaceColor,
                  valueColor: AlwaysStoppedAnimation<Color>(_couleurPrincipale),
                ),
              ),
            ],

            const SizedBox(height: 14),

            Row(
              children: [
                _buildInfoChip(
                  Icons.payments_outlined,
                  '${widget.trajet.prixTotal} FCFA',
                  'Total',
                  _couleurPrincipale,
                ),
                const SizedBox(width: 10),
                _buildInfoChip(
                  Icons.timer_outlined,
                  '${widget.trajet.dureeTotal} min',
                  'Durée',
                  const Color(0xFF2196F3),
                ),
                const SizedBox(width: 10),
                _buildInfoChip(
                  Icons.swap_horiz,
                  '${widget.trajet.correspondances}',
                  'Corresp.',
                  const Color(0xFF00C896),
                ),
              ],
            ),

            AnimatedCrossFade(
              duration: const Duration(milliseconds: 300),
              crossFadeState: _panelExpanded
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: Column(
                children: [
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _surfaceColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Étapes du trajet',
                          style: TextStyle(
                            color: _textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...widget.trajet.segments.asMap().entries.map((e) {
                          final i = e.key;
                          final s = e.value;
                          final isActive = i == _segmentActif;
                          return _buildEtapeRow(s, i, isActive);
                        }),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  if (_segmentActif < widget.trajet.segments.length - 1)
                    GestureDetector(
                      onTap: _segmentSuivant,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              _couleurPrincipale,
                              _couleurPrincipale.withValues(alpha: 0.7),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: _couleurPrincipale.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.skip_next,
                                color: Colors.white, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Étape suivante',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHudChip({
    required IconData icon,
    required String label,
    String? tooltip,
    double? heading,
  }) {
    final chip = Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: _bgColor.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(ExplorerTheme.radiusSheet),
        border: Border.all(
          color: _isNight ? AppTheme.darkStroke : Colors.white,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.rotate(
            angle: heading == null ? 0 : heading * math.pi / 180,
            child: Icon(icon, size: 16, color: ExplorerTheme.lagoonDeep),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _textColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }

  Widget _buildNavigationGuidance() {
    final guidanceColor = _hasArrived ? const Color(0xFF00C896) : _couleurPrincipale;

    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: guidanceColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: guidanceColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: guidanceColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _hasArrived ? Icons.check_circle : Icons.navigation,
              color: guidanceColor,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _hasArrived ? 'Arrivé' : 'Prochaine manœuvre',
                  style: TextStyle(
                    color: guidanceColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _nextInstruction,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$_remainingMinutes min',
                style: TextStyle(
                  color: _textColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '${(_remainingMeters / 1000).toStringAsFixed(1)} km',
                style: TextStyle(
                  color: _subTextColor,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEtapeCourante() {
    final s = _segmentCourant;
    final isTransport = s.type == TypeSegment.transport;
    final color = isTransport ? _couleurPrincipale : const Color(0xFF00C896);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isTransport ? Icons.directions_bus : Icons.directions_walk,
              color: color, size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.description,
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                if (s.conseil != null && s.conseil!.isNotEmpty)
                  Text(
                    s.conseil!,
                    style: TextStyle(color: _subTextColor, fontSize: 11),
                  ),
                Text(
                  '${s.dureeMinutes} min · ${s.prix > 0 ? "${s.prix} FCFA" : "A pied"}',
                  style: TextStyle(color: _subTextColor, fontSize: 11),
                ),
              ],
            ),
          ),
          Text(
            '${_segmentActif + 1}/${widget.trajet.segments.length}',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEtapeRow(Segment s, int index, bool isActive) {
    final isTransport = s.type == TypeSegment.transport;
    final color = isActive
        ? _couleurPrincipale
        : (isTransport
            ? _couleurPrincipale.withValues(alpha: 0.5)
            : const Color(0xFF00C896).withValues(alpha: 0.5));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 28, height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
              border: isActive
                  ? Border.all(color: color, width: 1.5)
                  : null,
            ),
            child: Icon(
              isTransport ? Icons.directions_bus : Icons.directions_walk,
              color: color, size: 14,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.description,
                  style: TextStyle(
                    color: isActive ? _textColor : _subTextColor,
                    fontSize: 11,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (s.conseil != null && s.conseil!.isNotEmpty)
                  Text(
                    s.conseil!,
                    style: TextStyle(
                      color: isActive ? _subTextColor : _subTextColor.withValues(alpha: 0.7),
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          Text(
            '${s.dureeMinutes} min',
            style: TextStyle(
              color: isActive ? _textColor : _subTextColor,
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(
      IconData icon, String valeur, String label, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(height: 4),
            Text(
              valeur,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 11,
                color: _textColor,
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 9, color: _subTextColor),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _isDisposed = true;
    _avatarTimer?.cancel();
    _stationPulseTimer?.cancel();
    _clockTimer?.cancel();
    _navSubscription?.cancel();
    _navService.stopNavigation();
    _panelController.dispose();
    _pulseController.dispose();
    _hudClock.dispose();
    _headingNotifier.dispose();
    _isBackgrounded.dispose();
    _mapController = null; // le widget MapLibreMap libère déjà le contrôleur
    super.dispose();
  }
}

