import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:http/http.dart' as http;
import '../core/gares_map_layer.dart';
import '../core/map_annotation_manager.dart';
import '../core/map_config.dart';
import '../core/theme/explorer_theme.dart';
import '../data/lignes_mock.dart';
import '../services/cluster_service.dart';
import '../services/gtfs_loader.dart';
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
import 'navigation/navigation_bottom_panel.dart';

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
  GaresMapLayer? _garesLayer;
  bool _styleLoaded = false;
  final Map<String, Symbol> _symbols = {};
  List<LatLng> _routePoints = [];
  bool _isLoading = true;
  String? _erreur;
  double? _userLat;
  double? _userLon;
  bool _settingsLoaded = false;
  bool _isNight = false;
  ExplorerAmbienceMode _ambienceMode = SettingsService.ambienceModeNotifier.value;
  ExplorerAmbience _resolvedAmbience =
      SettingsService.ambienceModeNotifier.value.resolve();
  Timer? _ambienceTimer;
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
  bool _isSimulating = false;
  bool _is3DMode = false;
  bool _autoRecenter = true;
  DateTime? _programmaticCameraUntil;
  LatLng? _lastKnownNavPos;
  int _lastTraveledRouteIndex = -1;
  String _nextInstruction = 'Tape sur ▶ pour simuler ou sur la flèche pour le guidage GPS';
  int _remainingMinutes = 0;
  double _remainingMeters = 0;
  bool _hasArrived = false;
  DateTime? _lastWalkingRoutingRequest;


  Color get _bgColor => _isNight ? AppTheme.darkBg : Colors.white;
  Color get _textColor => _isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);

  Color get _couleurPrincipale {
    final resume = widget.trajet.resume;
    if (resume.contains('Woro')) return const Color(0xFFFF6B2B);
    if (resume.contains('Gbaka')) return const Color(0xFF00C896);
    if (resume.contains('SOTRA')) return const Color(0xFF2196F3);
    return const Color(0xFFFF6B2B);
  }

  TransportType _transportTypeForSegment(Segment s) {
    if (s.gare != null) return s.gare!.type;
    final desc = s.description.toLowerCase();
    if (desc.contains('sotra') || desc.contains('bus')) {
      return TransportType.sotra;
    }
    if (desc.contains('gbaka')) return TransportType.gbaka;
    if (desc.contains('yango')) return TransportType.yango;
    if (desc.contains('woro')) return TransportType.woroWoro;
    final resume = widget.trajet.resume.toLowerCase();
    if (resume.contains('sotra')) return TransportType.sotra;
    if (resume.contains('gbaka')) return TransportType.gbaka;
    return TransportType.woroWoro;
  }

  String _arenaImageForType(TransportType type) => switch (type) {
        TransportType.woroWoro => 'arena_orange',
        TransportType.gbaka => 'arena_green',
        TransportType.sotra => 'arena_blue',
        TransportType.yango => 'arena_yellow',
      };

  String _stationNameForSegment(Segment s, {bool descente = false}) {
    if (descente) {
      final nom = s.arretDescente?.trim();
      if (nom != null && nom.isNotEmpty) return nom;
      return 'Arrêt de descente';
    }
    final montee = s.arretMontee?.trim();
    if (montee != null && montee.isNotEmpty) return montee;
    final gareNom = s.gare?.nom.trim();
    if (gareNom != null && gareNom.isNotEmpty) return gareNom;
    return 'Gare d\'embarquement';
  }

  String _stationBadgeText(int index, {required bool isActive, required bool isVisited}) {
    if (isVisited) return 'PASSÉE';
    if (isActive) return index == 0 ? 'MONTER ICI' : 'CORRESPONDANCE';
    return index == 0 ? 'EMBARQUEMENT' : 'CORRESPONDANCE';
  }

  Future<void> _chargerGaresSurCarte() async {
    final layer = _garesLayer;
    if (layer == null || _isDisposed || !mounted) return;

    var items = ClusterService.itemsCourants;
    if (items.isEmpty) {
      final lignes = GtfsLoader.instance.lignes.isNotEmpty
          ? [...GtfsLoader.instance.lignes, ...lignesMock]
          : lignesMock;
      items = ClusterService.construireItems(lignes: lignes);
    }
    if (items.isEmpty) return;

    final refLat = ((_userLat ?? widget.destLat) + widget.destLat) / 2;
    final refLon = ((_userLon ?? widget.destLon) + widget.destLon) / 2;

    final tries = List<ArretClusterItem>.of(items)
      ..sort((a, b) {
        final da = (a.location.latitude - refLat).abs() +
            (a.location.longitude - refLon).abs();
        final db = (b.location.latitude - refLat).abs() +
            (b.location.longitude - refLon).abs();
        return da.compareTo(db);
      });

    await layer.update(tries.take(350).toList(growable: false));
  }

  Future<void> _onMapTap(math.Point<double> point, LatLng coordinates) async {
    final layer = _garesLayer;
    if (layer == null || !mounted) return;
    final item = await layer.hitTest(point);
    if (item == null || !mounted) return;
    HapticFeedback.selectionClick();
    final infos = [
      item.nom,
      if (item.ligneNom.isNotEmpty) item.ligneNom,
      if (item.prix > 0) '${item.prix} FCFA',
    ].join(' · ');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(infos),
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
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

    SettingsService.ambienceModeNotifier.addListener(_onAmbienceSettingChanged);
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
    var mode = ExplorerAmbienceMode.auto;
    var quality = ExplorerGraphicsQuality.auto;
    try {
      mode = await SettingsService.getAmbienceMode();
      quality = await SettingsService.getExplorerGraphicsQuality();
    } catch (_) {
      // réglage illisible : mode auto par défaut
    }
    final ambience = mode.resolve();
    final mapStyle = await _loadNavigationStyle(ambience, quality);
    if (!mounted) return;
    setState(() {
      _ambienceMode = mode;
      _resolvedAmbience = ambience;
      _isNight = ambience == ExplorerAmbience.night;
      _graphicsQuality = quality;
      _mapStyleString = mapStyle;
      _settingsLoaded = true;
    });
    _configureAmbienceTimer();
    if (_animationsAllowed) {
      _pulseController.repeat(reverse: true);
    } else {
      _pulseController.stop();
    }
  }

  Future<String> _loadNavigationStyle(
    ExplorerAmbience ambience,
    ExplorerGraphicsQuality quality,
  ) async {
    try {
      return await MapConfig.loadExplorerStyle(
        ambience,
        includeBuildings: quality != ExplorerGraphicsQuality.economical,
        navigationMode: true,
      );
    } catch (_) {
      return ambience == ExplorerAmbience.night
          ? MapConfig.styleUrlDark
          : MapConfig.styleUrlHybrid;
    }
  }

  void _configureAmbienceTimer() {
    _ambienceTimer?.cancel();
    _ambienceTimer = null;
    if (_ambienceMode == ExplorerAmbienceMode.auto) {
      _ambienceTimer = Timer.periodic(
        ExplorerTheme.ambientCheckInterval,
        (_) => _syncAutoAmbience(),
      );
    }
  }

  Future<void> _syncAutoAmbience() async {
    if (!mounted || _isDisposed || _ambienceMode != ExplorerAmbienceMode.auto) {
      return;
    }
    final next = ExplorerTheme.nextAmbienceIfChanged(
      current: _resolvedAmbience,
      mode: _ambienceMode,
    );
    if (next == null) return;
    await _applyResolvedAmbience(next);
  }

  void _onAmbienceSettingChanged() {
    if (!mounted || _isDisposed) return;
    final mode = SettingsService.ambienceModeNotifier.value;
    final next = ExplorerTheme.nextAmbienceIfChanged(
      current: _resolvedAmbience,
      mode: mode,
    );
    setState(() => _ambienceMode = mode);
    _configureAmbienceTimer();
    if (next != null) {
      unawaited(_applyResolvedAmbience(next));
    }
  }

  Future<void> _applyResolvedAmbience(ExplorerAmbience ambience) async {
    final mapStyle = await _loadNavigationStyle(ambience, _graphicsQuality);
    if (!mounted || _isDisposed) return;
    setState(() {
      _resolvedAmbience = ambience;
      _isNight = ambience == ExplorerAmbience.night;
      _mapStyleString = mapStyle;
    });
    final controller = _mapController;
    if (controller != null) {
      _styleLoaded = false;
      _garesLayer = null;
      await controller.setStyle(mapStyle);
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
  if (!_styleLoaded || _annotationManager == null || _isDisposed || !mounted) {
    return;
  }
  await _annotationManager?.clearLines();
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
        segColor = switch (_transportTypeForSegment(s)) {
          TransportType.woroWoro => const Color(0xFFFF6B2B),
          TransportType.gbaka => const Color(0xFF00C896),
          TransportType.sotra => const Color(0xFF2196F3),
          TransportType.yango => const Color(0xFFFFEB3B),
        };
      }

      final colorHex =
          '#${segColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

      try {
        if (isWalking) {
          await _annotationManager?.addLine(
            id: 'segment_$i',
            points: points,
            color: colorHex,
            width: 4.0,
            opacity: 0.9,
            join: 'round',
          );
        } else {
          // Contour sombre en hex 6 caractères (MapLibre GL JS rejette parfois
          // les hex 8 caractères ; l'opacité est portée par `opacity`).
          final shadowHex = _isNight ? '#000000' : '#333333';
          await _annotationManager?.addLine(
            id: 'shadow_$i',
            points: points,
            color: shadowHex,
            width: 8.0,
            opacity: _isNight ? 0.4 : 0.22,
            join: 'round',
          );
          await _annotationManager?.addLine(
            id: 'segment_$i',
            points: points,
            color: colorHex,
            width: 5.0,
            opacity: 1.0,
            join: 'round',
          );
        }
      } catch (e) {
        debugPrint('⚠️ Erreur tracé segment_$i: $e');
      }
    }
  }

  if (mounted) setState(() => _routePoints = allPoints);

  final activeSegment = _findActiveSegment();
  _navService.configure(
    destination: LatLng(widget.destLat, widget.destLon),
    routePoints: allPoints,
    activeSegment: activeSegment,
    segments: widget.trajet.segments,
    initialSegmentIndex: _segmentActif,
  );

  await Future.delayed(const Duration(milliseconds: 200));
  await _ajusterCamera();
}

  Future<List<LatLng>> _fetchOsrmRoute(
    String baseUrl,
    double fromLat,
    double fromLon,
    double toLat,
    double toLon,
  ) async {
    final url = Uri.parse(
      '$baseUrl/'
      '$fromLon,$fromLat;$toLon,$toLat'
      '?overview=full&geometries=geojson',
    );

    final response = await http
        .get(
          url,
          // Sur Web, `User-Agent` est un en-tête interdit qui déclenche un
          // preflight CORS rejeté par les serveurs OSRM publics.
          headers: kIsWeb ? null : const {'User-Agent': 'TransitCI/0.1.0'},
        )
        .timeout(
          const Duration(seconds: 6),
          onTimeout: () => http.Response('', 408),
        );
    if (response.statusCode != 200) return const [];

    final data = jsonDecode(response.body);
    final routes = data['routes'] as List?;
    if (routes == null || routes.isEmpty) return const [];

    final coords = routes[0]['geometry']['coordinates'] as List?;
    if (coords == null || coords.isEmpty) return const [];

    return coords
        .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
        .toList();
  }

  Future<List<LatLng>> _getRoutePoints(
      double fromLat, double fromLon, double toLat, double toLon,
      {bool walking = true}) async {
    final fallback = (fromLat == toLat && fromLon == toLon)
        ? <LatLng>[LatLng(fromLat, fromLon)]
        : <LatLng>[LatLng(fromLat, fromLon), LatLng(toLat, toLon)];

    try {
      if (walking && _lastWalkingRoutingRequest != null) {
        final elapsed = DateTime.now().difference(_lastWalkingRoutingRequest!);
        if (elapsed < const Duration(seconds: 1)) {
          await Future.delayed(const Duration(seconds: 1) - elapsed);
        }
      }
      // Le serveur OSRM public standard ne propose que le profil voiture :
      // FOSSGIS expose un serveur dédié au profil piéton.
      const footBase =
          'https://routing.openstreetmap.de/routed-foot/route/v1/driving';
      const driveBase = 'https://router.project-osrm.org/route/v1/driving';

      if (walking) _lastWalkingRoutingRequest = DateTime.now();
      var points = await _fetchOsrmRoute(
        walking ? footBase : driveBase,
        fromLat,
        fromLon,
        toLat,
        toLon,
      );

      // Si le serveur piéton ne répond pas, repli sur le serveur OSRM principal.
      if (points.isEmpty && walking) {
        points = await _fetchOsrmRoute(
          driveBase,
          fromLat,
          fromLon,
          toLat,
          toLon,
        );
      }

      return points.length >= 2 ? points : fallback;
    } catch (e) {
      debugPrint('⚠️ Routage OSRM indisponible, tracé direct utilisé: $e');
      return fallback;
    }
  }

