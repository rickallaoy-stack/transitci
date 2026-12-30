import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre_gl/maplibre_gl.dart';

import '../models/ligne.dart';
import 'line_preview_service.dart';

/// Origine du tracé retourné par [GtfsShapeService.chargerTraceLigne].
enum SourceTraceLigne {
  /// Polyligne routière réelle issue de `assets/gtfs/shapes.txt`.
  gtfsShape,

  /// Repli sur la séquence ordonnée des arrêts (`ligne.tousLesArrets`).
  arretsOrdonnes,

  /// Aucun tracé fiable exploitable (ex. SOTRA sans arrêts intermédiaires).
  indisponible,
}

/// Résultat du chargement à la demande du tracé d'une [Ligne].
class LigneTraceResult {
  const LigneTraceResult({
    required this.points,
    required this.source,
    this.raisonIndisponible,
  });

  const LigneTraceResult.indisponible(String raison)
      : points = const [],
        source = SourceTraceLigne.indisponible,
        raisonIndisponible = raison;

  final List<LatLng> points;
  final SourceTraceLigne source;
  final String? raisonIndisponible;

  bool get disponible =>
      source != SourceTraceLigne.indisponible && points.length >= 2;
}

typedef ShapeAssetLoader = Future<String> Function();

/// Charge et indexe `assets/gtfs/shapes.txt` **à la demande** (jamais au
/// démarrage) sans geler le thread principal Web ni mobile :
/// - découpe l'indexation par tranches de ~[sliceBudgetMs] ms (Stopwatch) en
///   rendant la main à la boucle d'événements ;
/// - partage un unique `Future` entre deux clics rapprochés (et permet de
///   réessayer en cas d'échec) ;
/// - gère UTF-8 BOM, fins de ligne CRLF/LF et guillemets CSV ;
/// - conserve un cache LRU borné des derniers tracés parsés.
class GtfsShapeService {
  GtfsShapeService({
    ShapeAssetLoader? assetLoader,
    this.sliceBudgetMs = 8,
    this.maxCachedShapes = 10,
  }) : _assetLoader = assetLoader ??
            (() => rootBundle.loadString('assets/gtfs/shapes.txt'));

  static final GtfsShapeService instance = GtfsShapeService();

  final ShapeAssetLoader _assetLoader;
  final int sliceBudgetMs;
  final int maxCachedShapes;

  String? _rawText;
  Map<String, List<({int start, int end})>>? _index;
  int _colShapeId = 0;
  int _colLat = 1;
  int _colLon = 2;
  int _colSeq = 3;

  Future<void>? _loadFuture;
  final LinkedHashMap<String, List<LatLng>> _lruCache =
      LinkedHashMap<String, List<LatLng>>();

  int? _lastIndexTotalMs;
  double? _lastIndexMaxSliceMs;

  /// Indique si l'index de `shapes.txt` est déjà prêt en mémoire.
  bool get isIndexed => _index != null;

  /// Nombre de `shape_id` indexés (0 avant le premier chargement).
  int get indexedShapeCount => _index?.length ?? 0;

  /// Durée totale (ms) de la dernière indexation (utile pour profilage Chrome).
  int? get lastIndexTotalMs => _lastIndexTotalMs;

  /// Durée (ms) de la tranche la plus longue lors de la dernière indexation.
  double? get lastIndexMaxSliceMs => _lastIndexMaxSliceMs;

  /// Garantit qu'un seul chargement/indexation s'exécute à la fois.
  /// En cas d'erreur, réinitialise `_loadFuture` pour permettre un nouvel essai.
  Future<void> _ensureIndexed() async {
    if (_index != null) return;
    final existing = _loadFuture;
    if (existing != null) {
      await existing;
      return;
    }

    final future = _loadAndIndex();
    _loadFuture = future;
    try {
      await future;
    } catch (_) {
      if (identical(_loadFuture, future)) {
        _loadFuture = null;
      }
      rethrow;
    }
  }

