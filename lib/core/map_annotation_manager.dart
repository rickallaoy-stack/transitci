import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'theme/explorer_theme.dart';

/// Signature d'une fonction construisant la silhouette géométrique d'un badge.
typedef BadgeShapeBuilder = Path Function(Offset center, double radius);

/// Signature d'une fonction dessinant le pictogramme interne d'un badge au Canvas.
typedef BadgeIconPainter = void Function(
  Canvas canvas,
  Offset center,
  double radius,
  Color foreground,
  Color background,
);

/// Entrée de la table de configuration des badges par mode de transport.
///
/// Ajouter un nouveau mode de transport (ou activer un mode prévu comme
/// `metro` / `bateau_bus`) consiste uniquement à renseigner ou activer
/// son entrée dans [MapAnnotationManager.transportModeBadges] : le chargement
/// des sprites, le fallback neutre et le hit-test s'adaptent automatiquement.
class TransportModeBadgeConfig {
  const TransportModeBadgeConfig({
    required this.key,
    required this.label,
    required this.color,
    required this.buildShape,
    this.iconColor = Colors.white,
    this.drawIcon,
    this.active = true,
    this.planned = false,
    this.aliases = const [],
  });

  /// Clé libre transmise dans le GeoJSON (ex. `sotra`, `gbaka`, `woroWoro`).
  final String key;

  /// Libellé lisible (debug / légende).
  final String label;

  /// Couleur officielle du mode (invariable selon l'ambiance jour/crépuscule/nuit).
  final Color color;

  /// Couleur du pictogramme interne.
  final Color iconColor;

  /// Silhouette géométrique extérieure (reconnaissable sans couleur ni lecture).
  final BadgeShapeBuilder buildShape;

  /// Dessin Canvas du pictogramme (null pour un mode prévu mais inactif).
  final BadgeIconPainter? drawIcon;

  /// Vrai si le mode est actif sur la carte ; sinon il retombe sur le badge neutre.
  final bool active;

  /// Vrai si le mode est prévu dans la feuille de route (ex. métro, bateau-bus).
  final bool planned;

  /// Alias acceptés lors de la résolution (ex. `woro_woro` en base Supabase).
  final List<String> aliases;

  bool get isRenderable => active && drawIcon != null;
}

/// Statut spécial d'un arrêt hors mode de transport (signalement communautaire).
enum CommunityBadgeStatus { verified, pending }

/// Statistiques mesurées lors de l'enregistrement des sprites de badges.
class GareBadgeRegistrationStats {
  const GareBadgeRegistrationStats({
    required this.imageCount,
    required this.elapsedMs,
    required this.pixelRatio,
  });

  final int imageCount;
  final int elapsedMs;
  final int pixelRatio;
}

class MapAnnotationManager {
  MapAnnotationManager(this.controller);

  static final Map<String, Uint8List> _spriteCache = <String, Uint8List>{};

  final MapLibreMapController controller;
  final Map<String, Symbol> _symbols = {};
  final Map<String, Line> _lines = {};

  Future<void> addImage(String name, Uint8List bytes, {bool sdf = false}) async {
    await controller.addImage(name, bytes, sdf);
  }

  static String _spriteCacheKey(String prefix, Object value, int size) =>
      '$prefix:${value.hashCode}:$size';

  static Future<Uint8List> _cachedSprite(
    String prefix,
    Object value,
    int size,
    Future<Uint8List> Function() generator,
  ) async {
    final key = _spriteCacheKey(prefix, value, size);
    final cached = _spriteCache[key];
    if (cached != null) return cached;
    final generated = await generator();
    _spriteCache[key] = generated;
    return generated;
  }

