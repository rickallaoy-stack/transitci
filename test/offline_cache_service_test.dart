import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/services/offline_cache_service.dart';

void main() {
  final cache = OfflineCacheService.instance;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('transit_cache_test');
    await cache.initAt(tempDir.path);
  });

  tearDown(() async {
    await cache.clear();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('lignes : aller-retour JSON via Hive', () async {
    const ligne = Ligne(
      id: 'ligne-test',
      nom: 'Adjamé → Cocody',
      type: TransportType.gbaka,
      terminusDepart: Arret(nom: 'Adjamé', latitude: 5.36, longitude: -4.02),
      terminusArrivee: Arret(nom: 'Cocody', latitude: 5.34, longitude: -3.99),
      arretsPossibles: [
        Arret(nom: 'Plateau', latitude: 5.32, longitude: -4.01),
      ],
      prix: 300,
      couleurVehicule: 'vert',
      conseil: 'Test',
    );

    await cache.saveLignes(const [ligne]);

    final restored = cache.readLignes();
    expect(restored, hasLength(1));
    final l = restored.single;
    expect(l.id, 'ligne-test');
    expect(l.nom, 'Adjamé → Cocody');
    expect(l.type, TransportType.gbaka);
    expect(l.prix, 300);
    expect(l.terminusDepart.latitude, closeTo(5.36, 1e-9));
    expect(l.arretsPossibles, hasLength(1));
    expect(l.arretsPossibles.single.nom, 'Plateau');
    expect(cache.lastSync.value, isNotNull);
    expect(cache.isOffline, isFalse);
  });

  test('lignes SOTRA brutes : aller-retour', () async {
    final rows = <Map<String, dynamic>>[
      {
        'id': 'sotra-1',
        'nom': 'Marcory → Plateau',
        'lat_depart': 5.30,
        'lon_depart': -3.97,
        'prix': 200,
      },
    ];

    await cache.saveLignesSotra(rows);

    final restored = cache.readLignesSotra();
    expect(restored, hasLength(1));
    expect(restored.single['id'], 'sotra-1');
    expect(restored.single['lat_depart'], 5.30);
  });

  test('rows génériques + drapeau hors ligne', () async {
    await cache.saveRows(OfflineCacheService.keyArrets, [
      {
        'id': 'arret-1',
        'nom': 'Adjamé Gare',
        'latitude': 5.35,
        'longitude': -4.02,
      },
    ]);

    cache.noteOffline();
    expect(cache.isOffline, isTrue);

    final restored =
        cache.readRows(OfflineCacheService.keyArrets);
    expect(restored, hasLength(1));
    expect(restored.single['nom'], 'Adjamé Gare');

    // Une synchronisation réussie repasse l'app en ligne.
    await cache.saveRows(OfflineCacheService.keyArrets, const []);
    expect(cache.isOffline, isFalse);
  });

  test('cache vide renvoie des listes vides', () {
    expect(cache.readLignes(), isEmpty);
    expect(cache.readLignesSotra(), isEmpty);
    expect(cache.readRows('inconnu'), isEmpty);
  });
}
