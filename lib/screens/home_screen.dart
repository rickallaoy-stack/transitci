import 'dart:async';
import 'dart:math' show Point;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:geolocator/geolocator.dart';
import 'home/gare_route_picker_sheet.dart';
import 'home/home_bottom_panel.dart';
import 'home/home_header.dart';
import 'home/home_map_controls.dart';
import 'home/home_map_view.dart';
import 'home/home_overlays.dart';
import 'passager/profile_screen.dart';
import '../core/gares_map_layer.dart';
import '../core/map_annotation_manager.dart';
import '../services/cluster_service.dart';
import '../services/location_service.dart';
import '../services/offline_cache_service.dart';
import '../services/supabase_service.dart';
import '../services/gtfs_loader.dart';
import '../widgets/signaler_arret_widget.dart';
import '../services/routing_service.dart';
import '../services/settings_service.dart';
import '../services/crowdsourcing_service.dart';
import '../services/guide_service.dart';
import '../services/line_preview_service.dart';
import '../data/lignes_mock.dart';
import '../models/gare.dart';
import '../models/ligne.dart';
import '../models/trajet.dart';
import '../models/conditions_trafic.dart';
import '../app_theme.dart';
import '../core/map_config.dart';
import '../core/theme/explorer_theme.dart';
import '../widgets/ai_guide_overlay.dart';
import 'results_screen.dart';

// ── Onglets navbar ─────────────────────────────────────────────────
enum _NavTab { accueil, itineraires, qr, lignes, profil }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {

  // ── Navigation ──────────────────────────────────────────────────
  _NavTab _currentTab = _NavTab.accueil;

  // ── Carte ───────────────────────────────────────────────────────
  MapLibreMapController? _mapController;
  MapAnnotationManager? _annotationManager;

  // ── État style MapLibre ─────────────────────────────────────────
  bool _styleLoaded = false;
  final Completer<void> _styleReadyCompleter = Completer<void>();

  // ── Bottom panel ────────────────────────────────────────────────
  final GlobalKey<HomeBottomPanelState> _bottomPanelKey = GlobalKey<HomeBottomPanelState>();

  // ── État général ────────────────────────────────────────────────
  Position? _currentPosition;
  double? _destLat;
  double? _destLon;
  String? _destNom;
  bool _isLoading = true;
  bool _isSearching = false;
  bool _rechercheActive = false;
  ExplorerAmbienceMode _ambienceMode = SettingsService.ambienceModeNotifier.value;
  ExplorerAmbience _resolvedAmbience =
      SettingsService.ambienceModeNotifier.value.resolve();
  ExplorerGraphicsQuality _graphicsQuality =
      SettingsService.graphicsQualityNotifier.value;
  Timer? _ambienceTimer;
  String? _mapStyleString;
  String? _errorMessage;
  bool _mapReady = false;
  Timer? _loadingTimeout;

  // ── Markers MapLibre ────────────────────────────────────────────
  GaresMapLayer? _garesLayer;

  // ── Timers & streams ────────────────────────────────────────────
  Timer? _vehiculeTimer;
  StreamSubscription<Position>? _positionStreamSub;
  bool _positionStreamStarted = false;
  bool _followUser = false;
  bool _isLoadingVehicles = false;
  int _liveVehicleCount = 0;
  final Map<String, LatLng> _vehiculeLastPos = {};
  final Map<String, double> _vehiculeLastBearing = {};
  Timer? _cameraDebounce;
  DateTime? _lastPositionUpdate;
  DateTime? _lastUiOverlayInteractionAt;
  static const _positionThrottle = Duration(milliseconds: 1000);
  static const _uiOverlayClickGuard = Duration(milliseconds: 350);

  // ── Données ─────────────────────────────────────────────────────
  List<ArretSignale> _arretsSignales = [];
  List<Ligne> _lignesActives = [];
  List<Ligne> _lignesReseau = const [];

  // ── Icônes ──────────────────────────────────────────────────────
  Uint8List? _iconUserPosition;
  Uint8List? _iconUserPositionPulse;

  // ── Conditions trafic ───────────────────────────────────────────
  final ConditionsTrafic _conditions = const ConditionsTrafic();

  // ── Départ personnalisé ─────────────────────────────────────────
  LatLng? _departurePosition;
  String? _departureLabel;
  bool _selectingDepartureMode = false;
  bool _is3DMode = false;

  // ── Caméra par défaut ───────────────────────────────────────────
  static const CameraPosition _defaultPosition = CameraPosition(
    target: LatLng(5.3600, -4.0083),
    zoom: 13,
  );
  static const LatLng _origineParDefaut = LatLng(5.3600, -4.0083);

  // ── Getters ─────────────────────────────────────────────────────
  bool get _isNight => _resolvedAmbience == ExplorerAmbience.night;

  bool get _canSearch =>
      _destNom != null && _destLat != null && _destLon != null;
  bool get _hasCustomDeparture => _departurePosition != null;

  LatLng get _originPosition {
    if (_departurePosition != null) return _departurePosition!;
    if (_currentPosition != null) {
        return LatLng(_currentPosition!.latitude, _currentPosition!.longitude);
      }
    return _origineParDefaut;
  }

  // ── Init ────────────────────────────────────────────────────────
  bool _iconsInitialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SettingsService.ambienceModeNotifier.addListener(_onAmbienceSettingChanged);
    SettingsService.graphicsQualityNotifier.addListener(
      _onGraphicsQualityChanged,
    );
    _loadSettings();
    _chargerGtfsEnArrierePlan();
    GuideService().start();

