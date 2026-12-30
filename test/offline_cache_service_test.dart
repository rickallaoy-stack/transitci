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

  test('lignes T1 : famille et commune conservées, anciennes entrées v1 invalidées', () async {
    const ligne = Ligne(
      id: 'woro-pb',
      nom: 'Marché Port-Bouët ↔ Vridi',
      type: TransportType.woroWoro,
      terminusDepart: Arret(nom: 'Marché', latitude: 5.26, longitude: -3.93),
      terminusArrivee: Arret(nom: 'Vridi', latitude: 5.25, longitude: -3.99),
      prix: 300,
      couleurVehicule: '#1779C2',
      famille: FamilleTaxiPartage.communautaire,
      commune: 'Port-Bouët',
    );

    await cache.saveLignes(const [ligne]);
    final raw = cache.readRows(OfflineCacheService.keyLignes).single;
    expect(raw.containsKey('places'), isFalse);

    final restored = cache.readLignes();
    expect(restored.single.famille, FamilleTaxiPartage.communautaire);
    expect(restored.single.commune, 'Port-Bouët');
    expect(restored.single.places, 4);

    // Simule un ancien cache v1 (sans clé de version ni famille/commune).
    await Hive.close();
    Hive.init(tempDir.path);
    final box = await Hive.openBox<String>('transit_offline_test');
    await box.delete(OfflineCacheService.keyLignesSchemaVersion);
    await box.put(
      OfflineCacheService.keyLignes,
      '[{"id":"old","nom":"Ancienne","type":"woro_woro","depart":{"nom":"A","latitude":5.3,"longitude":-4.0},"arrivee":{"nom":"B","latitude":5.31,"longitude":-4.01},"prix":300}]',
    );
    await box.close();

    // La ré-initialisation invalide les anciennes lignes v1.
    await cache.initAt(tempDir.path);
    expect(cache.readLignes(), isEmpty);
  });

  test('lignes V1 (v3) : shapeId conservé et cache v2 invalidé automatiquement', () async {
    const ligne = Ligne(
      id: 'gtfs-route-1_A',
      nom: 'Adjamé ↔ Bingerville',
      type: TransportType.gbaka,
      terminusDepart: Arret(nom: 'Adjamé', latitude: 5.35, longitude: -4.01),
      terminusArrivee: Arret(nom: 'Bingerville', latitude: 5.35, longitude: -3.89),
      prix: 200,
      couleurVehicule: '#1779C2',
      shapeId: '102822-10178669',
    );

    await cache.saveLignes(const [ligne]);
    final restored = cache.readLignes();
    expect(restored.single.shapeId, '102822-10178669');
    expect(OfflineCacheService.lignesSchemaVersion, 3);

    // Simule un ancien cache v2 (avec version = "2" et sans shape_id).
    await Hive.close();
    Hive.init(tempDir.path);
    final box = await Hive.openBox<String>('transit_offline_test');
    await box.put(OfflineCacheService.keyLignesSchemaVersion, '2');
    await box.put(
      OfflineCacheService.keyLignes,
      '[{"id":"v2_A","nom":"Ligne v2","type":"gbaka","depart":{"nom":"A","latitude":5.3,"longitude":-4.0},"arrivee":{"nom":"B","latitude":5.31,"longitude":-4.01},"prix":200,"famille":"inconnue","commune":null}]',
    );
    await box.close();

    // La ré-initialisation en v3 doit invalider le cache v2 et basculer en "3".
    await cache.initAt(tempDir.path);
    expect(cache.readLignes(), isEmpty);
  });
}
