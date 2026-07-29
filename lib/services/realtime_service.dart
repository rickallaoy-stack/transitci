import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

class StopTime {
  final String stopId;
  final String tripId;
  final int arrivalMinutes;
  final int departureMinutes;

  const StopTime({
    required this.stopId,
    required this.tripId,
    required this.arrivalMinutes,
    required this.departureMinutes,
  });
}

class NextPassage {
  final String stopId;
  final int minutesUntilArrival;
  final int minutesUntilDeparture;
  final String tripId;

  const NextPassage({
    required this.stopId,
    required this.minutesUntilArrival,
    required this.minutesUntilDeparture,
    required this.tripId,
  });
}

class RealTimeService {
  RealTimeService._();
  static final RealTimeService instance = RealTimeService._();

  bool _loaded = false;
  final Map<String, List<StopTime>> _stopTimesByStop = {};
  final Map<String, String> _stopNameToId = {};

  bool get isLoaded => _loaded;

  Future<void> initialize() async {
    if (_loaded) return;
    try {
      await Future.wait([
        _loadStopNames(),
        _loadStopTimes(),
      ]);
      _loaded = true;
      debugPrint('🚌 RealTimeService: ${_stopTimesByStop.length} arrêts, ${_stopNameToId.length} noms');
    } catch (e) {
      debugPrint('❌ RealTimeService init failed: $e');
    }
  }

  Future<void> _loadStopNames() async {
    final lines = await _loadCsv('assets/gtfs/stops.txt');
    for (final row in lines) {
      final id = row['stop_id'] ?? '';
      final name = row['stop_name']?.trim() ?? '';
      if (id.isNotEmpty && name.isNotEmpty) {
        _stopNameToId[name] = id;
      }
    }
  }

  Future<void> _loadStopTimes() async {
    final lines = await _loadCsv('assets/gtfs/stop_times.txt');
    final times = <StopTime>[];

    for (final row in lines) {
      final stopId = row['stop_id'] ?? '';
      final tripId = row['trip_id'] ?? '';
      final arrival = _timeToMinutes(row['arrival_time'] ?? '');
      final departure = _timeToMinutes(row['departure_time'] ?? '');
      if (stopId.isEmpty || tripId.isEmpty || arrival < 0 || departure < 0) continue;
      times.add(StopTime(
        stopId: stopId,
        tripId: tripId,
        arrivalMinutes: arrival,
        departureMinutes: departure,
      ));
    }

    for (final t in times) {
      _stopTimesByStop.putIfAbsent(t.stopId, () => []).add(t);
    }

    for (final list in _stopTimesByStop.values) {
      list.sort((a, b) => a.departureMinutes.compareTo(b.departureMinutes));
    }
  }

  String? findStopIdByName(String name) {
    final lower = name.toLowerCase();
    for (final entry in _stopNameToId.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
      if (entry.key.toLowerCase().contains(lower)) return entry.value;
    }
    return null;
  }

  List<NextPassage> getNextPassages(String stopId, DateTime reference, {int max = 5}) {
    if (!_loaded || stopId.isEmpty) return const [];
    final times = _stopTimesByStop[stopId];
    if (times == null || times.isEmpty) return const [];

    final nowMinutes = reference.hour * 60 + reference.minute;
    final result = <NextPassage>[];
    final seenTrips = <String>{};

    for (final t in times) {
      if (result.length >= max) break;
      if (seenTrips.contains(t.tripId)) continue;

      final waitMinutes = t.departureMinutes - nowMinutes;
      if (waitMinutes < 0) continue;

      result.add(NextPassage(
        stopId: stopId,
        minutesUntilArrival: t.arrivalMinutes - nowMinutes,
        minutesUntilDeparture: waitMinutes,
        tripId: t.tripId,
      ));
      seenTrips.add(t.tripId);
    }

    return result;
  }

  int _timeToMinutes(String time) {
    if (time.isEmpty) return -1;
    final parts = time.split(':');
    if (parts.length != 3) return -1;
    final h = int.tryParse(parts[0]) ?? -1;
    final m = int.tryParse(parts[1]) ?? -1;
    if (h < 0 || h > 23 || m < 0 || m > 59) return -1;
    return h * 60 + m;
  }

  Future<List<Map<String, String>>> _loadCsv(String path) async {
    final content = await rootBundle.loadString(path);
    final lines = const LineSplitter().convert(content.trim());
    if (lines.isEmpty) return [];

    final headers = _parseCsvLine(lines.first);
    final rows = <Map<String, String>>[];
    for (int i = 1; i < lines.length; i++) {
      final values = _parseCsvLine(lines[i]);
      if (values.length != headers.length) continue;
      final row = <String, String>{};
      for (int j = 0; j < headers.length; j++) {
        row[headers[j]] = values[j];
      }
      rows.add(row);
    }
    return rows;
  }

  List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final buf = StringBuffer();
    bool inQuotes = false;
    for (int i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        inQuotes = !inQuotes;
      } else if (c == ',' && !inQuotes) {
        result.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(c);
      }
    }
    result.add(buf.toString().trim());
    return result;
  }
}
