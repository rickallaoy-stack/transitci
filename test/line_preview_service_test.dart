import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/services/gtfs_loader.dart';
import 'package:transit_ci/services/gtfs_shape_service.dart';
import 'package:transit_ci/services/line_preview_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GtfsShapeService — parsing à la demande (CRLF, BOM, concurrence, retry)', () {
    test('gère BOM UTF-8, fins de ligne CRLF, ordre shape_pt_sequence et shape_id absent',
        () async {
      // BOM UTF-8 (\uFEFF) + CRLF (\r\n) + séquence volontairement non triée
      const crlfWithBom =
          '\uFEFF"shape_id","shape_pt_lat","shape_pt_lon","shape_pt_sequence","shape_dist_traveled"\r\n'
          '"shape-A","5.3510","-4.0110","2","200"\r\n'
          '"shape-A","5.3500","-4.0100","0","0"\r\n'
          '"shape-A","5.3520","-4.0120","1","100"\r\n'
          '"shape-B","5.3600","-4.0200","0","0"\r\n'
          '"shape-B","5.3650","-4.0250","1","500"\r\n';

      final service = GtfsShapeService(
        assetLoader: () async => crlfWithBom,
      );

      final ptsA = await service.getShapePoints('shape-A');
      expect(ptsA, isNotNull);
      expect(ptsA, hasLength(3));
      expect(ptsA![0].latitude, closeTo(5.3500, 1e-6));
      expect(ptsA[1].latitude, closeTo(5.3520, 1e-6));
      expect(ptsA[2].latitude, closeTo(5.3510, 1e-6));

      final ptsB = await service.getShapePoints('shape-B');
      expect(ptsB, hasLength(2));

      // shape_id absent / vide / nul -> null propre
      expect(await service.getShapePoints('shape-INCONNU'), isNull);
      expect(await service.getShapePoints(''), isNull);
      expect(await service.getShapePoints(null), isNull);
    });

    test('deux clics rapprochés partagent le même Future (un seul chargement)',
        () async {
      var loadCalls = 0;
      final completer = Completer<String>();
      final service = GtfsShapeService(
        assetLoader: () {
          loadCalls++;
          return completer.future;
        },
      );

      final f1 = service.getShapePoints('s1');
      final f2 = service.getShapePoints('s2');
      expect(loadCalls, 1);

      completer.complete(
        'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n'
        's1,5.35,-4.01,0\n'
        's1,5.36,-4.02,1\n'
        's2,5.37,-4.03,0\n'
        's2,5.38,-4.04,1\n',
      );

      final results = await Future.wait([f1, f2]);
      expect(loadCalls, 1);
      expect(results[0], hasLength(2));
      expect(results[1], hasLength(2));
    });

    test('permet de réessayer proprement après un échec de chargement',
        () async {
      var attempts = 0;
      final service = GtfsShapeService(
        assetLoader: () async {
          attempts++;
          if (attempts == 1) {
            throw StateError('erreur réseau temporaire');
          }
          return 'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n'
              's1,5.35,-4.01,0\n'
              's1,5.36,-4.02,1\n';
        },
      );

      await expectLater(
        service.getShapePoints('s1'),
        throwsA(isA<StateError>()),
      );
      expect(service.isIndexed, isFalse);

      final pts = await service.getShapePoints('s1');
      expect(attempts, 2);
      expect(pts, hasLength(2));
      expect(service.isIndexed, isTrue);
    });

    test('repli sur les arrêts ordonnés quand shape_id est absent du fichier',
        () async {
      final service = GtfsShapeService(
        assetLoader: () async =>
            'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n'
            'autre,5.35,-4.01,0\n'
            'autre,5.36,-4.02,1\n',
      );
      const ligne = Ligne(
        id: 'gbaka_1_A',
        nom: 'Adjamé ↔ Cocody',
        type: TransportType.gbaka,
        terminusDepart: Arret(nom: 'Adjamé', latitude: 5.353, longitude: -4.015),
        terminusArrivee: Arret(nom: 'Riviera', latitude: 5.355, longitude: -3.975),
        arretsPossibles: [
          Arret(nom: 'Carrefour la Vie', latitude: 5.349, longitude: -4.003),
        ],
        prix: 200,
        couleurVehicule: '#00C896',
        shapeId: 'shape-absent',
      );

      final result = await service.chargerTraceLigne(ligne);
      expect(result.disponible, isTrue);
      expect(result.source, SourceTraceLigne.arretsOrdonnes);
      expect(result.points, hasLength(3));
    });

    test('charge un vrai tracé depuis assets/gtfs/shapes.txt via GtfsLoader',
        () async {
      await GtfsLoader.instance.initialize();
      final avecShape = GtfsLoader.instance.lignes
          .where((l) => l.shapeId != null && l.shapeId!.isNotEmpty)
          .toList();
      expect(avecShape.length, greaterThanOrEqualTo(960));

      final service = GtfsShapeService();
      final result = await service.chargerTraceLigne(avecShape.first);
      expect(result.disponible, isTrue);
      expect(result.source, SourceTraceLigne.gtfsShape);
      expect(result.points.length, greaterThanOrEqualTo(2));
      expect(service.indexedShapeCount, 963);
      expect(service.lastIndexTotalMs, isNotNull);
      expect(service.lastIndexMaxSliceMs, isNotNull);
    });
  });

  group('LinePreviewService — routes distinctes, arrêts principaux et SOTRA', () {
    test('compte les correspondances par route distincte (aller+retour = 1 ligne) et libellé "N lignes"',
        () {
      const a1 = Arret(nom: 'Départ', latitude: 5.3500, longitude: -4.0100);
      const hub = Arret(nom: 'Carrefour la Vie', latitude: 5.3486, longitude: -4.0027);
      const a3 = Arret(nom: 'Arrivée', latitude: 5.3550, longitude: -3.9750);

      const route1Aller = Ligne(
        id: 'route-1_A',
        nom: 'Route 1',
        type: TransportType.woroWoro,
        terminusDepart: a1,
        terminusArrivee: a3,
        arretsPossibles: [hub],
        prix: 300,
        couleurVehicule: '#FF6B2B',
      );
      const route1Retour = Ligne(
        id: 'route-1_R',
        nom: 'Route 1 (retour)',
        type: TransportType.woroWoro,
        terminusDepart: a3,
        terminusArrivee: a1,
        arretsPossibles: [hub],
        prix: 300,
        couleurVehicule: '#FF6B2B',
      );
      // Deuxième route distincte (aussi en aller + retour) passant à 40 m du hub.
      const hubQuai2 = Arret(nom: 'La Vie', latitude: 5.3489, longitude: -4.0027);
      const route2Aller = Ligne(
        id: 'route-2_A',
        nom: 'Route 2',
        type: TransportType.gbaka,
        terminusDepart: Arret(nom: 'Autre', latitude: 5.38, longitude: -4.02),
        terminusArrivee: Arret(nom: 'Fin', latitude: 5.30, longitude: -3.99),
        arretsPossibles: [hubQuai2],
        prix: 200,
        couleurVehicule: '#00C896',
      );
      const route2Retour = Ligne(
        id: 'route-2_R',
        nom: 'Route 2 (retour)',
        type: TransportType.gbaka,
        terminusDepart: Arret(nom: 'Fin', latitude: 5.30, longitude: -3.99),
        terminusArrivee: Arret(nom: 'Autre', latitude: 5.38, longitude: -4.02),
        arretsPossibles: [hubQuai2],
        prix: 200,
        couleurVehicule: '#00C896',
      );

      const corpus = [route1Aller, route1Retour, route2Aller, route2Retour];
      final principaux = LinePreviewService.extraireArretsPrincipaux(
        route1Aller,
        toutesLesLignes: corpus,
      );

      expect(principaux, hasLength(3));
      // Départ : uniquement route-1 (A+R comptés pour 1 seule ligne).
      expect(principaux[0].estTerminus, isTrue);
      expect(principaux[0].nbLignes, 1);
      expect(principaux[0].libelleCorrespondances, '1 ligne à moins de 200 m');
      // Hub : route-1 + route-2 (4 directions, mais exactement 2 routes distinctes).
      expect(principaux[1].arret.nom, 'Carrefour la Vie');
      expect(principaux[1].nbLignes, 2);
      expect(principaux[1].libelleCorrespondances, '2 lignes à moins de 200 m');
      expect(
        principaux[1].libelleCorrespondances.toLowerCase().contains('affluence'),
        isFalse,
      );
    });

    test('désactive le tracé pour une ligne SOTRA sans shapeId ni arrêts intermédiaires',
        () async {
      const bus702 = Ligne(
        id: 'sotra-702',
        nom: 'Bus 702',
        type: TransportType.sotra,
        terminusDepart: Arret(nom: 'Cité Eden', latitude: 5.3500, longitude: -3.9700),
        terminusArrivee: Arret(nom: 'La Vie', latitude: 5.35005, longitude: -3.97002),
        prix: 200,
        couleurVehicule: '#2196F3',
      );

      expect(LinePreviewService.aTraceExploitable(bus702), isFalse);
      expect(LinePreviewService.raisonTraceIndisponible(bus702), isNotNull);

      var loaderCalled = false;
      final shapeService = GtfsShapeService(
        assetLoader: () async {
          loaderCalled = true;
          return '';
        },
      );
      final trace = await shapeService.chargerTraceLigne(bus702);
      expect(trace.disponible, isFalse);
      expect(trace.source, SourceTraceLigne.indisponible);
      expect(loaderCalled, isFalse); // Ne charge même pas shapes.txt inutilement.
    });

    test('calculerBounds englobe tous les points du tracé', () {
      final bounds = LinePreviewService.calculerBounds(const [
        LatLng(5.31, -4.02),
        LatLng(5.36, -3.95),
        LatLng(5.34, -4.00),
      ]);
      expect(bounds, isNotNull);
      expect(bounds!.southwest.latitude, closeTo(5.31, 1e-6));
      expect(bounds.southwest.longitude, closeTo(-4.02, 1e-6));
      expect(bounds.northeast.latitude, closeTo(5.36, 1e-6));
      expect(bounds.northeast.longitude, closeTo(-3.95, 1e-6));
      expect(LinePreviewService.calculerBounds(const []), isNull);
    });

    test('regrouperRoutesPourGare regroupe aller/retour par routeKey et désactive SOTRA sans tracé',
        () {
      const hub = Arret(nom: 'Adjamé Liberté', latitude: 5.3560, longitude: -4.0170);
      const gbakaA = Ligne(
        id: '101-201_A',
        nom: 'Adjamé ↔ Cocody',
        type: TransportType.gbaka,
        terminusDepart: hub,
        terminusArrivee: Arret(nom: 'Cocody', latitude: 5.3500, longitude: -3.9800),
        prix: 200,
        couleurVehicule: '#00C896',
        shapeId: 'shape-101-a',
      );
      const gbakaR = Ligne(
        id: '101-201_R',
        nom: 'Cocody ↔ Adjamé',
        type: TransportType.gbaka,
        terminusDepart: Arret(nom: 'Cocody', latitude: 5.3500, longitude: -3.9800),
        terminusArrivee: hub,
        prix: 200,
        couleurVehicule: '#00C896',
        shapeId: 'shape-101-r',
      );
      const sotraSansTrace = Ligne(
        id: 'sotra-28',
        nom: 'Bus 28',
        type: TransportType.sotra,
        terminusDepart: Arret(nom: 'Adjamé', latitude: 5.3563, longitude: -4.0172),
        terminusArrivee: Arret(nom: 'Riviera', latitude: 5.3530, longitude: -3.9730),
        prix: 200,
        couleurVehicule: '#2196F3',
      );
      const loin = Ligne(
        id: '999-999_A',
        nom: 'Port-Bouët ↔ Koumassi',
        type: TransportType.woroWoro,
        terminusDepart: Arret(nom: 'Port-Bouët', latitude: 5.2500, longitude: -3.9300),
        terminusArrivee: Arret(nom: 'Koumassi', latitude: 5.2900, longitude: -3.9500),
        prix: 300,
        couleurVehicule: '#FF6B2B',
        shapeId: 'shape-999',
      );

      final groupes = LinePreviewService.regrouperRoutesPourGare(
        latitude: hub.latitude,
        longitude: hub.longitude,
        ligneIds: const ['101-201_A'],
        toutesLesLignes: const [sotraSansTrace, gbakaA, gbakaR, loin],
      );

      expect(groupes, hasLength(2));
      // Exploitable triée en premier
      expect(groupes[0].routeKey, '101-201');
      expect(groupes[0].aAllerEtRetour, isTrue);
      expect(groupes[0].aTraceExploitable, isTrue);
      expect(groupes[0].raisonIndisponible, isNull);

      // SOTRA sans tracé désactivée avec explication
      expect(groupes[1].routeKey, 'sotra-28');
      expect(groupes[1].aAllerEtRetour, isFalse);
      expect(groupes[1].aTraceExploitable, isFalse);
      expect(groupes[1].raisonIndisponible, isNotNull);
    });
  });
}