  Future<void> _loadAndIndex() async {
    final totalWatch = Stopwatch()..start();
    var raw = await _assetLoader();
    if (raw.isNotEmpty && raw.codeUnitAt(0) == 0xFEFF) {
      raw = raw.substring(1);
    }

    final len = raw.length;
    if (len == 0) {
      _rawText = raw;
      _index = <String, List<({int start, int end})>>{};
      totalWatch.stop();
      _lastIndexTotalMs = totalWatch.elapsedMilliseconds;
      _lastIndexMaxSliceMs = 0;
      return;
    }

    // Lecture de l'en-tête CSV (CRLF ou LF) pour repérer les indices de colonnes.
    final firstNl = raw.indexOf('\n');
    final headerEnd = firstNl == -1 ? len : firstNl;
    final headerLine = _stripCr(raw, 0, headerEnd);
    _resolveHeaderColumns(headerLine);

    final index = <String, List<({int start, int end})>>{};
    var pos = firstNl == -1 ? len : firstNl + 1;
    var curId = '';
    var curStart = pos;
    var maxSliceUs = 0;

    final sliceWatch = Stopwatch()..start();
    var linesSinceCheck = 0;

    while (pos < len) {
      var nl = raw.indexOf('\n', pos);
      final lineEnd = nl == -1 ? len : nl;
      final nextPos = nl == -1 ? len : nl + 1;

      final contentEnd =
          (lineEnd > pos && raw.codeUnitAt(lineEnd - 1) == 0x0D)
              ? lineEnd - 1
              : lineEnd;

      if (contentEnd > pos) {
        final id = _extractColumnFast(raw, pos, contentEnd, _colShapeId);
        if (id.isNotEmpty && id != curId) {
          if (curId.isNotEmpty) {
            index.putIfAbsent(curId, () => []).add((start: curStart, end: pos));
          }
          curId = id;
          curStart = pos;
        }
      }

      pos = nextPos;
      linesSinceCheck++;

      // Vérifie le budget temps toutes les 64 lignes pour éviter le coût du
      // Stopwatch sur chaque ligne tout en rendant la main vers ~8 ms.
      if (linesSinceCheck >= 64) {
        linesSinceCheck = 0;
        if (sliceWatch.elapsedMilliseconds >= sliceBudgetMs) {
          sliceWatch.stop();
          if (sliceWatch.elapsedMicroseconds > maxSliceUs) {
            maxSliceUs = sliceWatch.elapsedMicroseconds;
          }
          await Future<void>.delayed(Duration.zero);
          sliceWatch
            ..reset()
            ..start();
        }
      }
    }

    if (curId.isNotEmpty) {
      index.putIfAbsent(curId, () => []).add((start: curStart, end: len));
    }

    sliceWatch.stop();
    if (sliceWatch.elapsedMicroseconds > maxSliceUs) {
      maxSliceUs = sliceWatch.elapsedMicroseconds;
    }
    totalWatch.stop();

    _rawText = raw;
    _index = index;
    _lastIndexTotalMs = totalWatch.elapsedMilliseconds;
    _lastIndexMaxSliceMs = maxSliceUs / 1000.0;

    if (kDebugMode) {
      debugPrint(
        '🗺️ GtfsShapeService: ${index.length} tracés indexés en '
        '$_lastIndexTotalMs ms '
        '(tranche max: ${_lastIndexMaxSliceMs!.toStringAsFixed(2)} ms)',
      );
    }
  }

  /// Retourne les points GPS ordonnés pour [shapeId], ou `null` si absent / invalide.
  Future<List<LatLng>?> getShapePoints(String? shapeId) async {
    final cleanId = shapeId?.trim();
    if (cleanId == null || cleanId.isEmpty) return null;

    final cached = _lruCache.remove(cleanId);
    if (cached != null) {
      _lruCache[cleanId] = cached;
      return cached;
    }

    await _ensureIndexed();
    final index = _index;
    final raw = _rawText;
    if (index == null || raw == null) return null;

    final ranges = index[cleanId];
    if (ranges == null || ranges.isEmpty) return null;

    final entries = <({int seq, LatLng point})>[];
    var fallbackSeq = 0;
    for (final range in ranges) {
      var pos = range.start;
      while (pos < range.end) {
        var nl = raw.indexOf('\n', pos);
        if (nl == -1 || nl > range.end) nl = range.end;
        final contentEnd =
            (nl > pos && raw.codeUnitAt(nl - 1) == 0x0D) ? nl - 1 : nl;
        if (contentEnd > pos) {
          final parsed = _parseShapeRow(raw, pos, contentEnd, fallbackSeq++);
          if (parsed != null) entries.add(parsed);
        }
        pos = nl + 1;
      }
    }

    if (entries.length < 2) return null;
    entries.sort((a, b) => a.seq.compareTo(b.seq));
    final points = List<LatLng>.unmodifiable(entries.map((e) => e.point));

    _lruCache[cleanId] = points;
    while (_lruCache.length > maxCachedShapes) {
      _lruCache.remove(_lruCache.keys.first);
    }
    return points;
  }