Future<void> _placerMarqueurs() async {
  if (!_styleLoaded || _annotationManager == null || _isDisposed || !mounted) return;
  await _annotationManager!.clearMarkers();
  _symbols.clear();

  final labelColor = _isNight ? '#FFFFFF' : '#101820';
  final haloColor = _isNight ? '#101820' : '#FFFFFF';

  // Marqueur POINT DE DÉPART fixe de l'itinéraire
  final startLat = _userLat ??
      (widget.trajet.segments.isNotEmpty
          ? widget.trajet.segments.first.deLatitude
          : null);
  final startLon = _userLon ??
      (widget.trajet.segments.isNotEmpty
          ? widget.trajet.segments.first.deLongitude
          : null);
  if (startLat != null && startLon != null) {
    final departPin = await _annotationManager!.addMarker(
      id: 'depart',
      position: LatLng(startLat, startLon),
      imageName: 'pin_depart',
      size: 0.9,
      anchor: 'bottom',
    );
    _symbols['depart'] = departPin;
  }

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

  // Marqueurs GARES d'embarquement et de correspondance du trajet
  final segmentsTransport = _segmentsTransport;
  final activeStationIndex = _activeStationMarkerIndex;
  for (int i = 0; i < segmentsTransport.length; i++) {
    final s = segmentsTransport[i];
    final type = _transportTypeForSegment(s);
    final imageName = _arenaImageForType(type);
    final nomGare = _stationNameForSegment(s);

    final isVisited = i < activeStationIndex;
    final isActive = i == activeStationIndex;
    final baseSize = isVisited ? 0.68 : (isActive ? 0.92 : 0.78);
    final symbol = await _annotationManager!.addMarker(
      id: 'gare_$i',
      position: LatLng(s.deLatitude, s.deLongitude),
      imageName: isVisited ? 'arena_visited' : imageName,
      size: baseSize,
    );
    _symbols['gare_$i'] = symbol;

    final badge = _stationBadgeText(i, isActive: isActive, isVisited: isVisited);
    final label = await _annotationManager!.addTextMarker(
      id: 'gare_label_$i',
      position: LatLng(s.deLatitude, s.deLongitude),
      text: '$nomGare\n$badge',
      size: isActive ? 11.5 : 10.5,
      color: labelColor,
      haloColor: haloColor,
      haloWidth: 2.0,
      offset: const Offset(0, 1.9),
      anchor: 'top',
    );
    _symbols['gare_label_$i'] = label;
  }

  // Marqueur de l'arrêt de descente du dernier segment transport (si distinct
  // de la destination finale et de la gare de montée).
  if (segmentsTransport.isNotEmpty) {
    final lastTransport = segmentsTransport.last;
    final distVersDest = LocationService.distanceEnMetres(
      lat1: lastTransport.versLatitude,
      lon1: lastTransport.versLongitude,
      lat2: widget.destLat,
      lon2: widget.destLon,
    );
    final distDepuisMontee = LocationService.distanceEnMetres(
      lat1: lastTransport.deLatitude,
      lon1: lastTransport.deLongitude,
      lat2: lastTransport.versLatitude,
      lon2: lastTransport.versLongitude,
    );
    if (distVersDest > 40 && distDepuisMontee > 40) {
      final type = _transportTypeForSegment(lastTransport);
      final descenteSymbol = await _annotationManager!.addMarker(
        id: 'gare_descente',
        position: LatLng(lastTransport.versLatitude, lastTransport.versLongitude),
        imageName: _arenaImageForType(type),
        size: 0.78,
      );
      _symbols['gare_descente'] = descenteSymbol;

      final descenteLabel = await _annotationManager!.addTextMarker(
        id: 'gare_descente_label',
        position: LatLng(lastTransport.versLatitude, lastTransport.versLongitude),
        text: '${_stationNameForSegment(lastTransport, descente: true)}\nDESCENDRE',
        size: 10.5,
        color: labelColor,
        haloColor: haloColor,
        haloWidth: 2.0,
        offset: const Offset(0, 1.9),
        anchor: 'top',
      );
      _symbols['gare_descente_label'] = descenteLabel;
    }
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

  void _markProgrammaticCameraMove([int durationMs = 950]) {
    _programmaticCameraUntil =
        DateTime.now().add(Duration(milliseconds: durationMs));
  }

  Future<void> _ajusterCamera() async {
    if (_mapController == null) return;
    final points = <LatLng>[
      ..._routePoints,
      if (_userLat != null && _userLon != null) LatLng(_userLat!, _userLon!),
      LatLng(widget.destLat, widget.destLon),
    ];
    if (points.isEmpty) return;

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLon = points.first.longitude;
    double maxLon = points.first.longitude;

    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLon) minLon = p.longitude;
      if (p.longitude > maxLon) maxLon = p.longitude;
    }

    try {
      // Cadrage complet en 2D pour montrer tout l'itinéraire (départ → gares →
      // destination) sans couper l'arrivée à l'horizon.
      _markProgrammaticCameraMove();
      if (_is3DMode && mounted) {
        setState(() => _is3DMode = false);
      }
      await _mapController!.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat - 0.002, minLon - 0.002),
            northeast: LatLng(maxLat + 0.002, maxLon + 0.002),
          ),
          left: 48,
          top: 145,
          right: 48,
          bottom: 135,
        ),
      );
    } catch (e) {
      debugPrint('⚠️ _ajusterCamera erreur ignorée: $e');
    }
  }

  Future<void> _toggle3D() async {
    final controller = _mapController;
    if (controller == null) return;
    HapticFeedback.selectionClick();
    final enable3D = !_is3DMode;
    setState(() => _is3DMode = enable3D);

    try {
      final pos = await controller.queryCameraPosition();
      final target = _isNavigating && _lastKnownNavPos != null
          ? _lastKnownNavPos!
          : (pos?.target ?? LatLng(_userLat ?? widget.destLat, _userLon ?? widget.destLon));
      final zoom = pos?.zoom ?? 15.0;
      _markProgrammaticCameraMove();
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: enable3D && zoom < 15.6 ? 15.6 : zoom,
            tilt: enable3D ? 55 : 0,
            bearing: enable3D ? (_currentHeading ?? -12) : 0,
          ),
        ),
      );
    } catch (e) {
      debugPrint('⚠️ _toggle3D erreur ignorée: $e');
    }
  }

  void _segmentSuivant() {
    if (_segmentActif < widget.trajet.segments.length - 1) {
      HapticFeedback.mediumImpact();
      setState(() => _segmentActif++);
      _navService.setActiveSegmentIndex(_segmentActif);
      _refreshStationStates();
      final s = _segmentCourant;
      _markProgrammaticCameraMove();
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(s.deLatitude, s.deLongitude),
            zoom: 15.8,
            tilt: _is3DMode ? 52 : 0,
            bearing: _is3DMode ? (_currentHeading ?? -12) : 0,
          ),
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
      final visited = i < active;
      final selected = i == active;
      final image = visited
          ? 'arena_visited'
          : _arenaImageForType(_transportTypeForSegment(segment));
      unawaited(manager.updateMarkerAppearance(
        'gare_$i',
        imageName: image,
        size: visited ? 0.68 : (selected ? 0.92 : 0.78),
      ));
      unawaited(manager.updateMarkerAppearance(
        'gare_label_$i',
        text: '${_stationNameForSegment(segment)}\n${_stationBadgeText(i, isActive: selected, isVisited: visited)}',
        textSize: selected ? 11.5 : 10.5,
        textColor: _isNight ? '#FFFFFF' : '#101820',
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
        size: expanded ? 1.02 : 0.88,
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
      final visible = camera.zoom >= 12.2;
      if (visible == _stationLabelsVisible) return;
      _stationLabelsVisible = visible;
      final stations = _segmentsTransport;
      for (var i = 0; i < stations.length; i++) {
        final active = i == _activeStationMarkerIndex;
        unawaited(manager.updateMarkerAppearance(
          'gare_label_$i',
          textSize: visible ? (active ? 11.5 : 10.5) : 0,
        ));
      }
      if (_symbols.containsKey('gare_descente_label')) {
        unawaited(manager.updateMarkerAppearance(
          'gare_descente_label',
          textSize: visible ? 10.5 : 0,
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
      segments: widget.trajet.segments,
      initialSegmentIndex: _segmentActif,
    );
    _navService.setAutoRecenter(true);

    setState(() {
      _isNavigating = true;
      _isSimulating = false;
      _is3DMode = true;
      _autoRecenter = true;
      _hasArrived = false;
      _lastTraveledRouteIndex = -1;
    });

    _navSubscription = _navService.startNavigation().listen(
      _onNavigationSnapshot,
      onError: (e) {
        debugPrint('Navigation error: $e');
      },
    );
  }

  Future<void> _startSimulation() async {
    if (_routePoints.isEmpty) return;
    if (_isNavigating) {
      await _stopNavigation();
      return;
    }
    HapticFeedback.mediumImpact();
    await _navSubscription?.cancel();
    _navSubscription = null;

    _navService.configure(
      destination: LatLng(widget.destLat, widget.destLon),
      routePoints: _routePoints,
      activeSegment: widget.trajet.segments.isNotEmpty
          ? widget.trajet.segments.first
          : null,
      segments: widget.trajet.segments,
      initialSegmentIndex: 0,
    );
    _navService.setAutoRecenter(true);

    setState(() {
      _segmentActif = 0;
      _isNavigating = true;
      _isSimulating = true;
      _is3DMode = true;
      _autoRecenter = true;
      _hasArrived = false;
      _lastTraveledRouteIndex = -1;
    });
    _refreshStationStates();

    _navSubscription = _navService.startSimulation().listen(
      _onNavigationSnapshot,
      onError: (e) {
        debugPrint('Simulation error: $e');
      },
    );
  }

  Future<void> _stopNavigation() async {
    await _navSubscription?.cancel();
    _navSubscription = null;
    await _navService.stopNavigation();
    await _annotationManager?.removeLine('traveled_path');
    if (!mounted) return;
    setState(() {
      _isNavigating = false;
      _isSimulating = false;
      _hasArrived = false;
      _lastTraveledRouteIndex = -1;
      _nextInstruction = 'Guidage arrêté';
      _remainingMinutes = 0;
      _remainingMeters = 0;
    });
  }

  Future<void> _updateTraveledPath(int routePointIndex) async {
    if (!_styleLoaded || _annotationManager == null || _routePoints.length < 2) {
      return;
    }
    if (routePointIndex < 1 || routePointIndex == _lastTraveledRouteIndex) {
      return;
    }
    _lastTraveledRouteIndex = routePointIndex;
    final end = (routePointIndex + 1).clamp(2, _routePoints.length);
    final traveled = _routePoints.sublist(0, end);
    try {
      await _annotationManager!.removeLine('traveled_path');
      await _annotationManager!.addLine(
        id: 'traveled_path',
        points: traveled,
        color: _isNight ? '#5C6B73' : '#9AA5B1',
        width: 5.5,
        opacity: 0.82,
        join: 'round',
      );
    } catch (_) {}
  }

  void _onNavigationSnapshot(NavigationSnapshot snapshot) {
    if (!mounted || _isDisposed) return;
    final segmentChanged = snapshot.activeSegmentIndex != _segmentActif &&
        snapshot.activeSegmentIndex >= 0 &&
        snapshot.activeSegmentIndex < widget.trajet.segments.length;

    _lastKnownNavPos = snapshot.snappedPosition ?? snapshot.position;

    setState(() {
      if (segmentChanged) {
        _segmentActif = snapshot.activeSegmentIndex;
      }
      _nextInstruction = snapshot.nextInstruction;
      _remainingMinutes = snapshot.remainingMinutes;
      _remainingMeters = snapshot.remainingMeters;
      _hasArrived = snapshot.hasArrived;
    });

    if (segmentChanged) {
      _refreshStationStates();
    }

    if (snapshot.bearing != null && snapshot.bearing! >= 0) {
      _currentHeading = snapshot.bearing;
      _headingNotifier.value = _currentHeading;
    }

    unawaited(_updateTraveledPath(snapshot.routePointIndex));

    if (snapshot.hasArrived) {
      _onArrived();
    }

    _animatePlayerAvatar(
      snapshot.snappedPosition ?? snapshot.position,
      snapshot.bearing,
    );

    if (_autoRecenter && _mapController != null) {
      _markProgrammaticCameraMove();
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: snapshot.snappedPosition ?? snapshot.position,
            zoom: 16.8,
            tilt: _is3DMode ? 55 : 0,
            bearing: _is3DMode ? (snapshot.bearing ?? _currentHeading ?? 0) : 0,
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
    HapticFeedback.selectionClick();
    final next = !_autoRecenter;
    setState(() => _autoRecenter = next);
    _navService.setAutoRecenter(next);
    if (next && _mapController != null && _lastKnownNavPos != null) {
      _markProgrammaticCameraMove();
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: _lastKnownNavPos!,
            zoom: 16.8,
            tilt: _is3DMode ? 55 : 0,
            bearing: _is3DMode ? (_currentHeading ?? 0) : 0,
          ),
        ),
      );
    }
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
              tilt: 0,
              bearing: 0,
            ),
            styleString: _mapStyleString ??
                (_isNight ? MapConfig.styleUrlDark : MapConfig.styleUrlHybrid),
            onMapCreated: (controller) {
              _mapController = controller;
              _annotationManager = MapAnnotationManager(controller);
              if (mounted) setState(() {});
            },
            onStyleLoadedCallback: () async {
              final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
              try {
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

                // Couche native des gares du réseau (badges Canvas + libellés)
                if (mounted && _mapController != null) {
                  await _mapController!.setSymbolIconAllowOverlap(true);
                  await _mapController!.setSymbolIconIgnorePlacement(true);
                  await _mapController!.setSymbolTextAllowOverlap(true);
                  final layer = GaresMapLayer(
                    _mapController!,
                    annotationManager: _annotationManager,
                    ambience: _resolvedAmbience,
                    graphicsQuality: _graphicsQuality,
                    devicePixelRatio: devicePixelRatio,
                  );
                  _garesLayer = layer;
                  await layer.install();
                  if (!mounted || _isDisposed || _garesLayer != layer) return;
                  await _chargerGaresSurCarte();
                  if (!mounted || _isDisposed || _garesLayer != layer) return;
                }
              } catch (e) {
                debugPrint('⚠️ onStyleLoadedCallback erreur: $e');
              }

              if (!mounted || _isDisposed) return;
              _stationLabelsVisible = null;
              setState(() => _styleLoaded = true);
              if (_routePoints.isNotEmpty && mounted && !_isDisposed) {
                await _tracerTousLesSegments();
                await _placerMarqueurs();
                await _adaptStationLabelsToZoom();
              }
            },
            onCameraMove: (position) {
              if (_isNavigating &&
                  _autoRecenter &&
                  (_programmaticCameraUntil == null ||
                      DateTime.now().isAfter(_programmaticCameraUntil!))) {
                _navService.setAutoRecenter(false);
                if (mounted) setState(() => _autoRecenter = false);
              }
            },
            onCameraIdle: _adaptStationLabelsToZoom,
            onMapClick: _onMapTap,
            myLocationEnabled: false,
            compassEnabled: false,
            logoEnabled: false,
            scaleControlEnabled: false,
            // L'attribution (MapTiler/OSM) doit rester visible au-dessus du
            // panneau replié, sans recouvrir les contrôles de la carte.
            // `maplibre_gl_web` attend des entiers (`int`) pour les marges :
            // passer un `double` lève un TypeError dans `initPlatform` et
            // empêche `onMapCreated` / le tracé de l'itinéraire.
            attributionButtonMargins: math.Point<int>(
              6,
              (MediaQuery.sizeOf(context).height *
                          NavigationBottomPanel.collapsedSize +
                      16)
                  .round(),
            ),
          ),

          Positioned(
            top: 0, left: 0, right: 0,
            height: 120,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      _isNight
                          ? AppTheme.darkOverlay
                          : (_resolvedAmbience == ExplorerAmbience.twilight
                              ? const Color(0xBBEED8BC)
                              : const Color(0xCCFFFFFF)),
                      Colors.transparent,
                    ],
                  ),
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
                 const SizedBox(width: 8),
                 Tooltip(
                   message: 'Voir tout l\'itinéraire',
                   child: GestureDetector(
                     key: const ValueKey('nav-fit-route'),
                     onTap: () {
                       HapticFeedback.lightImpact();
                       _ajusterCamera();
                     },
                     child: Container(
                       width: 42,
                       height: 42,
                       alignment: Alignment.center,
                       decoration: BoxDecoration(
                         color: _bgColor.withValues(alpha: 0.92),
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
                           color: _couleurPrincipale, size: 19),
                     ),
                   ),
                 ),
                 if (_mapController != null) ...[
                   const SizedBox(width: 6),
                   Tooltip(
                     message: _is3DMode ? 'Passer en vue 2D' : 'Passer en vue 3D',
                     child: GestureDetector(
                       key: const ValueKey('nav-toggle-3d'),
                       onTap: _toggle3D,
                       child: Container(
                         width: 42,
                         height: 42,
                         alignment: Alignment.center,
                         decoration: BoxDecoration(
                           color: _is3DMode
                               ? AppTheme.primary
                               : _bgColor.withValues(alpha: 0.92),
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
                         child: Icon(
                           Icons.view_in_ar_rounded,
                           color: _is3DMode ? Colors.white : _textColor,
                           size: 19,
                         ),
                       ),
                     ),
                   ),
                   const SizedBox(width: 6),
                   Tooltip(
                     message: _isSimulating
                         ? 'Arrêter la simulation'
                         : 'Simuler le déplacement',
                     child: GestureDetector(
                       key: const ValueKey('nav-simulate'),
                       onTap: _isSimulating ? _stopNavigation : _startSimulation,
                       child: Container(
                         width: 42,
                         height: 42,
                         alignment: Alignment.center,
                         decoration: BoxDecoration(
                           color: _isSimulating
                               ? Colors.red.shade600
                               : ExplorerTheme.lagoonDeep,
                           shape: BoxShape.circle,
                           boxShadow: [
                             BoxShadow(
                               color: (_isSimulating
                                       ? Colors.red
                                       : ExplorerTheme.lagoonDeep)
                                   .withValues(alpha: 0.35),
                               blurRadius: 10,
                               offset: const Offset(0, 3),
                             ),
                           ],
                         ),
                         child: Icon(
                           _isSimulating
                               ? Icons.stop_rounded
                               : Icons.play_arrow_rounded,
                           color: Colors.white,
                           size: 22,
                         ),
                       ),
                     ),
                   ),
                   const SizedBox(width: 6),
                   Tooltip(
                     message: (_isNavigating && !_isSimulating)
                         ? 'Arrêter le guidage GPS'
                         : 'Démarrer le guidage GPS',
                     child: GestureDetector(
                       key: const ValueKey('nav-start-gps'),
                       onTap: (_isNavigating && !_isSimulating)
                           ? _stopNavigation
                           : _startNavigation,
                       child: Container(
                         width: 42,
                         height: 42,
                         alignment: Alignment.center,
                         decoration: BoxDecoration(
                           color: (_isNavigating && !_isSimulating)
                               ? Colors.red.shade600
                               : AppTheme.primary,
                           shape: BoxShape.circle,
                           boxShadow: [
                             BoxShadow(
                               color: ((_isNavigating && !_isSimulating)
                                       ? Colors.red
                                       : AppTheme.primary)
                                   .withValues(alpha: 0.4),
                               blurRadius: 12,
                               offset: const Offset(0, 3),
                             ),
                           ],
                         ),
                         child: Icon(
                           (_isNavigating && !_isSimulating)
                               ? Icons.stop_rounded
                               : Icons.navigation_rounded,
                           color: Colors.white,
                           size: 19,
                         ),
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

          if (_isNavigating && !_autoRecenter)
            Positioned(
              right: 16,
              bottom: MediaQuery.sizeOf(context).height *
                      NavigationBottomPanel.collapsedSize +
                  20,
              child: GestureDetector(
                key: const ValueKey('nav-recenter-pill'),
                onTap: _toggleRecenter,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _bgColor.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppTheme.primary, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.my_location_rounded,
                        color: AppTheme.primary,
                        size: 16,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Recentrer',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          Positioned.fill(
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(_panelAnimation),
              child: NavigationBottomPanel(
                trajet: widget.trajet,
                segmentActif: _segmentActif,
                isNavigating: _isNavigating,
                isNight: _isNight,
                accent: _couleurPrincipale,
                hasArrived: _hasArrived,
                nextInstruction: _nextInstruction,
                remainingMinutes: _remainingMinutes,
                remainingMeters: _remainingMeters,
                onNextStep: _segmentSuivant,
              ),
            ),
          ),
        ],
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

  @override
  void dispose() {
    SettingsService.ambienceModeNotifier.removeListener(_onAmbienceSettingChanged);
    WidgetsBinding.instance.removeObserver(this);
    _isDisposed = true;
    _ambienceTimer?.cancel();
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

