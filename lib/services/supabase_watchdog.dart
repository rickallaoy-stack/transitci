import 'dart:async';
import 'package:flutter/foundation.dart';

class SupabaseWatchdog {
  SupabaseWatchdog._();
  static final SupabaseWatchdog instance = SupabaseWatchdog._();

  static const Duration _staleThreshold = Duration(minutes: 5);

  final Map<String, DateTime> _lastSuccess = {};
  final Map<String, int> _consecutiveFailures = {};

  StreamController<Map<String, bool>>? _streamController;
  Stream<Map<String, bool>> get stream =>
      _streamController?.stream ?? const Stream.empty();

  void recordSuccess(String source) {
    _lastSuccess[source] = DateTime.now();
    _consecutiveFailures[source] = 0;
    _notifyListeners();
  }

  void recordFailure(String source) {
    _consecutiveFailures[source] =
        (_consecutiveFailures[source] ?? 0) + 1;
    _notifyListeners();
  }

  bool isStale(String source) {
    final last = _lastSuccess[source];
    if (last == null) return true;
    return DateTime.now().difference(last) > _staleThreshold;
  }

  int consecutiveFailures(String source) =>
      _consecutiveFailures[source] ?? 0;

  Map<String, bool> get snapshot =>
      Map.fromEntries(_lastSuccess.keys.map((s) => MapEntry(s, isStale(s))));

  void reset(String source) {
    _lastSuccess.remove(source);
    _consecutiveFailures.remove(source);
    _notifyListeners();
  }

  void _notifyListeners() {
    _streamController?.add(snapshot);
  }

  void startListening() {
    _streamController ??= StreamController<Map<String, bool>>.broadcast();
  }

  void dispose() {
    _streamController?.close();
    _streamController = null;
  }
}