    _loadingTimeout = Timer(const Duration(seconds: 10), () {
      if (mounted && _isLoading) {
        debugPrint('⚠️ Timeout loading overlay');
        _mapReady = true;
        _tryHideLoading();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_iconsInitialized) {
      _iconsInitialized = true;
      _preloadIcons().then((_) => _loadPosition());
    }
  }

  Future<void> _loadSettings() async {
    final mode = await SettingsService.getAmbienceMode();
    final quality = await SettingsService.getExplorerGraphicsQuality();
    final ambience = mode.resolve();
    final style = await _loadStyleForAmbience(ambience);
    if (!mounted) return;
    setState(() {
      _ambienceMode = mode;
      _graphicsQuality = quality;
      _resolvedAmbience = ambience;
      _mapStyleString = style;
    });
    _configureAmbienceTimer();
    final controller = _mapController;
    if (controller != null) {
      _styleLoaded = false;
      _garesLayer = null;
      await controller.setStyle(style);
    }
  }

  Future<String> _loadStyleForAmbience(ExplorerAmbience ambience) async {
    try {
      return await MapConfig.loadExplorerStyle(
        ambience,
        includeBuildings: true,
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
    if (!mounted || _ambienceMode != ExplorerAmbienceMode.auto) return;
    final next = ExplorerTheme.nextAmbienceIfChanged(
      current: _resolvedAmbience,
      mode: _ambienceMode,
    );
    if (next == null) return;
    await _applyResolvedAmbience(next);
  }

  void _onAmbienceSettingChanged() {
    if (!mounted) return;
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

  void _onGraphicsQualityChanged() {
    if (!mounted) return;
    final quality = SettingsService.graphicsQualityNotifier.value;
    if (quality == _graphicsQuality) return;
    setState(() => _graphicsQuality = quality);
    unawaited(_applyResolvedAmbience(_resolvedAmbience));
  }

  Future<void> _setAmbienceMode(ExplorerAmbienceMode mode) async {
    _markUiOverlayInteraction();
    await SettingsService.setAmbienceMode(mode);
  }

  void _markUiOverlayInteraction() {
    _lastUiOverlayInteractionAt = DateTime.now();
  }

  bool get _shouldIgnoreMapTap {
    if (!_styleLoaded || _rechercheActive || _isLoading) return true;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return true;
    final lastTap = _lastUiOverlayInteractionAt;
    if (lastTap != null &&
        DateTime.now().difference(lastTap) < _uiOverlayClickGuard) {
      return true;
    }
    return false;
  }

  Future<void> _applyResolvedAmbience(ExplorerAmbience ambience) async {
    final style = await _loadStyleForAmbience(ambience);
    if (!mounted) return;
    setState(() {
      _resolvedAmbience = ambience;
      _mapStyleString = style;
    });
    final controller = _mapController;
    if (controller != null) {
      _styleLoaded = false;
      _garesLayer = null;
      await controller.setStyle(style);
    }
  }

  Future<void> _preloadIcons() async {
    _iconUserPosition = await _createCircleMarker(const Color(0xFF00C896), 20);
    _iconUserPositionPulse = await _createCircleMarker(
        const Color(0xFF00C896).withAlpha((0.18 * 255).round()), 40);
    if (mounted) setState(() {});
  }

  Future<Uint8List> _createCircleMarker(Color color, int size) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
        recorder, Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()));
    canvas.drawCircle(
        Offset(size / 2, size / 2), size * 0.4, Paint()..color = color);
    final image = await recorder.endRecording().toImage(size, size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  // ── Chargement style MapLibre ────────────────────────────────────

  Future<void> _onStyleLoaded() async {
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    _garesLayer = null;
    _annotationManager?.resetTrackedMarkersAfterStyleReload();
    setState(() => _styleLoaded = false);

    if (_iconUserPosition == null || _iconUserPositionPulse == null) {
      await _preloadIcons();
    }
    if (!mounted || _annotationManager == null) return;

    try {
      await _annotationManager!.addImage('_icon_user_position', _iconUserPosition!);
      await _annotationManager!.addImage('_icon_user_position_pulse', _iconUserPositionPulse!);
      await _annotationManager!.addUserLocationImage('user_position_marker');

      await _annotationManager!.addPinImage('pin_depart', const Color(0xFF00C896));
      await _annotationManager!.addPinImage('pin_destination', const Color(0xFFFF6B2B));
      await _annotationManager!.registerLiveVehicleIcons(
        ambience: _resolvedAmbience,
        graphicsQuality: _graphicsQuality,
        devicePixelRatio: devicePixelRatio,
      );

      // Couches natives des gares : une source GeoJSON + 4 SymbolLayer avec
      // badges Canvas par mode (2x/3x), terminus et arrêts communautaires.
      final controller = _mapController;
      if (controller != null && mounted) {
        // Garantit que les marqueurs de départ et de position ne soient jamais
        // masqués par la détection de collision avec les libellés de la carte.
        await controller.setSymbolIconAllowOverlap(true);
        await controller.setSymbolIconIgnorePlacement(true);
        final layer = GaresMapLayer(
          controller,
          annotationManager: _annotationManager,
          ambience: _resolvedAmbience,
          graphicsQuality: _graphicsQuality,
          devicePixelRatio: devicePixelRatio,
        );
        _garesLayer = layer;
        await layer.install();
        if (!mounted || _garesLayer != layer) return;
        if (_arretsSignales.isNotEmpty) {
          await layer.updateArretsSignales(_arretsSignales);
          if (!mounted || _garesLayer != layer) return;
        }
      }

      if (!_styleReadyCompleter.isCompleted) _styleReadyCompleter.complete();
      setState(() => _styleLoaded = true);

      if (_is3DMode) {
        final pos = await _mapController?.queryCameraPosition();
        if (pos != null) {
          _mapController?.animateCamera(CameraUpdate.newCameraPosition(
            CameraPosition(
              target: pos.target,
              zoom: pos.zoom < 15 ? 15 : pos.zoom,
              tilt: 50,
              bearing: 20,
            ),
          ));
        }
      }

      await _updateUserMarker();
      if (_departurePosition != null) {
        await _addDepartureMarker(_departurePosition!);
      }

      // Afficher les gares dès que le style est prêt, même si le GPS attend
      // encore la permission ou si le réseau n'a pas répondu : les lignes
      // embarquées (GTFS/mock) suffisent à remplir la carte.
      if (_lignesActives.isEmpty) {
        _recalculerLignes(source: 'démarrage');
      }
      if (!ClusterService.estInitialise) {
        ClusterService.initialiser(
          onItemsUpdated: _onClusterItemsUpdated,
          lignes: _lignesActives,
        );
      }
      ClusterService.onCameraIdle();
      await _chargerArretsSignales();
      await _chargerVehiculesLive();

      _mapReady = true;
      _tryHideLoading();
    } catch (e) {
      debugPrint('⚠️ onStyleLoaded erreur: $e');
    }
  }

  void _tryHideLoading() {
    if (_mapReady && mounted) {
      setState(() => _isLoading = false);
    }
  }

  // ── Chargement données ───────────────────────────────────────────

  Future<void> _chargerGtfsEnArrierePlan() async {
    try {
      await GtfsLoader.instance.initialize();
      debugPrint('✅ GTFS chargé : ${GtfsLoader.instance.lignes.length} lignes');
      // Les gares GTFS apparaissent dès que le fichier est prêt, sans attendre
      // la position GPS ni la réponse réseau.
      if (mounted) _recalculerLignes(source: 'gtfs');
    } catch (e) {
      debugPrint('⚠️ GTFS erreur : $e');
    }
  }

  Future<void> _chargerLignesSupabase() async {
    // 1) Affichage immédiat du cache Hive : la carte est utilisable hors ligne
    //    sans attendre l'expiration des timeouts réseau.
    final cached = OfflineCacheService.instance.readLignes();
    if (cached.isNotEmpty) {
      _appliquerLignes(cached, source: 'cache');
    }

    // 2) Rafraîchissement réseau (SupabaseService bascule sur le cache en cas
    //    d'échec, mais on garde le timeout défensif de l'écran).
    List<Ligne> lignesSupabase = <Ligne>[];
    try {
      lignesSupabase = await SupabaseService.getLignes().timeout(
        const Duration(seconds: 20),
        onTimeout: () => <Ligne>[],
      );
    } catch (e) {
      debugPrint('⚠️ getLignes() a échoué: $e');
    }
    if (lignesSupabase.isNotEmpty) {
      _appliquerLignes(lignesSupabase, source: 'supabase');
    }
  }

  void _appliquerLignes(List<Ligne> lignesSupabase, {required String source}) {
    // On mémorise les lignes réseau : un rechargement GTFS ultérieur ne doit
    // pas les effacer, il doit simplement recombiner les mêmes sources.
    _lignesReseau = lignesSupabase;
    _recalculerLignes(source: source);
  }

  void _recalculerLignes({required String source}) {
    if (!mounted) return;

    final lignesMockSansSOTRA =
        lignesMock.where((l) => l.type != TransportType.sotra).toList();
    final gtfsLignes = GtfsLoader.instance.lignes;
    final lignesGtfs =
        gtfsLignes.where((l) => l.type != TransportType.sotra).toList();
    final lignesGtfsSotra =
        gtfsLignes.where((l) => l.type == TransportType.sotra).toList();

    final candidates = <Ligne>[...lignesGtfs, ...lignesMockSansSOTRA];
    final deja = <String>{};
    final uniques = <Ligne>[];
    for (final l in candidates) {
      if (l.id.isEmpty) continue;
      if (!deja.add(l.id)) continue;
      uniques.add(l);
    }
    final vu = <String>{...deja};
    final ajoutSupabase = <Ligne>[];
    for (final l in _lignesReseau) {
      if (l.id.isEmpty) continue;
      if (!vu.add(l.id)) continue;
      ajoutSupabase.add(l);
    }
    setState(() {
      _lignesActives = [...uniques, ...lignesGtfsSotra, ...ajoutSupabase];
    });
    // Les gares doivent suivre les lignes réellement affichées (cache puis
    // réseau), sans attendre un déplacement de la caméra.
    ClusterService.mettreAJourLignes(_lignesActives);
    debugPrint('✅ [$source] GTFS=${lignesGtfs.length + lignesGtfsSotra.length} '
        'mock=${lignesMockSansSOTRA.length} '
        'supabase=${_lignesReseau.length} '
        'total=${_lignesActives.length}');
  }

  Future<void> _loadPosition() async {
    await _fetchPosition();
    if (!mounted) return;

    await GtfsLoader.instance.initialize().timeout(
        const Duration(seconds: 20), onTimeout: () {});
    debugPrint('📦 GTFS initialisé: ${GtfsLoader.instance.isLoaded}');

    final lignesSotraFuture = SupabaseService.getLignesSotra().timeout(
        const Duration(seconds: 15), onTimeout: () => <Map<String, dynamic>>[]);
    final supabaseTask = _chargerLignesSupabase().timeout(
        const Duration(seconds: 15), onTimeout: () {});

    final center = _currentPosition != null
        ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
        : _defaultPosition.target;

    final lignesSotra = await lignesSotraFuture;
    await supabaseTask;

    debugPrint('🧭 lignesActives=${_lignesActives.length}');

    final arretsSupabase = lignesSotra.map((l) => <String, dynamic>{
      'latitude': l['lat_depart'] ?? l['latitude'],
      'longitude': l['lon_depart'] ?? l['longitude'],
      'nom': '${l['nom']} — ${l['terminus_depart']}',
      'ligne': l['nom'],
      'ligneId': l['id']?.toString() ?? '',
      'prix': l['prix'] ?? 200,
    }).toList();

    // Attendre que le style MapLibre soit prêt avant de pousser les gares
    await _styleReadyCompleter.future;
    if (!mounted) return;

    if (_mapController != null) {
      ClusterService.mettreAJourCamera(CameraPosition(target: center, zoom: 14));
    }
    ClusterService.initialiser(
      onItemsUpdated: _onClusterItemsUpdated,
      lignes: _lignesActives,
      arretsSupabase: arretsSupabase,
    );
    _chargerVehiculesLive();
    _vehiculeTimer?.cancel();
    _vehiculeTimer = Timer.periodic(
        const Duration(seconds: 30), (_) => _chargerVehiculesLive());
  }

  Future<void> _fetchPosition() async {
    try {
      final position = await LocationService.getCurrentPosition();
      if (!mounted) return;
      final etaitNull = _currentPosition == null;
      setState(() { _currentPosition = position; _errorMessage = null; });
      _mapController?.moveCamera(CameraUpdate.newLatLngZoom(
          LatLng(position.latitude, position.longitude), 14));
      _updateUserMarker();
      _startPositionStream();
      if (etaitNull && _garesLayer != null) {
        ClusterService.mettreAJourCamera(CameraPosition(
            target: LatLng(position.latitude, position.longitude), zoom: 14));
      }
    } catch (e) {
      debugPrint('⚠️ Position indisponible: $e');
      if (mounted) {
        setState(() => _errorMessage =
            'Position GPS indisponible. Ouvre les paramètres pour autoriser la localisation.');
      }
    }
  }

  void _startPositionStream() {
    if (_positionStreamStarted || _currentPosition == null) return;
    _positionStreamStarted = true;
    _positionStreamSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best, distanceFilter: 50),
    ).listen((pos) {
      if (!mounted) return;
      final now = DateTime.now();
if (_lastPositionUpdate != null &&
           now.difference(_lastPositionUpdate!) < _positionThrottle) {
         return;
       }
      _lastPositionUpdate = now;
      _currentPosition = pos;
      _updateUserMarker();
      if (_followUser && _mapController != null) {
        _mapController!.animateCamera(CameraUpdate.newLatLngZoom(
            LatLng(pos.latitude, pos.longitude), 16));
      }
    });
  }

  // ── Markers ─────────────────────────────────────────────────────

  /// Reçoit la liste visible des gares (déjà dédoublonnée) et la pousse dans
  /// la source GeoJSON en une seule opération.
  void _onClusterItemsUpdated(List<ArretClusterItem> items) {
    if (!mounted || !_styleLoaded) return;
    final layer = _garesLayer;
    if (layer == null) return;
    layer.update(items);
  }

  Future<void> _updateUserMarker() async {
    if (!_styleLoaded || _annotationManager == null) return;
    const userId = 'user_position';
    await _annotationManager?.removeMarker(userId);
    final pos = _currentPosition != null
        ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
        : (_departurePosition == null ? _origineParDefaut : null);
    if (pos != null) {
      await _annotationManager?.addMarker(
        id: userId,
        position: pos,
        imageName: 'user_position_marker',
        size: 0.85,
      );
    }
  }

  Future<void> _addDepartureMarker(LatLng position) async {
    if (!_styleLoaded || _annotationManager == null) return;
    await _annotationManager?.removeMarker('departure_custom');
    await _annotationManager?.addMarker(
      id: 'departure_custom',
      position: position,
      imageName: 'pin_depart',
      size: 0.9,
      anchor: 'bottom',
    );
  }

  // ── Arrêts signalés ─────────────────────────────────────────────

  Future<void> _chargerArretsSignales() async {
    if (_currentPosition == null) return;
    final arrets = await CrowdsourcingService.getArretsProches(
        lat: _currentPosition!.latitude, lon: _currentPosition!.longitude);
    _arretsSignales = arrets;
    await _ajouterMarqueursSignales();
  }

  Future<void> _ajouterMarqueursSignales() async {
    final layer = _garesLayer;
    if (!_styleLoaded || layer == null) return;
    await layer.updateArretsSignales(_arretsSignales);
  }

  // ── Signalement ─────────────────────────────────────────────────

  void _ouvrirSignalerArret({required SignalerArretMode mode}) {
    if (_currentPosition == null) return;
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SignalerArretWidget(
        latitude: _currentPosition!.latitude,
        longitude: _currentPosition!.longitude,
        isNight: _isNight,
        onSuccess: _chargerArretsSignales,
        mode: mode,
      ),
    );
  }