  Future<void> addColoredCircleImage(String name, Color color, int size) async {
    final bytes = await _cachedSprite(
      'circle',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final paint = Paint()..color = color;
        canvas.drawCircle(Offset(size / 2, size / 2), size * 0.4, paint);
        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addStationArenaImage(String name, Color color, {int size = 96}) async {
    final bytes = await _cachedSprite(
      'arena',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);

        // Halo, anneaux et socle donnent à chaque gare une silhouette de repère de jeu.
        canvas.drawCircle(center, size * .47,
            Paint()..color = color.withValues(alpha: .16));
        canvas.drawCircle(center, size * .39,
            Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = size * .045);
        canvas.drawCircle(center, size * .31,
            Paint()..color = const Color(0xFF17212B)..style = PaintingStyle.fill);
        canvas.drawCircle(center, size * .285,
            Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = size * .025);

        final pedestal = Path()
          ..moveTo(size * .27, size * .68)
          ..lineTo(size * .73, size * .68)
          ..lineTo(size * .64, size * .82)
          ..lineTo(size * .36, size * .82)
          ..close();
        canvas.drawPath(pedestal, Paint()..color = color);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(size / 2, size * .82), width: size * .38, height: size * .09),
          Paint()..color = color.withValues(alpha: .8),
        );
        canvas.drawCircle(center, size * .105, Paint()..color = color);
        canvas.drawCircle(center, size * .055, Paint()..color = Colors.white);

        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  /// Original player marker drawn with Canvas; iconRotate points it to heading.
  Future<void> addExplorerAvatarImage(String name, {int size = 72}) async {
    final bytes = await _cachedSprite(
      'avatar',
      '${name}_$size',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);
        canvas.drawCircle(center.translate(0, size * .035), size * .43,
            Paint()..color = Colors.black.withValues(alpha: .24));
        canvas.drawCircle(center, size * .45,
            Paint()..color = const Color(0x3318AFC0));
        canvas.drawCircle(center, size * .36,
            Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = size * .055);
        canvas.drawCircle(center, size * .30,
            Paint()..color = const Color(0xFF087E8B));
        final headingCone = Path()
          ..moveTo(size * .5, size * .05)
          ..lineTo(size * .68, size * .39)
          ..lineTo(size * .5, size * .34)
          ..lineTo(size * .32, size * .39)
          ..close();
        canvas.drawPath(headingCone, Paint()..color = Colors.white);
        canvas.drawCircle(Offset(size * .5, size * .54), size * .075,
            Paint()..color = Colors.white);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(size * .5, size * .68), width: size * .22, height: size * .19),
            Radius.circular(size * .08),
          ),
          Paint()..color = Colors.white,
        );
        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addNumberImage(String name, int number, Color bg) async {
    const double size = 40;
    final bytes = await _cachedSprite(
      'number',
      '${name}_${number}_${bg.toARGB32()}',
      size.toInt(),
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

        canvas.drawCircle(
          const Offset(size / 2 + 1, size / 2 + 1),
          size * 0.44,
          Paint()..color = Colors.black.withValues(alpha: 0.25),
        );
        canvas.drawCircle(
          const Offset(size / 2, size / 2),
          size * 0.44,
          Paint()..color = bg,
        );
        canvas.drawCircle(
          const Offset(size / 2, size / 2),
          size * 0.30,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );

        final builder = ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: TextAlign.center,
            fontSize: number >= 100 ? 11 : 14,
          ),
        )
          ..pushStyle(ui.TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ))
          ..addText('$number');

        final para = builder.build()
          ..layout(const ui.ParagraphConstraints(width: size));
        canvas.drawParagraph(para, Offset(0, (size - para.height) / 2));

        final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addUserLocationImage(
    String name, {
    Color color = const Color(0xFF00C896),
    int size = 64,
  }) async {
    final bytes = await _cachedSprite(
      'user_loc',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
        );
        final center = Offset(size / 2, size / 2);

        // Halo externe doux
        canvas.drawCircle(
          center,
          size * 0.46,
          Paint()..color = color.withValues(alpha: 0.22),
        );
        // Ombre portée
        canvas.drawCircle(
          center.translate(0, size * 0.03),
          size * 0.30,
          Paint()..color = Colors.black.withValues(alpha: 0.28),
        );
        // Anneau blanc contrastant
        canvas.drawCircle(
          center,
          size * 0.29,
          Paint()..color = Colors.white,
        );
        // Disque central vif
        canvas.drawCircle(
          center,
          size * 0.21,
          Paint()..color = color,
        );
        // Reflet central
        canvas.drawCircle(
          center.translate(-size * 0.04, -size * 0.04),
          size * 0.06,
          Paint()..color = Colors.white.withValues(alpha: 0.55),
        );

        final image = await recorder.endRecording().toImage(size, size);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<void> addPinImage(String name, Color color, {int size = 64}) async {
    final bytes = await _cachedSprite(
      'pin_v2',
      '${name}_${color.toARGB32()}',
      size,
      () async {
        final w = size.toDouble();
        final h = (size * 1.32).roundToDouble();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));

        final cx = w / 2;
        final cy = w * 0.46;
        final r = w * 0.38;
        final tipY = h - 3;

        // Ombre au sol sous la pointe
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, tipY - 1),
            width: w * 0.42,
            height: w * 0.14,
          ),
          Paint()..color = Colors.black.withValues(alpha: 0.28),
        );

        // Silhouette goutte (cercle + pointe jusqu'au bas exact du sprite)
        final pinPath = Path()
          ..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r))
          ..moveTo(cx - r * 0.78, cy + r * 0.56)
          ..quadraticBezierTo(cx - r * 0.22, tipY - r * 0.35, cx, tipY)
          ..quadraticBezierTo(cx + r * 0.22, tipY - r * 0.35, cx + r * 0.78, cy + r * 0.56)
          ..close();

        // Bordure blanche épaisse pour lisibilité jour & nuit
        canvas.drawPath(
          pinPath,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.10
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(pinPath, Paint()..color = color);

        // Pastille intérieure blanche + point central coloré
        canvas.drawCircle(Offset(cx, cy), r * 0.50, Paint()..color = Colors.white);
        canvas.drawCircle(Offset(cx, cy), r * 0.22, Paint()..color = color);

        final image = await recorder.endRecording().toImage(size, h.toInt());
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      },
    );
    await addImage(name, bytes);
  }

  Future<Symbol> addMarker({
    required String id,
    required LatLng position,
    required String imageName,
    double size = 1.0,
    double rotation = 0.0,
    String? anchor,
    bool draggable = false,
  }) async {
    final options = SymbolOptions(
      geometry: position,
      iconImage: imageName,
      iconSize: size,
      iconRotate: rotation,
      iconAnchor: anchor ?? 'center',
      draggable: draggable,
      zIndex: 1,
    );
    final symbol = await controller.addSymbol(options);
    _symbols[id] = symbol;
    return symbol;
  }

  Future<Symbol> addTextMarker({
    required String id,
    required LatLng position,
    required String text,
    double size = 12.0,
    String color = '#000000',
    String? haloColor,
    double? haloWidth,
    Offset? offset,
    String? anchor,
  }) async {
    final options = SymbolOptions(
      geometry: position,
      textField: text,
      textSize: size,
      textColor: color,
      textHaloColor: haloColor,
      textHaloWidth: haloWidth,
      textOffset: offset,
      textAnchor: anchor ?? 'center',
      fontNames: const ['Open Sans Regular'],
      iconImage: '',
      zIndex: 2,
    );
    final symbol = await controller.addSymbol(options);
    _symbols[id] = symbol;
    return symbol;
  }

  Future<Line> addLine({
    required String id,
    required List<LatLng> points,
    String color = '#2196F3',
    double width = 4.0,
    double opacity = 1.0,
    String join = 'round',
  }) async {
    final options = LineOptions(
      geometry: points,
      lineColor: color,
      lineWidth: width,
      lineOpacity: opacity,
      lineBlur: 0,
      lineJoin: join,
    );
    final line = await controller.addLine(options);
    _lines[id] = line;
    return line;
  }

  Future<void> removeMarker(String id) async {
    final symbol = _symbols.remove(id);
    if (symbol != null) {
      await controller.removeSymbol(symbol);
    }
  }

  Future<void> removeLine(String id) async {
    final line = _lines.remove(id);
    if (line != null) {
      await controller.removeLine(line);
    }
  }

  Future<void> clearMarkers() async {
    for (final entry in _symbols.entries.toList()) {
      await controller.removeSymbol(entry.value);
    }
    _symbols.clear();
  }

  /// Réinitialise les caches locaux de symboles après un changement de style
  /// MapLibre, sans appeler `removeSymbol` sur un style déjà remplacé.
  void resetTrackedMarkersAfterStyleReload() {
    _symbols.clear();
  }

  Future<void> clearLines() async {
    for (final entry in _lines.entries.toList()) {
      await controller.removeLine(entry.value);
    }
    _lines.clear();
  }

  Future<void> updateMarkerPosition(String id, LatLng position) async {
    final symbol = _symbols[id];
    if (symbol != null) {
      await controller.removeSymbol(symbol);
      _symbols.remove(id);
      final newOptions = symbol.options.copyWith(
        SymbolOptions(geometry: position),
      );
      final newSymbol = await controller.addSymbol(newOptions);
      _symbols[id] = newSymbol;
    }
  }

  Future<void> updateMarkerPose(
    String id, {
    required LatLng position,
    required double bearing,
  }) async {
    final symbol = _symbols[id];
    if (symbol == null) return;
    await controller.updateSymbol(
      symbol,
      SymbolOptions(geometry: position, iconRotate: bearing),
    );
  }

  Future<void> updateMarkerAppearance(
    String id, {
    String? imageName,
    double? size,
    String? text,
    String? textColor,
    double? textSize,
  }) async {
    final symbol = _symbols[id];
    if (symbol == null) return;
    await controller.updateSymbol(
      symbol,
      SymbolOptions(
        iconImage: imageName,
        iconSize: size,
        textField: text,
        textColor: textColor,
        textSize: textSize,
      ),
    );
  }

  Future<Symbol?> getMarker(String id) async => _symbols[id];

  Future<Line?> getLine(String id) async => _lines[id];

  Future<CameraPosition?> getCameraPosition() async {
    return controller.queryCameraPosition();
  }

  // ── Badges de gares (Canvas haute densité 2x / 3x, Option A) ─────────────

  /// Taille logique (en dp) d'un badge standard et d'un badge terminus.
  static const double standardBadgeLogicalSize = 28.0;
  static const double terminusBadgeLogicalSize = 38.0;

  /// Clés d'images réservées au badge neutre et aux arrêts communautaires.
  static const String neutralBadgeKey = 'neutral';
  static const String communityVerifiedImageId = 'badge_community_verified';
  static const String communityPendingImageId = 'badge_community_pending';

  /// Badge neutre utilisé pour tout mode inconnu ou prévu mais inactif
  /// (y compris `metro`, `bateau_bus` tant qu'inactifs, ou `yango`).
  static const TransportModeBadgeConfig neutralBadgeConfig =
      TransportModeBadgeConfig(
        key: neutralBadgeKey,
        label: 'Mode inconnu',
        color: Color(0xFF64748B),
        buildShape: _circleShapePath,
        drawIcon: _drawUnknownStopIcon,
        active: true,
      );

  /// Table centrale de configuration par mode de transport (clés libres).
  ///
  /// Pour activer ou ajouter un mode ultérieurement, il suffit d'ajouter ou
  /// d'activer son entrée ici avec sa couleur, sa forme et sa fonction de dessin.
  static const Map<String, TransportModeBadgeConfig> transportModeBadges = {
    'sotra': TransportModeBadgeConfig(
      key: 'sotra',
      label: 'SOTRA',
      color: Color(0xFF2196F3),
      buildShape: _roundedSquareShapePath,
      drawIcon: _drawBusIcon,
      active: true,
    ),
    'gbaka': TransportModeBadgeConfig(
      key: 'gbaka',
      label: 'Gbaka',
      color: Color(0xFF00C896),
      buildShape: _hexagonShapePath,
      drawIcon: _drawMinibusIcon,
      active: true,
    ),
    'woroWoro': TransportModeBadgeConfig(
      key: 'woroWoro',
      label: 'Woro-Woro',
      color: Color(0xFFFF6B2B),
      buildShape: _circleShapePath,
      drawIcon: _drawTaxiIcon,
      active: true,
      aliases: ['woro_woro', 'woroworo', 'warren'],
    ),
    // Modes prévus à Abidjan mais inactifs pour l'instant : tant que
    // `active == false`, ils retombent automatiquement sur [neutralBadgeConfig].
    'metro': TransportModeBadgeConfig(
      key: 'metro',
      label: 'Métro d\'Abidjan',
      color: Color(0xFF64748B),
      buildShape: _circleShapePath,
      drawIcon: null,
      active: false,
      planned: true,
    ),
    'bateau_bus': TransportModeBadgeConfig(
      key: 'bateau_bus',
      label: 'Bateau-bus',
      color: Color(0xFF64748B),
      buildShape: _circleShapePath,
      drawIcon: null,
      active: false,
      planned: true,
      aliases: ['bateauBus'],
    ),
  };

  /// Configuration visuelle des arrêts communautaires vérifiés (losange plein).
  static const TransportModeBadgeConfig communityVerifiedConfig =
      TransportModeBadgeConfig(
        key: 'community_verified',
        label: 'Communauté vérifiée',
        color: Color(0xFF0D9488),
        buildShape: _diamondShapePath,
        drawIcon: _drawCheckmarkIcon,
        active: true,
      );

  /// Configuration visuelle des arrêts communautaires en attente (losange tirets).
  static const TransportModeBadgeConfig communityPendingConfig =
      TransportModeBadgeConfig(
        key: 'community_pending',
        label: 'Communauté en attente',
        color: Color(0xFF7C3AED),
        buildShape: _diamondShapePath,
        drawIcon: _drawPendingClockIcon,
        active: true,
      );

  /// Résout la densité entière supportée (`2` ou `3`) à partir du DPR écran.
  static int badgePixelRatioFor(double devicePixelRatio) =>
      devicePixelRatio >= 2.5 ? 3 : 2;

  /// Liste des configurations actives effectivement rendues sur la carte
  /// (tous les modes actifs + le fallback neutre).
  static List<TransportModeBadgeConfig> get activeRenderableModeConfigs => [
    for (final entry in transportModeBadges.values)
      if (entry.isRenderable) entry,
    neutralBadgeConfig,
  ];

  /// Retourne la configuration de badge à dessiner pour une chaîne libre [mode].
  ///
  /// Retombe systématiquement sur [neutralBadgeConfig] si le mode est absent
  /// de [transportModeBadges], vide, ou marqué inactif (`metro`, `bateau_bus`).
  static TransportModeBadgeConfig resolveModeBadgeConfig(String? mode) {
    final trimmed = mode?.trim();
    if (trimmed == null || trimmed.isEmpty) return neutralBadgeConfig;

    final direct = transportModeBadges[trimmed];
    if (direct != null) {
      return direct.isRenderable ? direct : neutralBadgeConfig;
    }

    final lower = trimmed.toLowerCase();
    for (final entry in transportModeBadges.values) {
      if (entry.key.toLowerCase() == lower ||
          entry.aliases.any((alias) => alias.toLowerCase() == lower)) {
        return entry.isRenderable ? entry : neutralBadgeConfig;
      }
    }

    return neutralBadgeConfig;
  }

  /// Nom d'image MapLibre (`icon-image`) pour un mode libre + options.
  static String badgeImageIdForMode(
    String? mode, {
    bool isTerminus = false,
    String? communityStatus,
  }) {
    if (communityStatus != null && communityStatus.isNotEmpty) {
      return communityStatus == 'valide'
          ? communityVerifiedImageId
          : communityPendingImageId;
    }
    final config = resolveModeBadgeConfig(mode);
    return isTerminus ? 'badge_${config.key}_terminus' : 'badge_${config.key}';
  }

  /// Génère (ou lit depuis le cache mémoire) les octets PNG d'un badge de mode
  /// dessiné au Canvas en haute densité ([pixelRatio] = `2` ou `3`).
  static Future<Uint8List> renderModeBadgeBytes({
    required String? mode,
    bool isTerminus = false,
    ExplorerAmbience ambience = ExplorerAmbience.day,
    bool economical = false,
    int pixelRatio = 2,
  }) {
    final config = resolveModeBadgeConfig(mode);
    return _renderBadgeBytesForConfig(
      config: config,
      isTerminus: isTerminus,
      dashedBorder: false,
      ambience: ambience,
      economical: economical,
      pixelRatio: pixelRatio,
    );
  }

  /// Génère (ou lit depuis le cache mémoire) les octets PNG d'un badge
  /// communautaire (`verified` ou `pending`) en haute densité (`2x` / `3x`).
  static Future<Uint8List> renderCommunityBadgeBytes({
    required CommunityBadgeStatus status,
    ExplorerAmbience ambience = ExplorerAmbience.day,
    bool economical = false,
    int pixelRatio = 2,
  }) {
    final isPending = status == CommunityBadgeStatus.pending;
    final config = isPending
        ? communityPendingConfig
        : communityVerifiedConfig;
    return _renderBadgeBytesForConfig(
      config: config,
      isTerminus: false,
      dashedBorder: isPending,
      ambience: ambience,
      economical: economical,
      pixelRatio: pixelRatio,
    );
  }

  /// Enregistre en une seule passe tous les sprites de badges actifs (+ neutre,
  /// variantes terminus et statuts communautaires) dans le style MapLibre.
  Future<GareBadgeRegistrationStats> registerGareBadges({
    ExplorerAmbience ambience = ExplorerAmbience.day,
    bool economical = false,
    int pixelRatio = 2,
  }) async {
    final sw = Stopwatch()..start();
    final ratio = pixelRatio >= 3 ? 3 : 2;
    var count = 0;

    for (final config in activeRenderableModeConfigs) {
      final stdBytes = await _renderBadgeBytesForConfig(
        config: config,
        isTerminus: false,
        dashedBorder: false,
        ambience: ambience,
        economical: economical,
        pixelRatio: ratio,
      );
      await addImage('badge_${config.key}', stdBytes);
      count++;

      final hubBytes = await _renderBadgeBytesForConfig(
        config: config,
        isTerminus: true,
        dashedBorder: false,
        ambience: ambience,
        economical: economical,
        pixelRatio: ratio,
      );
      await addImage('badge_${config.key}_terminus', hubBytes);
      count++;
    }

    final verifiedBytes = await renderCommunityBadgeBytes(
      status: CommunityBadgeStatus.verified,
      ambience: ambience,
      economical: economical,
      pixelRatio: ratio,
    );
    await addImage(communityVerifiedImageId, verifiedBytes);
    count++;

    final pendingBytes = await renderCommunityBadgeBytes(
      status: CommunityBadgeStatus.pending,
      ambience: ambience,
      economical: economical,
      pixelRatio: ratio,
    );
    await addImage(communityPendingImageId, pendingBytes);
    count++;

    sw.stop();
    final stats = GareBadgeRegistrationStats(
      imageCount: count,
      elapsedMs: sw.elapsedMilliseconds,
      pixelRatio: ratio,
    );
    debugPrint(
      '🎨 Badges gares enregistrés : ${stats.imageCount} images (${stats.pixelRatio}x, '
      '${ambience.name}, ${economical ? 'économe' : 'normal'}) en ${stats.elapsedMs} ms',
    );
    return stats;
  }

  static Future<Uint8List> _renderBadgeBytesForConfig({
    required TransportModeBadgeConfig config,
    required bool isTerminus,
    required bool dashedBorder,
    required ExplorerAmbience ambience,
    required bool economical,
    required int pixelRatio,
  }) {
    final ratio = pixelRatio >= 3 ? 3 : 2;
    final logicalSize = isTerminus
        ? terminusBadgeLogicalSize
        : standardBadgeLogicalSize;
    final pixelSize = (logicalSize * ratio).round();
    final keyValue =
        '${config.key}_${isTerminus ? 'hub' : 'std'}_'
        '${dashedBorder ? 'dash' : 'solid'}_'
        '${ambience.name}_${economical ? 'eco' : 'full'}_${ratio}x';

    return _cachedSprite(
      'gare_badge_cfg_v2',
      keyValue,
      pixelSize,
      () => _drawGareBadgePng(
        config: config,
        isTerminus: isTerminus,
        dashedBorder: dashedBorder,
        ambience: ambience,
        economical: economical,
        pixelSize: pixelSize,
      ),
    );
  }

  static Future<Uint8List> _drawGareBadgePng({
    required TransportModeBadgeConfig config,
    required bool isTerminus,
    required bool dashedBorder,
    required ExplorerAmbience ambience,
    required bool economical,
    required int pixelSize,
  }) async {
    final s = pixelSize.toDouble();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, s, s));

    // Adaptation contour / ombre par ambiance (sans changer la couleur du mode).
    final borderColor = switch (ambience) {
      ExplorerAmbience.day => Colors.white,
      ExplorerAmbience.twilight => const Color(0xFFFFF8EC),
      ExplorerAmbience.night => const Color(0xFFF2F8FA),
    };
    final outerRimColor = switch (ambience) {
      ExplorerAmbience.day => const Color(0x3816343B),
      ExplorerAmbience.twilight => const Color(0x523B2624),
      ExplorerAmbience.night => const Color(0xD908141A),
    };
    final shadowColor = switch (ambience) {
      ExplorerAmbience.day => const Color(0x4716343B),
      ExplorerAmbience.twilight => const Color(0x592B1A16),
      ExplorerAmbience.night => const Color(0x8C040B0F),
    };

    if (isTerminus) {
      _paintTerminusBadge(
        canvas: canvas,
        s: s,
        config: config,
        borderColor: borderColor,
        outerRimColor: outerRimColor,
        shadowColor: shadowColor,
        economical: economical,
      );
    } else {
      _paintStandardBadge(
        canvas: canvas,
        s: s,
        config: config,
        dashedBorder: dashedBorder,
        borderColor: borderColor,
        outerRimColor: outerRimColor,
        shadowColor: shadowColor,
        economical: economical,
      );
    }

    final image = await recorder.endRecording().toImage(pixelSize, pixelSize);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static void _paintStandardBadge({
    required Canvas canvas,
    required double s,
    required TransportModeBadgeConfig config,
    required bool dashedBorder,
    required Color borderColor,
    required Color outerRimColor,
    required Color shadowColor,
    required bool economical,
  }) {
    final center = Offset(s * 0.5, s * 0.485);
    final radius = s * 0.375;
    final bodyPath = config.buildShape(center, radius);
    final fill = config.color;
    final iconColor = config.iconColor;
    final iconPainter = config.drawIcon ?? _drawUnknownStopIcon;

    // 1) Ombre portée douce (supprimée en mode Économe).
    if (!economical) {
      final shadowPaint = Paint()
        ..color = shadowColor
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.042);
      canvas.save();
      canvas.translate(0, s * 0.048);
      canvas.drawPath(bodyPath, shadowPaint);
      canvas.restore();
    }

    // 2) Fin cerne externe pour détacher la bordure blanche sur routes claires
    //    et fond sombre nocturne.
    final rimStrokeWidth = s * (economical ? 0.105 : 0.112);
    if (!dashedBorder) {
      canvas.drawPath(
        bodyPath,
        Paint()
          ..color = outerRimColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = rimStrokeWidth
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 3) Bordure blanche (ou contour en tirets le long de la silhouette pour
    //    les arrêts communautaires en attente).
    if (dashedBorder) {
      canvas.drawPath(
        bodyPath,
        Paint()
          ..color = outerRimColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.115
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(bodyPath, Paint()..color = fill);
      _drawDashedPath(
        canvas: canvas,
        path: bodyPath,
        dashLength: s * 0.125,
        gapLength: s * 0.088,
        strokeWidth: s * 0.072,
        color: borderColor,
      );
    } else {
      canvas.drawPath(
        bodyPath,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.082
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(bodyPath, Paint()..color = fill);
    }

    // 4) Reflet subtil en haut (désactivé en mode Économe).
    if (!economical) {
      canvas.save();
      canvas.clipPath(bodyPath);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, s, center.dy - radius * 0.12),
        Paint()..color = Colors.white.withValues(alpha: 0.13),
      );
      canvas.restore();
    }

    // 5) Pictogramme dédié au mode / statut.
    iconPainter(canvas, center, radius, iconColor, fill);
  }

  static void _paintTerminusBadge({
    required Canvas canvas,
    required double s,
    required TransportModeBadgeConfig config,
    required Color borderColor,
    required Color outerRimColor,
    required Color shadowColor,
    required bool economical,
  }) {
    final center = Offset(s * 0.5, s * 0.455);
    final outerRadius = s * 0.375;
    final innerRadius = s * 0.285;
    final outerPath = config.buildShape(center, outerRadius);
    final innerPath = config.buildShape(center, innerRadius);
    final fill = config.color;
    final iconColor = config.iconColor;
    final iconPainter = config.drawIcon ?? _drawUnknownStopIcon;

    // Socle façon « Relais » ancré sous le badge.
    final pedestalY = s * 0.855;
    if (!economical) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(s * 0.5, pedestalY + s * 0.025),
          width: s * 0.56,
          height: s * 0.13,
        ),
        Paint()
          ..color = shadowColor
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.032),
      );
    }

    // Base socle + bordure blanche.
    final pedestalRect = Rect.fromCenter(
      center: Offset(s * 0.5, pedestalY),
      width: s * 0.48,
      height: s * 0.115,
    );
    canvas.drawOval(
      pedestalRect.inflate(s * 0.024),
      Paint()..color = outerRimColor,
    );
    canvas.drawOval(
      pedestalRect.inflate(s * 0.014),
      Paint()..color = borderColor,
    );
    canvas.drawOval(pedestalRect, Paint()..color = fill);

    // Petite tige reliant le badge au socle.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(s * 0.5, s * 0.79),
          width: s * 0.14,
          height: s * 0.12,
        ),
        Radius.circular(s * 0.03),
      ),
      Paint()..color = borderColor,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(s * 0.5, s * 0.79),
          width: s * 0.09,
          height: s * 0.11,
        ),
        Radius.circular(s * 0.02),
      ),
      Paint()..color = fill,
    );

    // Ombre portée de la couronne (hors mode Économe).
    if (!economical) {
      canvas.save();
      canvas.translate(0, s * 0.038);
      canvas.drawPath(
        outerPath,
        Paint()
          ..color = shadowColor
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.038),
      );
      canvas.restore();
    }

    // Double anneau : cerne externe -> anneau coloré -> anneau blanc -> cœur mode.
    canvas.drawPath(
      outerPath,
      Paint()
        ..color = outerRimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.068
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(
      outerPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.044
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(outerPath, Paint()..color = fill);

    // Anneau blanc intermédiaire bien marqué.
    canvas.drawPath(
      innerPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.064
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(innerPath, Paint()..color = fill);

    if (!economical) {
      canvas.save();
      canvas.clipPath(innerPath);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, s, center.dy - innerRadius * 0.1),
        Paint()..color = Colors.white.withValues(alpha: 0.14),
      );
      canvas.restore();
    }

    // Pictogramme centré.
    iconPainter(canvas, center, innerRadius * 1.04, iconColor, fill);

    // Repère losange « hub » en haut du double anneau.
    final pipCenter = Offset(s * 0.5, center.dy - outerRadius);
    final pipR = s * 0.058;
    final pipPath = Path()
      ..moveTo(pipCenter.dx, pipCenter.dy - pipR)
      ..lineTo(pipCenter.dx + pipR, pipCenter.dy)
      ..lineTo(pipCenter.dx, pipCenter.dy + pipR)
      ..lineTo(pipCenter.dx - pipR, pipCenter.dy)
      ..close();
    canvas.drawPath(
      pipPath,
      Paint()
        ..color = outerRimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.032
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(pipPath, Paint()..color = borderColor);
  }

  // ── Formes géométriques réutilisables par la table de configuration ──────

  /// Carré arrondi (SOTRA).
  static Path _roundedSquareShapePath(Offset center, double r) => Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: center, width: r * 1.88, height: r * 1.88),
        Radius.circular(r * 0.34),
      ),
    );

  /// Hexagone régulier (Gbaka).
  static Path _hexagonShapePath(Offset center, double r) => _regularPolygonPath(
    center: center,
    radius: r * 1.07,
    sides: 6,
    rotationRad: 0,
  );

  /// Cercle pur (Woro-Woro, neutre).
  static Path _circleShapePath(Offset center, double r) =>
      Path()..addOval(Rect.fromCircle(center: center, radius: r * 0.97));

  /// Losange net aux pointes très légèrement adoucies (arrêts communautaires),
  /// immédiatement distinct du carré, de l'hexagone et du cercle dès 28 px.
  static Path _diamondShapePath(Offset center, double r) {
    final d = r * 1.12;
    final k = r * 0.14;
    final top = Offset(center.dx, center.dy - d);
    final right = Offset(center.dx + d, center.dy);
    final bottom = Offset(center.dx, center.dy + d);
    final left = Offset(center.dx - d, center.dy);
    return Path()
      ..moveTo(top.dx + k, top.dy + k)
      ..lineTo(right.dx - k, right.dy - k)
      ..quadraticBezierTo(right.dx, right.dy, right.dx - k, right.dy + k)
      ..lineTo(bottom.dx + k, bottom.dy - k)
      ..quadraticBezierTo(bottom.dx, bottom.dy, bottom.dx - k, bottom.dy - k)
      ..lineTo(left.dx + k, left.dy + k)
      ..quadraticBezierTo(left.dx, left.dy, left.dx + k, left.dy - k)
      ..lineTo(top.dx - k, top.dy + k)
      ..quadraticBezierTo(top.dx, top.dy, top.dx + k, top.dy + k)
      ..close();
  }

  static Path _regularPolygonPath({
    required Offset center,
    required double radius,
    required int sides,
    required double rotationRad,
  }) {
    final path = Path();
    for (int i = 0; i < sides; i++) {
      final angle = rotationRad + (2 * math.pi * i / sides);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    return path;
  }

  /// Trace un contour en tirets réguliers le long de n'importe quel [Path].
  static void _drawDashedPath({
    required Canvas canvas,
    required Path path,
    required double dashLength,
    required double gapLength,
    required double strokeWidth,
    required Color color,
  }) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final step = dashLength + gapLength;
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += step;
      }
    }
  }

  /// SOTRA : bus urbain simplifié de face (caisse haute, grand pare-brise,
  /// 2 roues) — sans micro-détails pour rester parfaitement lisible à ~28 px.
  static void _drawBusIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    final fillPaint = Paint()..color = fg;
    final cutPaint = Paint()..color = bg;

    final bodyW = r * 1.06;
    final bodyH = r * 1.10;
    final bodyRect = Rect.fromCenter(
      center: Offset(c.dx, c.dy - r * 0.05),
      width: bodyW,
      height: bodyH,
    );

    // Deux roues franches dépassant sous le châssis.
    final wheelW = r * 0.25;
    final wheelH = r * 0.22;
    for (final dx in [-bodyW * 0.30, bodyW * 0.30]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(c.dx + dx, bodyRect.bottom + r * 0.05),
            width: wheelW,
            height: wheelH,
          ),
          Radius.circular(r * 0.07),
        ),
        fillPaint,
      );
    }

    // Caisse haute.
    canvas.drawRRect(
      RRect.fromRectAndRadius(bodyRect, Radius.circular(r * 0.19)),
      fillPaint,
    );

    // Grand pare-brise unique très lisible à petite taille.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          bodyRect.left + bodyW * 0.13,
          bodyRect.top + bodyH * 0.16,
          bodyW * 0.74,
          bodyH * 0.48,
        ),
        Radius.circular(r * 0.09),
      ),
      cutPaint,
    );

    // Bande pare-chocs horizontale sobre (remplace les petits phares).
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx, bodyRect.bottom - bodyH * 0.17),
          width: bodyW * 0.56,
          height: bodyH * 0.11,
        ),
        Radius.circular(r * 0.05),
      ),
      cutPaint,
    );
  }

  /// Gbaka : minibus de profil simplifié (toit long, 2 grandes fenêtres,
  /// 2 roues pleines) — très lisible à ~28 px.
  static void _drawMinibusIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    final fillPaint = Paint()..color = fg;
    final cutPaint = Paint()..color = bg;

    final left = c.dx - r * 0.65;
    final right = c.dx + r * 0.65;
    final top = c.dy - r * 0.44;
    final bottom = c.dy + r * 0.30;

    final vanPath = Path()
      ..moveTo(left + r * 0.14, top)
      ..lineTo(right - r * 0.30, top)
      ..lineTo(right - r * 0.04, top + r * 0.32)
      ..lineTo(right, top + r * 0.40)
      ..lineTo(right, bottom - r * 0.08)
      ..quadraticBezierTo(right, bottom, right - r * 0.10, bottom)
      ..lineTo(left + r * 0.10, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - r * 0.10)
      ..lineTo(left, top + r * 0.14)
      ..quadraticBezierTo(left, top, left + r * 0.14, top)
      ..close();
    canvas.drawPath(vanPath, fillPaint);

    // Deux grandes vitres franches (baie latérale + pare-brise avant incliné).
    final winTop = top + r * 0.13;
    final winH = r * 0.29;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left + r * 0.12, winTop, r * 0.54, winH),
        Radius.circular(r * 0.06),
      ),
      cutPaint,
    );
    final frontWin = Path()
      ..moveTo(left + r * 0.74, winTop)
      ..lineTo(right - r * 0.26, winTop)
      ..lineTo(right - r * 0.10, winTop + winH)
      ..lineTo(left + r * 0.74, winTop + winH)
      ..close();
    canvas.drawPath(frontWin, cutPaint);

    // Deux roues épaisses sans micro-moyeu.
    final wheelY = bottom + r * 0.04;
    for (final wx in [left + r * 0.30, right - r * 0.30]) {
      canvas.drawCircle(Offset(wx, wheelY), r * 0.22, cutPaint);
      canvas.drawCircle(Offset(wx, wheelY), r * 0.15, fillPaint);
    }
  }

  /// Woro-Woro : taxi simplifié de face avec enseigne de toit proéminente
  /// (sans petits phares ni calandre).
  static void _drawTaxiIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    final fillPaint = Paint()..color = fg;
    final cutPaint = Paint()..color = bg;

    // Enseigne TAXI bien marquée sur le toit.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(c.dx, c.dy - r * 0.56),
          width: r * 0.48,
          height: r * 0.20,
        ),
        Radius.circular(r * 0.07),
      ),
      fillPaint,
    );

    final roofY = c.dy - r * 0.41;
    final beltY = c.dy - r * 0.02;
    final bottomY = c.dy + r * 0.36;

    final bodyPath = Path()
      ..moveTo(c.dx - r * 0.36, roofY)
      ..lineTo(c.dx + r * 0.36, roofY)
      ..lineTo(c.dx + r * 0.52, beltY)
      ..lineTo(c.dx + r * 0.58, beltY + r * 0.05)
      ..lineTo(c.dx + r * 0.58, bottomY - r * 0.09)
      ..quadraticBezierTo(c.dx + r * 0.58, bottomY, c.dx + r * 0.47, bottomY)
      ..lineTo(c.dx - r * 0.47, bottomY)
      ..quadraticBezierTo(
        c.dx - r * 0.58,
        bottomY,
        c.dx - r * 0.58,
        bottomY - r * 0.09,
      )
      ..lineTo(c.dx - r * 0.58, beltY + r * 0.05)
      ..lineTo(c.dx - r * 0.52, beltY)
      ..close();
    canvas.drawPath(bodyPath, fillPaint);

    // Deux roues franches.
    for (final dx in [-r * 0.37, r * 0.37]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(c.dx + dx, bottomY + r * 0.06),
            width: r * 0.25,
            height: r * 0.20,
          ),
          Radius.circular(r * 0.07),
        ),
        fillPaint,
      );
    }

    // Grand pare-brise trapézoïdal unique.
    final windshield = Path()
      ..moveTo(c.dx - r * 0.28, roofY + r * 0.11)
      ..lineTo(c.dx + r * 0.28, roofY + r * 0.11)
      ..lineTo(c.dx + r * 0.42, beltY + r * 0.02)
      ..lineTo(c.dx - r * 0.42, beltY + r * 0.02)
      ..close();
    canvas.drawPath(windshield, cutPaint);
  }

  /// Mode inconnu / inactif : repère d'arrêt universel (anneau + point central).
  static void _drawUnknownStopIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    canvas.drawCircle(
      c,
      r * 0.46,
      Paint()
        ..color = fg
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.18,
    );
    canvas.drawCircle(c, r * 0.19, Paint()..color = fg);
  }

  /// Communauté vérifiée : coche épaisse centrée dans le losange.
  static void _drawCheckmarkIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    final check = Path()
      ..moveTo(c.dx - r * 0.38, c.dy + r * 0.02)
      ..lineTo(c.dx - r * 0.08, c.dy + r * 0.30)
      ..lineTo(c.dx + r * 0.40, c.dy - r * 0.26);
    canvas.drawPath(
      check,
      Paint()
        ..color = fg
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.24
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Communauté en attente : cadran d'horloge simplifié dans le losange.
  static void _drawPendingClockIcon(
    Canvas canvas,
    Offset c,
    double r,
    Color fg,
    Color bg,
  ) {
    canvas.drawCircle(c, r * 0.46, Paint()..color = fg);
    final hands = Path()
      ..moveTo(c.dx, c.dy - r * 0.26)
      ..lineTo(c.dx, c.dy)
      ..lineTo(c.dx + r * 0.22, c.dy + r * 0.08);
    canvas.drawPath(
      hands,
      Paint()
        ..color = bg
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.17
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  // ── Véhicules en direct (Étape 3 — sprites orientés + synchro sans fuite) ──

  /// Préfixe réservé aux symboles de véhicules live (isolé de `user_position`).
  static const String liveVehicleMarkerPrefix = 'live_vehicule_';

  /// Taille logique (en dp) d'un marqueur de véhicule en direct.
  static const double liveVehicleLogicalSize = 34.0;

  /// Identifiant d'image MapLibre d'un véhicule live pour un mode donné.
  ///
  /// Réutilise [resolveModeBadgeConfig] : les alias (`woro_woro`, `warren`)
  /// et les modes inconnus / inactifs (`metro`, `bateau_bus`, `yango`...)
  /// retombent automatiquement sur le sprite neutre.
  static String liveVehicleImageIdForMode(String? rawMode) {
    final config = resolveModeBadgeConfig(rawMode);
    return 'live_vehicle_${config.key}';
  }

  /// Normalise un cap (en degrés `0..360`) lu depuis Supabase, ou `null` si absent.
  static double? parseHeadingDegrees(dynamic raw) {
    if (raw == null) return null;
    final value = raw is num ? raw.toDouble() : double.tryParse(raw.toString());
    if (value == null || !value.isFinite) return null;
    final normalized = value % 360.0;
    return normalized < 0 ? normalized + 360.0 : normalized;
  }

  /// Distance approximative (Haversine) en mètres entre deux points GPS.
  static double distanceMeters(LatLng a, LatLng b) {
    const earthRadius = 6371000.0;
    final dLat = (b.latitude - a.latitude) * math.pi / 180.0;
    final dLon = (b.longitude - a.longitude) * math.pi / 180.0;
    final lat1 = a.latitude * math.pi / 180.0;
    final lat2 = b.latitude * math.pi / 180.0;
    final sinLat = math.sin(dLat / 2);
    final sinLon = math.sin(dLon / 2);
    final h = sinLat * sinLat +
        math.cos(lat1) * math.cos(lat2) * sinLon * sinLon;
    return 2 * earthRadius * math.asin(math.sqrt(h.clamp(0.0, 1.0)));
  }

  /// Calcule le cap (azimut en degrés `0..360`, 0 = Nord) de [from] vers [to].
  static double computeBearingDegrees(LatLng from, LatLng to) {
    if (from.latitude == to.latitude && from.longitude == to.longitude) {
      return 0.0;
    }
    final lat1 = from.latitude * math.pi / 180.0;
    final lat2 = to.latitude * math.pi / 180.0;
    final dLon = (to.longitude - from.longitude) * math.pi / 180.0;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final deg = math.atan2(y, x) * 180.0 / math.pi;
    return (deg + 360.0) % 360.0;
  }

  /// Génère au Canvas les 4 sprites de véhicules en direct (`2x` ou `3x`),
  /// orientés vers le Nord (`0°`) pour rotation native via `iconRotate`.
  ///
  /// Silhouette en goutte / flèche directionnelle avec chevron interne blanc :
  /// visuellement distincte de la position utilisateur (rond vert) et des
  /// badges de gares (carré / hexagone / cercle / losange).
  static Future<Map<String, Uint8List>> buildLiveVehicleSprites({
    ExplorerAmbience ambience = ExplorerAmbience.day,
    ExplorerGraphicsQuality graphicsQuality = ExplorerGraphicsQuality.auto,
    double devicePixelRatio = 2.0,
  }) async {
    final scale = badgePixelRatioFor(devicePixelRatio);
    final economical = graphicsQuality == ExplorerGraphicsQuality.economical;
    final configs = activeRenderableModeConfigs;

    final sprites = <String, Uint8List>{};
    for (final config in configs) {
      final imageId = 'live_vehicle_${config.key}';
      final cacheTag =
          '${config.key}_${ambience.name}_${economical ? 'eco' : 'full'}';
      sprites[imageId] = await _cachedSprite(
        'live_vehicle',
        cacheTag,
        scale,
        () => _renderLiveVehicleSprite(
          color: config.color,
          ambience: ambience,
          economical: economical,
          scale: scale,
        ),
      );
    }
    return sprites;
  }

  /// Enregistre les sprites véhicules live sur le style MapLibre courant.
  Future<int> registerLiveVehicleIcons({
    ExplorerAmbience ambience = ExplorerAmbience.day,
    ExplorerGraphicsQuality graphicsQuality = ExplorerGraphicsQuality.auto,
    double devicePixelRatio = 2.0,
  }) async {
    final sprites = await buildLiveVehicleSprites(
      ambience: ambience,
      graphicsQuality: graphicsQuality,
      devicePixelRatio: devicePixelRatio,
    );
    for (final entry in sprites.entries) {
      await addImage(entry.key, entry.value);
    }
    return sprites.length;
  }

  /// Synchronise la liste des véhicules en direct sans fuite de symboles (M-01) :
  /// - véhicule déjà présent : mise à jour in-place (`updateSymbol`),
  /// - nouveau véhicule : création (`addMarker`),
  /// - véhicule disparu : suppression (`removeMarker`).
  ///
  /// Retourne le nombre de véhicules effectivement affichés.
  Future<int> syncLiveVehicles(
    List<LiveVehicleSnapshot> vehicles, {
    double size = 0.72,
  }) async {
    final activeIds = <String>{};

    for (final v in vehicles) {
      final markerId = '$liveVehicleMarkerPrefix${v.id}';
      final imageId = liveVehicleImageIdForMode(v.mode);
      activeIds.add(markerId);

      final existing = _symbols[markerId];
      if (existing != null) {
        await controller.updateSymbol(
          existing,
          SymbolOptions(
            geometry: v.position,
            iconImage: imageId,
            iconRotate: v.bearing,
            iconSize: size,
          ),
        );
      } else {
        await addMarker(
          id: markerId,
          position: v.position,
          imageName: imageId,
          size: size,
          rotation: v.bearing,
        );
      }
    }

    final staleIds = _symbols.keys
        .where(
          (id) =>
              id.startsWith(liveVehicleMarkerPrefix) && !activeIds.contains(id),
        )
        .toList(growable: false);
    for (final staleId in staleIds) {
      await removeMarker(staleId);
    }

    return activeIds.length;
  }

  static Future<Uint8List> _renderLiveVehicleSprite({
    required Color color,
    required ExplorerAmbience ambience,
    required bool economical,
    required int scale,
  }) async {
    final dim = (liveVehicleLogicalSize * scale).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, dim.toDouble(), dim.toDouble()),
    );

    final s = scale.toDouble();
    final cx = dim / 2.0;
    // Corps circulaire légèrement décalé vers le bas pour laisser la pointe Nord.
    final bodyCy = dim * 0.56;
    final radius = 9.2 * s;
    final tipY = 2.6 * s;

    // Silhouette en goutte / flèche orientée vers le Nord (0°).
    final silhouette = Path()
      ..moveTo(cx, tipY)
      ..quadraticBezierTo(cx + radius * 0.92, bodyCy - radius * 0.82, cx + radius, bodyCy)
      ..arcToPoint(
        Offset(cx - radius, bodyCy),
        radius: Radius.circular(radius),
        clockwise: true,
        largeArc: true,
      )
      ..quadraticBezierTo(cx - radius * 0.92, bodyCy - radius * 0.82, cx, tipY)
      ..close();

    // Ombre portée désactivée en mode Économe.
    if (!economical) {
      final shadowColor = switch (ambience) {
        ExplorerAmbience.night => Colors.black.withValues(alpha: 0.55),
        ExplorerAmbience.twilight => const Color(0xFF2B1B0E).withValues(alpha: 0.34),
        ExplorerAmbience.day => Colors.black.withValues(alpha: 0.28),
      };
      canvas.save();
      canvas.translate(0, 1.5 * s);
      canvas.drawPath(
        silhouette,
        Paint()
          ..color = shadowColor
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.2 * s),
      );
      canvas.restore();
    }

    // Halo nocturne discret pour détacher les véhicules sur la carte sombre.
    if (ambience == ExplorerAmbience.night && !economical) {
      canvas.drawPath(
        silhouette,
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8 * s
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Fond coloré selon le mode de transport.
    canvas.drawPath(silhouette, Paint()..color = color);

    // Bordure contrastée adaptée à l'ambiance.
    final borderColor = switch (ambience) {
      ExplorerAmbience.twilight => const Color(0xFFFFF7EA),
      ExplorerAmbience.night => const Color(0xFFF8FAFC),
      ExplorerAmbience.day => Colors.white,
    };
    canvas.drawPath(
      silhouette,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * s
        ..strokeJoin = StrokeJoin.round,
    );

    // Chevron de navigation blanc pointant vers le Nord (lisible sans texte).
    final chevron = Path()
      ..moveTo(cx, bodyCy - radius * 0.62)
      ..lineTo(cx + radius * 0.46, bodyCy + radius * 0.36)
      ..lineTo(cx, bodyCy + radius * 0.10)
      ..lineTo(cx - radius * 0.46, bodyCy + radius * 0.36)
      ..close();
    canvas.drawPath(chevron, Paint()..color = Colors.white);

    final image = await recorder.endRecording().toImage(dim, dim);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}

/// Instantané normalisé d'un véhicule en direct prêt pour l'affichage carte.
class LiveVehicleSnapshot {
  const LiveVehicleSnapshot({
    required this.id,
    required this.position,
    required this.bearing,
    this.mode,
  });

  final String id;
  final LatLng position;
  final double bearing;
  final String? mode;
}