  /// Charge le tracé exploitable d'une [Ligne] (shape GTFS prioritaire,
  /// sinon repli sur les arrêts ordonnés si fiables, sinon indisponible).
  Future<LigneTraceResult> chargerTraceLigne(Ligne ligne) async {
    final raison = LinePreviewService.raisonTraceIndisponible(ligne);
    if (raison != null) {
      return LigneTraceResult.indisponible(raison);
    }

    final shapeId = ligne.shapeId?.trim();
    if (shapeId != null && shapeId.isNotEmpty) {
      final shapePoints = await getShapePoints(shapeId);
      if (shapePoints != null && shapePoints.length >= 2) {
        return LigneTraceResult(
          points: shapePoints,
          source: SourceTraceLigne.gtfsShape,
        );
      }
    }

    final fallback = ligne.tousLesArrets
        .where(
          (a) =>
              a.latitude.isFinite &&
              a.longitude.isFinite &&
              !(a.latitude == 0 && a.longitude == 0),
        )
        .map((a) => LatLng(a.latitude, a.longitude))
        .toList(growable: false);

    if (fallback.length >= 2) {
      return LigneTraceResult(
        points: List<LatLng>.unmodifiable(fallback),
        source: SourceTraceLigne.arretsOrdonnes,
      );
    }

    return const LigneTraceResult.indisponible(
      'Tracé détaillé non disponible pour cette ligne.',
    );
  }

  /// Réinitialise complètement le cache interne (pour les tests).
  @visibleForTesting
  void reset() {
    _rawText = null;
    _index = null;
    _loadFuture = null;
    _lruCache.clear();
    _lastIndexTotalMs = null;
    _lastIndexMaxSliceMs = null;
  }

  void _resolveHeaderColumns(String headerLine) {
    final cols = _splitCsv(headerLine);
    final idxId = cols.indexOf('shape_id');
    final idxLat = cols.indexOf('shape_pt_lat');
    final idxLon = cols.indexOf('shape_pt_lon');
    final idxSeq = cols.indexOf('shape_pt_sequence');

    _colShapeId = idxId >= 0 ? idxId : 0;
    _colLat = idxLat >= 0 ? idxLat : 1;
    _colLon = idxLon >= 0 ? idxLon : 2;
    _colSeq = idxSeq >= 0 ? idxSeq : 3;
  }

  ({int seq, LatLng point})? _parseShapeRow(
    String raw,
    int start,
    int end,
    int fallbackSeq,
  ) {
    final cols = _splitCsv(raw.substring(start, end));
    final needed = math.max(
      math.max(_colLat, _colLon),
      _colSeq,
    );
    if (cols.length <= needed) return null;

    final lat = double.tryParse(cols[_colLat]);
    final lon = double.tryParse(cols[_colLon]);
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      return null;
    }
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
    final seq = int.tryParse(cols[_colSeq]) ?? fallbackSeq;
    return (seq: seq, point: LatLng(lat, lon));
  }

  static String _stripCr(String raw, int start, int end) {
    if (end > start && raw.codeUnitAt(end - 1) == 0x0D) {
      return raw.substring(start, end - 1);
    }
    return raw.substring(start, end);
  }

  static String _extractColumnFast(
    String raw,
    int start,
    int end,
    int targetCol,
  ) {
    if (targetCol == 0) {
      final comma = raw.indexOf(',', start);
      final colEnd = (comma == -1 || comma > end) ? end : comma;
      return _trimQuotes(raw, start, colEnd);
    }
    final cols = _splitCsv(raw.substring(start, end));
    if (targetCol >= cols.length) return '';
    return cols[targetCol];
  }

  static String _trimQuotes(String raw, int start, int end) {
    var s = start;
    var e = end;
    while (s < e && (raw.codeUnitAt(s) == 0x20 || raw.codeUnitAt(s) == 0x09)) {
      s++;
    }
    while (e > s && (raw.codeUnitAt(e - 1) == 0x20 || raw.codeUnitAt(e - 1) == 0x09)) {
      e--;
    }
    if (e - s >= 2 && raw.codeUnitAt(s) == 0x22 && raw.codeUnitAt(e - 1) == 0x22) {
      s++;
      e--;
    }
    return raw.substring(s, e).trim();
  }

  static List<String> _splitCsv(String line) {
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final code = line.codeUnitAt(i);
      if (code == 0x22) {
        inQuotes = !inQuotes;
      } else if (code == 0x2C && !inQuotes) {
        result.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.writeCharCode(code);
      }
    }
    result.add(buf.toString().trim());
    return result;
  }
}