  void _ouvrirSignalerProbleme() =>
      _ouvrirSignalerArret(mode: SignalerArretMode.probleme);
  void _ouvrirAjouterArret() =>
      _ouvrirSignalerArret(mode: SignalerArretMode.ajout);

  // ── Départ personnalisé ─────────────────────────────────────────

  void _setDeparturePosition(LatLng position, {String? label}) {
    setState(() {
      _departurePosition = position;
      _departureLabel = label ?? 'Départ personnalisé';
      _selectingDepartureMode = false;
    });
    _updateUserMarker();
    _addDepartureMarker(position);
    _mapController?.animateCamera(CameraUpdate.newLatLngZoom(position, 15));
  }

  void _clearDeparturePosition() {
    setState(() {
      _departurePosition = null;
      _departureLabel = null;
      _selectingDepartureMode = false;
    });
    _annotationManager?.removeMarker('departure_custom');
    _updateUserMarker();
  }

  void _toggleDepartureSelectionMode() {
    if (_selectingDepartureMode) {
      setState(() => _selectingDepartureMode = false);
    } else {
      setState(() => _selectingDepartureMode = true);
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Appuie long sur la carte pour choisir le point de départ'),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  // ── Routing ─────────────────────────────────────────────────────

  Future<void> _onDestinationSubmitted(
      String nom, double destLat, double destLon) async {
    _bottomPanelKey.currentState?.closeSearch();
    setState(() => _isSearching = true);

    List<Trajet> trajets = const [];
    final originLat = _originPosition.latitude;
    final originLon = _originPosition.longitude;

    try {
      await Future.microtask(() {});

      final lignes = _lignesActives.isNotEmpty ? _lignesActives : lignesMock;

      trajets = RoutingService.calculerTrajets(
        userLat: originLat,
        userLon: originLon,
        destLat: destLat,
        destLon: destLon,
        lignes: lignes,
        heure: DateTime.now().hour,
        conditions: _conditions,
      );

      if (trajets.isNotEmpty && _mapController != null) {
        try {
          await _mapController!
              .animateCamera(
                CameraUpdate.newLatLngBounds(
                  _calculerBounds(
                    userLat: originLat,
                    userLon: originLon,
                    destLat: destLat,
                    destLon: destLon,
                  ),
                  left: 80,
                  top: 80,
                  right: 80,
                  bottom: 80,
                ),
              )
              .timeout(const Duration(milliseconds: 800));
        } catch (e) {
          debugPrint('⚠️ animateCamera ignoré avant résultats: $e');
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }

    if (!mounted) return;
    Navigator.push(context, PageRouteBuilder(
      pageBuilder: (_, animation, __) => ResultsScreen(
        trajets: trajets, destination: nom,
        destLat: destLat, destLon: destLon,
        userLat: originLat, userLon: originLon,
        conditions: _conditions,
      ),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1), end: Offset.zero,
        ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 500),
    ));
  }

  LatLngBounds _calculerBounds({
    required double userLat, required double userLon,
    required double destLat, required double destLon,
  }) {
    return LatLngBounds(
      southwest: LatLng(
        userLat < destLat ? userLat - 0.005 : destLat - 0.005,
        userLon < destLon ? userLon - 0.005 : destLon - 0.005,
      ),
      northeast: LatLng(
        userLat > destLat ? userLat + 0.005 : destLat + 0.005,
        userLon > destLon ? userLon + 0.005 : destLon + 0.005,
      ),
    );
  }

  // ── Actions navbar ───────────────────────────────────────────────

  void _onNavTap(_NavTab tab) {
    if (tab == _NavTab.qr) { _onQrTap(); return; }
    if (tab == _NavTab.lignes) { _showLignesSheet(); return; }
    if (tab == _NavTab.profil) { _showProfil(); return; }
    if (tab == _NavTab.itineraires) {
      HapticFeedback.selectionClick();
      _bottomPanelKey.currentState?.activateSearch();
      setState(() => _currentTab = _NavTab.accueil);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _currentTab = tab);
  }

  void _onQrTap() {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _QrBottomSheet(isNight: _isNight),
    );
  }

  void _showLignesSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _LignesBottomSheet(lignes: _lignesActives, isNight: _isNight),
    );
  }

  void _showProfil() {
    HapticFeedback.selectionClick();
    Navigator.push(context, PageRouteBuilder(
      pageBuilder: (_, animation, __) => const PassagerProfileScreen(),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
        child: child,
      ),
      transitionDuration: const Duration(milliseconds: 350),
    ));
  }

  // ── BUILD ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final topPad = padding.top;
    final bottomPad = padding.bottom;

    return Scaffold(
      body: Stack(
        children: [
          // ── Carte plein écran ──
          Positioned.fill(
            child: HomeMapView(
              initialCameraPosition: _defaultPosition,
              styleString: _mapStyleString ?? MapConfig.styleUrlHybrid,
              onMapCreated: (controller) {
                _mapController = controller;
                _annotationManager = MapAnnotationManager(controller);
                _mapReady = true;
                _tryHideLoading();
              },
              onStyleLoaded: _onStyleLoaded,
              onCameraMove: (position) {
                _cameraDebounce?.cancel();
                ClusterService.mettreAJourCamera(position);
              },
              onCameraIdle: () {
                _cameraDebounce?.cancel();
                _cameraDebounce = Timer(const Duration(milliseconds: 300), () {
                  ClusterService.onCameraIdle();
                });
              },
              onMapClick: _onMapTap,
              onMapLongClick: _selectingDepartureMode
                  ? (point, position) => _setDeparturePosition(position)
                  : null,
            ),
          ),

          // ── Gradient haut (ne capte pas les interactions) ──
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 200,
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

          // ── Header ──
          Positioned(
            top: topPad + 12,
            left: 16,
            right: 16,
            child: Listener(
              behavior: HitTestBehavior.deferToChild,
              onPointerDown: (_) => _markUiOverlayInteraction(),
              onPointerUp: (_) => _markUiOverlayInteraction(),
              child: ValueListenableBuilder<bool>(
                valueListenable: OfflineCacheService.instance.offline,
                builder: (context, isOffline, _) => HomeHeader(
                  ambienceMode: _ambienceMode,
                  resolvedAmbience: _resolvedAmbience,
                  isNight: _isNight,
                  isLoading: _isLoading,
                  isOffline: isOffline,
                  lastSync: OfflineCacheService.instance.lastSync.value,
                  liveVehicleCount: _liveVehicleCount,
                  graphicsQuality: _graphicsQuality,
                  onAmbienceModeChanged: _setAmbienceMode,
                ),
              ),
            ),
          ),

          // ── Contrôles carte ──
          Positioned(
            top: 200,
            right: 16,
            child: IgnorePointer(
              ignoring: _rechercheActive,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity: _rechercheActive ? 0.0 : 1.0,
                child: Listener(
                  behavior: HitTestBehavior.deferToChild,
                  onPointerDown: (_) => _markUiOverlayInteraction(),
                  onPointerUp: (_) => _markUiOverlayInteraction(),
                  child: HomeMapControls(
                    isNight: _isNight,
                    followUser: _followUser,
                    onToggleFollow: _toggleFollow,
                    hasCustomDeparture: _hasCustomDeparture,
                    selectingDepartureMode: _selectingDepartureMode,
                    onToggleDepartureMode: _toggleDepartureSelectionMode,
                    onResetDeparture:
                        _hasCustomDeparture ? _clearDeparturePosition : null,
                    is3DMode: _is3DMode,
                    onToggle3D: _toggle3D,
                  ),
                ),
              ),
            ),
          ),

          // ── Bannières départ / erreur GPS (placées en haut pour ne jamais
          //    entrer en conflit avec le bottom panel) ──
          if (_selectingDepartureMode)
            HomeDepartureSelectionOverlay(
              isNight: _isNight,
              onCancel: _toggleDepartureSelectionMode,
            ),
          if (!_rechercheActive && _hasCustomDeparture && _departureLabel != null)
            HomeDepartureBanner(
              departureLabel: _departureLabel!,
              onReset: _clearDeparturePosition,
              isNight: _isNight,
            ),
          if (!_rechercheActive && !_hasCustomDeparture && _errorMessage != null)
            Positioned(
              top: topPad + 74,
              left: 16,
              right: 16,
              child: HomeErrorBanner(
                message: _errorMessage!,
                onSettings: () => LocationService.openAppSettings(),
                onDismiss: () => setState(() => _errorMessage = null),
              ),
            ),

          // ── Voile de fond en mode recherche : un tap hors panneau ferme
          //    proprement la recherche au lieu de cliquer la carte dessous. ──
          if (_rechercheActive)
            Positioned.fill(
              child: GestureDetector(
                key: const ValueKey('home-search-scrim'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _bottomPanelKey.currentState?.closeSearch(),
                child: const ColoredBox(color: Color(0x4D000000)),
              ),
            ),

          // ── Bottom panel DraggableScrollableSheet ──
          // Au repos, le panneau s'arrête juste au-dessus de la barre de
          // navigation (64 px + zone sûre) pour qu'aucun bouton ne passe
          // dessous ; en mode recherche, la barre se masque et le panneau
          // descend jusqu'en bas de l'écran.
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            top: 0,
            left: 0,
            right: 0,
            bottom: _rechercheActive ? 0 : 64 + bottomPad,
            child: Listener(
              behavior: HitTestBehavior.deferToChild,
              onPointerDown: (_) => _markUiOverlayInteraction(),
              onPointerUp: (_) => _markUiOverlayInteraction(),
              child: HomeBottomPanel(
                key: _bottomPanelKey,
                isNight: _isNight,
                canSearch: _canSearch,
                hasCurrentPosition: _currentPosition != null,
                hasCustomDeparture: _hasCustomDeparture,
                departureLabel: _departureLabel,
                onReportProblem: _ouvrirSignalerProbleme,
                onAddStop: _ouvrirAjouterArret,
                onDestinationSelected: (nom, lat, lon) {
                  setState(() {
                    _destNom = nom;
                    _destLat = lat;
                    _destLon = lon;
                  });
                  _onDestinationSubmitted(nom, lat, lon);
                },
                onGo: _canSearch
                    ? () => _onDestinationSubmitted(_destNom!, _destLat!, _destLon!)
                    : null,
                onToggleDepartureMode: _toggleDepartureSelectionMode,
                onResetDeparture: _clearDeparturePosition,
                onSearchActiveChanged: (active) {
                  if (_rechercheActive != active) {
                    setState(() => _rechercheActive = active);
                  }
                },
              ),
            ),
          ),

          // ── Bottom Navigation Bar ──
          // Masquée pendant la recherche : la liste de résultats occupe le
          // bas de l'écran et ne doit pas être recouverte par la barre.
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            bottom: _rechercheActive ? -120 : 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: _rechercheActive,
              child: Listener(
                behavior: HitTestBehavior.deferToChild,
                onPointerDown: (_) => _markUiOverlayInteraction(),
                onPointerUp: (_) => _markUiOverlayInteraction(),
                child: _TransitNavBar(
                  currentTab: _currentTab,
                  isNight: _isNight,
                  onTap: _onNavTap,
                ),
              ),
            ),
          ),

          // ── Overlays bloquants au premier plan ──
          if (_isSearching) const HomeSearchingOverlay(),
          if (_isLoading) const HomeLoadingOverlay(),
        ],
      ),
    );
  }

  // ── Véhicules live ───────────────────────────────────────────────

  Future<void> _chargerVehiculesLive() async {
    if (!_styleLoaded || _annotationManager == null || _isLoadingVehicles) return;
    _isLoadingVehicles = true;
    try {
      final vehicles = await SupabaseService.getVehiculesLive();
      if (!mounted || !_styleLoaded || _annotationManager == null) return;

      final snapshots = <LiveVehicleSnapshot>[];
      final seenIds = <String>{};

      for (final v in vehicles) {
        final lat = double.tryParse(v['latitude']?.toString() ?? '');
        final lon = double.tryParse(v['longitude']?.toString() ?? '');
        if (lat == null || lon == null || (lat == 0.0 && lon == 0.0)) continue;
        if (!lat.isFinite || !lon.isFinite) continue;

        final id = v['id']?.toString() ??
            v['chauffeur_id']?.toString() ??
            '$lat:$lon';
        if (!seenIds.add(id)) continue;

        final pos = LatLng(lat, lon);
        final ligneRaw = v['lignes'];
        final chauffeurRaw = v['chauffeurs'];
        final rawMode = (ligneRaw is Map ? ligneRaw['type']?.toString() : null) ??
            (chauffeurRaw is Map ? chauffeurRaw['type_vehicule']?.toString() : null);

        var bearing = MapAnnotationManager.parseHeadingDegrees(v['heading']);
        if (bearing == null) {
          final prevPos = _vehiculeLastPos[id];
          if (prevPos != null &&
              MapAnnotationManager.distanceMeters(prevPos, pos) >= 8.0) {
            bearing = MapAnnotationManager.computeBearingDegrees(prevPos, pos);
          } else {
            bearing = _vehiculeLastBearing[id] ?? 0.0;
          }
        }
        _vehiculeLastPos[id] = pos;
        _vehiculeLastBearing[id] = bearing;

        snapshots.add(
          LiveVehicleSnapshot(
            id: id,
            position: pos,
            bearing: bearing,
            mode: rawMode,
          ),
        );
      }

      // Nettoie les positions mémorisées des véhicules disparus.
      _vehiculeLastPos.removeWhere((id, _) => !seenIds.contains(id));
      _vehiculeLastBearing.removeWhere((id, _) => !seenIds.contains(id));

      final count = await _annotationManager!.syncLiveVehicles(snapshots);
      if (mounted && count != _liveVehicleCount) {
        setState(() => _liveVehicleCount = count);
      }
    } catch (e) {
      debugPrint('Erreur chargement vehicules live: $e');
    } finally {
      _isLoadingVehicles = false;
    }
  }

  // ── Zoom & Follow ────────────────────────────────────────────────

  void _toggleFollow() {
    HapticFeedback.lightImpact();
    setState(() => _followUser = !_followUser);
    if (_followUser && _currentPosition != null && _mapController != null) {
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(_currentPosition!.latitude, _currentPosition!.longitude), 16));
    }
  }

  void _toggle3D() async {
    final enable3D = !_is3DMode;
    final controller = _mapController;
    HapticFeedback.selectionClick();
    setState(() => _is3DMode = enable3D);

    // Les bâtiments 3D sont déjà chargés dans le style Explorer : on anime
    // uniquement la caméra pour éviter le rechargement complet (flash blanc).
    final camera = await controller?.queryCameraPosition();
    if (camera == null || !mounted) return;
    await controller?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: camera.target,
          zoom: enable3D && camera.zoom < 15.2 ? 15.2 : camera.zoom,
          tilt: enable3D ? 55 : 0,
          bearing: enable3D ? 20 : 0,
        ),
      ),
    );
  }

  // ── Tap carte / gare ──────────────────────────────────────────────

  Future<void> _onMapTap(Point<double> point, LatLng coordinates) async {
    if (_shouldIgnoreMapTap) return;

    if (_selectingDepartureMode) {
      _setDeparturePosition(coordinates);
      return;
    }

    final layer = _garesLayer;
    if (layer == null) return;

    final item = await layer.hitTest(point);
    if (item == null || !mounted || _shouldIgnoreMapTap) return;
    HapticFeedback.lightImpact();
    _showGareBottomSheet(item);
  }

  void _showGareBottomSheet(ArretClusterItem item) {
    final color = switch (item.type) {
      TransportType.woroWoro => const Color(0xFFFF6B2B),
      TransportType.gbaka    => const Color(0xFF00C896),
      TransportType.sotra    => const Color(0xFF2196F3),
      TransportType.yango    => const Color(0xFF607D8B),
    };
    final icon = switch (item.type) {
      TransportType.sotra    => Icons.directions_bus_rounded,
      TransportType.woroWoro => Icons.local_taxi_rounded,
      TransportType.gbaka    => Icons.airport_shuttle_rounded,
      TransportType.yango    => Icons.commute_rounded,
    };

    final routes = LinePreviewService.regrouperRoutesPourGare(
      latitude: item.location.latitude,
      longitude: item.location.longitude,
      ligneIds: item.ligneIds,
      toutesLesLignes: _lignesActives,
    );
    final auMoinsUnTrace = routes.any((r) => r.aTraceExploitable);
    final raisonDesactive = auMoinsUnTrace
        ? null
        : (routes.isNotEmpty
              ? (routes.first.raisonIndisponible ??
                    'Tracé détaillé non disponible pour cet arrêt.')
              : 'Tracé détaillé non disponible pour cet arrêt.');

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: _isNight ? const Color(0xFF1A1A1A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: EdgeInsets.fromLTRB(
          24, 16, 24,
          MediaQuery.of(context).padding.bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Container(
              width: 36, height: 4,
              decoration: BoxDecoration(
                color: _isNight ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            )),
            const SizedBox(height: 20),
            Row(children: [
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.nom,
                    style: TextStyle(
                      color: _isNight ? Colors.white : const Color(0xFF0A0A0A),
                      fontSize: 16, fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (item.ligneNom.isNotEmpty)
                    Text(item.ligneNom,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color, fontSize: 12, fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (routes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      LinePreviewService.libelleNombreLignes(routes.length),
                      style: TextStyle(
                        color: _isNight ? Colors.white60 : const Color(0xFF667085),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              )),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${item.prix} FCFA',
                  style: TextStyle(
                    color: color, fontWeight: FontWeight.w700, fontSize: 13,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      _onDestinationSubmitted(
                        item.nom,
                        item.location.latitude,
                        item.location.longitude,
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [color, color.withValues(alpha: 0.75)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [BoxShadow(
                          color: color.withValues(alpha: 0.30),
                          blurRadius: 14, offset: const Offset(0, 5),
                        )],
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.navigation_rounded, color: Colors.white, size: 18),
                          SizedBox(width: 6),
                          Text('Aller ici',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700, fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: auMoinsUnTrace
                        ? () {
                            Navigator.pop(context);
                            _ouvrirVoirLeTrajetDepuisGare(item, routes);
                          }
                        : null,
                    icon: const Icon(Icons.route_rounded, size: 18),
                    label: const Text(
                      'Voir le trajet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: color,
                      disabledForegroundColor:
                          _isNight ? Colors.white38 : Colors.black38,
                      side: BorderSide(
                        color: auMoinsUnTrace
                            ? color.withValues(alpha: 0.65)
                            : (_isNight ? Colors.white12 : Colors.black12),
                        width: 1.4,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 15,
                        horizontal: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (raisonDesactive != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: _isNight
                        ? const Color(0xFFFFB74D)
                        : const Color(0xFFB54708),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      raisonDesactive,
                      style: TextStyle(
                        color: _isNight
                            ? const Color(0xFFFFB74D)
                            : const Color(0xFFB54708),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _ouvrirVoirLeTrajetDepuisGare(
    ArretClusterItem item,
    List<RouteDirectionGroup> routes,
  ) {
    if (!mounted || routes.isEmpty) return;
    if (routes.length == 1) {
      _ouvrirApercuLigneV2(routes.first);
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => GareRoutePickerSheet(
        gareNom: item.nom,
        routes: routes,
        isNight: _isNight,
        onRouteSelected: (group) {
          Navigator.pop(context);
          _ouvrirApercuLigneV2(group);
        },
      ),
    );
  }

  void _ouvrirApercuLigneV2(RouteDirectionGroup group) {
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => LinePreviewV2Sheet(
        group: group,
        toutesLesLignes: _lignesActives,
        isNight: _isNight,
      ),
    );
  }

  // ── Lifecycle ────────────────────────────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && _currentPosition == null && mounted) {
      _fetchPosition();
    }
  }

  @override
  void dispose() {
    SettingsService.ambienceModeNotifier.removeListener(_onAmbienceSettingChanged);
    SettingsService.graphicsQualityNotifier.removeListener(
      _onGraphicsQualityChanged,
    );
    WidgetsBinding.instance.removeObserver(this);
    _ambienceTimer?.cancel();
    _cameraDebounce?.cancel();
    _vehiculeTimer?.cancel();
    _loadingTimeout?.cancel();
    _positionStreamSub?.cancel();
    _mapController?.dispose();
    super.dispose();
  }
}

// ─────────────────────────────────────────────────────────────────
// Bottom Navigation Bar
// ─────────────────────────────────────────────────────────────────

class _TransitNavBar extends StatelessWidget {
  const _TransitNavBar({
    required this.currentTab,
    required this.isNight,
    required this.onTap,
  });
  final _NavTab currentTab;
  final bool isNight;
  final void Function(_NavTab) onTap;
  static const _orange = Color(0xFFFF6B2B);

  @override
  Widget build(BuildContext context) {
    final bg = isNight ? const Color(0xFF111111) : Colors.white;
    final inactive = isNight ? Colors.white38 : const Color(0xFFAAAAAA);
    return Container(
      decoration: BoxDecoration(
        color: bg,
        boxShadow: [BoxShadow(
          color: isNight ? Colors.black54 : Colors.black12,
          blurRadius: 20,
          offset: const Offset(0, -4),
        )],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              _NavItem(icon: Icons.home_outlined, iconActive: Icons.home_rounded, label: 'Accueil', active: currentTab == _NavTab.accueil, activeColor: _orange, inactiveColor: inactive, onTap: () => onTap(_NavTab.accueil)),
              _NavItem(icon: Icons.search_rounded, label: 'Itinéraires', active: currentTab == _NavTab.itineraires, activeColor: _orange, inactiveColor: inactive, onTap: () => onTap(_NavTab.itineraires)),
              Expanded(
                child: Center(
                  child: GestureDetector(
                    onTap: () => onTap(_NavTab.qr),
                    child: Container(
                      width: 56, height: 56,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFFFF6B2B), Color(0xFFFF8C55)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Color.fromRGBO(255, 107, 43, 0.45), blurRadius: 16, offset: Offset(0, 4))],
                      ),
                      child: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 26),
                    ),
                  ),
                ),
              ),
              _NavItem(icon: Icons.directions_bus_outlined, iconActive: Icons.directions_bus_rounded, label: 'Lignes', active: currentTab == _NavTab.lignes, activeColor: _orange, inactiveColor: inactive, onTap: () => onTap(_NavTab.lignes)),
              _NavItem(icon: Icons.person_outline_rounded, iconActive: Icons.person_rounded, label: 'Profil', active: currentTab == _NavTab.profil, activeColor: _orange, inactiveColor: inactive, onTap: () => onTap(_NavTab.profil)),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
    this.iconActive,
  });
  final IconData icon;
  final IconData? iconActive;
  final String label;
  final bool active;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : inactiveColor;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () { HapticFeedback.selectionClick(); onTap(); },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(active ? (iconActive ?? icon) : icon, key: ValueKey(active), color: color, size: 24),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(color: color, fontSize: 10, fontWeight: active ? FontWeight.w700 : FontWeight.w400),
              child: Text(label),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: active ? 16 : 0, height: 3,
              decoration: BoxDecoration(color: activeColor, borderRadius: BorderRadius.circular(2)),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// QR Bottom Sheet
// ─────────────────────────────────────────────────────────────────

class _QrBottomSheet extends StatelessWidget {
  const _QrBottomSheet({required this.isNight});
  final bool isNight;

  @override
  Widget build(BuildContext context) {
    final bg = isNight ? const Color(0xFF1A1A1A) : Colors.white;
    final text = isNight ? Colors.white : const Color(0xFF0A0A0A);
    final sub = isNight ? Colors.white54 : Colors.grey.shade600;
    return Container(
      decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
      padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(context).padding.bottom + 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: isNight ? Colors.white24 : Colors.black12, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 20),
          Container(
            width: 72, height: 72,
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF6B2B), Color(0xFFFF8C55)]), shape: BoxShape.circle),
            child: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 34),
          ),
          const SizedBox(height: 16),
          Text('Scanner un arrêt', style: TextStyle(color: text, fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('Scanne le QR code d\'un arrêt pour voir les prochains passages et les lignes disponibles.',
              textAlign: TextAlign.center, style: TextStyle(color: sub, fontSize: 13, height: 1.5)),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: () {
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Scanner QR — bientôt disponible')));
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFFF6B2B), Color(0xFFFF8C55)]),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BoxShadow(color: Color.fromRGBO(255, 107, 43, 0.4), blurRadius: 16, offset: Offset(0, 4))],
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.camera_alt_outlined, color: Colors.white, size: 20),
                  SizedBox(width: 10),
                  Text('Ouvrir le scanner', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// Lignes Bottom Sheet
// ─────────────────────────────────────────────────────────────────

class _LignesBottomSheet extends StatefulWidget {
  const _LignesBottomSheet({required this.lignes, required this.isNight});
  final List<Ligne> lignes;
  final bool isNight;
  @override
  State<_LignesBottomSheet> createState() => _LignesBottomSheetState();
}

class _LignesBottomSheetState extends State<_LignesBottomSheet> {
  TransportType? _filtre;

  Color _colorForType(TransportType? type) => switch (type) {
    TransportType.sotra    => const Color(0xFF2196F3),
    TransportType.gbaka    => const Color(0xFF9C27B0),
    TransportType.woroWoro => const Color(0xFFFF6B2B),
    _                      => const Color(0xFFFF6B2B),
  };

  static const _types = [
    (null,                  'Toutes',    Color(0xFFFF6B2B)),
    (TransportType.sotra,   'SOTRA',     Color(0xFF2196F3)),
    (TransportType.gbaka,   'Gbaka',     Color(0xFF9C27B0)),
    (TransportType.woroWoro,'Woro woro', Color(0xFFFF6B2B)),
  ];

  @override
  Widget build(BuildContext context) {
    final bg   = widget.isNight ? const Color(0xFF1A1A1A) : Colors.white;
    final text = widget.isNight ? Colors.white : const Color(0xFF0A0A0A);
    final sub  = widget.isNight ? Colors.white54 : Colors.grey.shade600;
    final card = widget.isNight ? const Color(0xFF252525) : const Color(0xFFF8F8F8);
    final lignesFiltrees = _filtre == null
        ? widget.lignes
        : widget.lignes.where((l) => l.type == _filtre).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.6, minChildSize: 0.4, maxChildSize: 0.92,
      snap: true, snapSizes: const [0.4, 0.6, 0.92],
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Column(
                  children: [
                    Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: widget.isNight ? Colors.white24 : Colors.black12, borderRadius: BorderRadius.circular(2)))),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text('Lignes disponibles', style: TextStyle(color: text, fontSize: 18, fontWeight: FontWeight.w800)),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: const Color(0xFFFF6B2B).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                          child: Text('${lignesFiltrees.length}', style: const TextStyle(color: Color(0xFFFF6B2B), fontWeight: FontWeight.w700, fontSize: 13)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 32,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: _types.map((t) {
                          final (type, label, color) = t;
                          final active = _filtre == type;
                          return GestureDetector(
                            onTap: () => setState(() => _filtre = type),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              margin: const EdgeInsets.only(right: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: active ? color.withValues(alpha: 0.15) : card,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: active ? color : Colors.transparent, width: 1.5),
                              ),
                              child: Center(child: Text(label, style: TextStyle(color: active ? color : sub, fontSize: 12, fontWeight: active ? FontWeight.w700 : FontWeight.w500))),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
              Expanded(
                child: lignesFiltrees.isEmpty
                    ? Center(child: Text('Aucune ligne', style: TextStyle(color: sub)))
                    : ListView.builder(
                        controller: scrollController,
                        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).padding.bottom + 16),
                        itemCount: lignesFiltrees.length,
                        itemBuilder: (context, i) {
                          final l = lignesFiltrees[i];
                          final color = _colorForType(l.type);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(12)),
                            child: Row(
                              children: [
                                Container(
                                  width: 36, height: 36,
                                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                                  child: Icon(
                                    l.type == TransportType.sotra ? Icons.directions_bus
                                        : l.type == TransportType.woroWoro ? Icons.local_taxi
                                        : Icons.airport_shuttle,
                                    color: color, size: 18,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(l.nom, style: TextStyle(color: text, fontSize: 13, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 2),
                                      Text('${l.terminusDepart.nom} → ${l.terminusArrivee.nom}', style: TextStyle(color: sub, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
                                    ],
                                  ),
                                ),
                                Text('${l.prix} FCFA', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
