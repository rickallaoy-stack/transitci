import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/ligne.dart';

/// Cache local persistant (Hive) pour le mode hors ligne.
///
/// Principe : chaque requête réseau réussie est écrite dans une box Hive ;
/// si la requête échoue (pas de réseau, projet Supabase injoignable, timeout),
/// le service concerné relit la dernière version connue. L'UI est prévenue
/// via [offline] et peut afficher un bandeau « données hors ligne ».
///
/// Les valeurs sont stockées en JSON (String) pour éviter tout adapter Hive
/// généré : les modèles restent la seule source de vérité de sérialisation.
class OfflineCacheService {
  OfflineCacheService._();
  static final OfflineCacheService instance = OfflineCacheService._();

  static const String boxName = 'transit_offline_v1';
  static const String keySavedAt = 'saved_at';
  static const String keyLignesSchemaVersion = 'lignes_schema_version';

  /// Version du format JSON mis en cache pour [keyLignes].
  /// Incrémenter dès que le modèle [Ligne] gagne des champs métier (v2 :
  /// `famille` et `commune` ; v3 : `shape_id`) afin d'invalider les anciennes
  /// entrées Hive et forcer un rafraîchissement propre depuis la source.
  static const int lignesSchemaVersion = 3;

  /// Clés publiques des jeux de données mis en cache.
  static const String keyLignes = 'lignes';
  static const String keyLignesSotra = 'lignes_sotra';
  static const String keyArrets = 'arrets';
  static const String keyLigneArrets = 'ligne_arrets';

  Box<String>? _box;
  bool _ready = false;

  /// `true` dès qu'une lecture de secours a été servie depuis le cache.
  final ValueNotifier<bool> offline = ValueNotifier<bool>(false);

  /// Date de la dernière synchronisation réseau réussie (toutes données).
  final ValueNotifier<DateTime?> lastSync = ValueNotifier<DateTime?>(null);

  bool get isReady => _ready;
  bool get isOffline => offline.value;

  /// À appeler une seule fois au démarrage, après `WidgetsFlutterBinding`.
  /// N'échoue jamais : si Hive est indisponible, l'app continue sans cache.
  Future<void> init() async {
    if (_ready) return;
    try {
      await Hive.initFlutter();
      _box = await Hive.openBox<String>(boxName);
      await _invaliderLignesPerimees();
      final raw = _box?.get(keySavedAt);
      if (raw != null) lastSync.value = DateTime.tryParse(raw);
      _ready = true;
      debugPrint(
        '✅ Cache hors ligne prêt '
        '(dernière synchro: ${lastSync.value?.toIso8601String() ?? "jamais"})',
      );
    } catch (e) {
      debugPrint('⚠️ Cache hors ligne indisponible: $e');
    }
  }

  /// Variante utilisée par les tests : ouvre une box dans [path] sans passer
  /// par le plugin `path_provider` (indisponible en test unitaire).
  @visibleForTesting
  Future<void> initAt(String path, {String box = 'transit_offline_test'}) async {
    await Hive.close();
    Hive.init(path);
    _box = await Hive.openBox<String>(box);
    await _invaliderLignesPerimees();
    _ready = true;
  }

  /// Un appel réseau vient de réussir : on repasse en ligne.
  void noteOnline() {
    if (offline.value) offline.value = false;
  }

  /// Un appel réseau a échoué et le cache a été utilisé.
  void noteOffline() {
    if (!offline.value) offline.value = true;
  }

  Future<void> _invaliderLignesPerimees() async {
    final box = _box;
    if (box == null) return;
    final stored = box.get(keyLignesSchemaVersion);
    if (stored != '$lignesSchemaVersion') {
      if (box.containsKey(keyLignes)) {
        await box.delete(keyLignes);
        debugPrint(
          '🔄 Cache lignes invalidé (version "$stored" → "$lignesSchemaVersion")',
        );
      }
      await box.put(keyLignesSchemaVersion, '$lignesSchemaVersion');
    }
  }

  // ── Lignes (modèle applicatif) ──────────────────────────────────

  Future<void> saveLignes(List<Ligne> lignes) async {
    await _box?.put(keyLignesSchemaVersion, '$lignesSchemaVersion');
    await _putJson(keyLignes, lignes.map((l) => l.toJson()).toList());
  }

  List<Ligne> readLignes() {
    if (_box?.get(keyLignesSchemaVersion) != '$lignesSchemaVersion') {
      return const <Ligne>[];
    }
    final out = <Ligne>[];
    for (final row in readRows(keyLignes)) {
      try {
        final ligne = Ligne.fromJson(row);
        if (ligne.id.isEmpty) continue;
        out.add(ligne);
      } catch (_) {
        // Une entrée corrompue ne doit pas invalider tout le cache.
      }
    }
    return out;
  }

  // ── Lignes brutes (marqueurs SOTRA) ─────────────────────────────

  Future<void> saveLignesSotra(List<Map<String, dynamic>> rows) async {
    await _putJson(keyLignesSotra, rows);
  }

  List<Map<String, dynamic>> readLignesSotra() => readRows(keyLignesSotra);

  // ── Arrêts / ligne_arrets (lignes brutes PostgREST) ─────────────

  Future<void> saveRows(String key, List<Map<String, dynamic>> rows) async {
    await _putJson(key, rows);
  }

  List<Map<String, dynamic>> readRows(String key) {
    final box = _box;
    if (box == null) return const <Map<String, dynamic>>[];
    final raw = box.get(key);
    if (raw == null || raw.isEmpty) return const <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      debugPrint('⚠️ Lecture du cache "$key" impossible: $e');
      return const <Map<String, dynamic>>[];
    }
  }

  /// Vide tout le cache (déconnexion / changement de projet Supabase).
  Future<void> clear() async {
    final box = _box;
    if (box == null) return;
    await box.clear();
    lastSync.value = null;
    offline.value = false;
  }

  Future<void> _putJson(String key, Object value) async {
    final box = _box;
    if (box == null) return;
    try {
      await box.put(key, jsonEncode(value));
      final now = DateTime.now();
      await box.put(keySavedAt, now.toIso8601String());
      lastSync.value = now;
      noteOnline();
    } catch (e) {
      debugPrint('⚠️ Écriture du cache "$key" impossible: $e');
    }
  }
}
