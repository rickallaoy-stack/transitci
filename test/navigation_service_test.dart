import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'package:transit_ci/models/trajet.dart';
import 'package:transit_ci/services/navigation_service.dart';

void main() {
  late NavigationService service;

  const segments = [
    Segment(
      type: TypeSegment.piedVersGare,
      deLatitude: 5.3500,
      deLongitude: -4.0000,
      versLatitude: 5.3530,
      versLongitude: -4.0000,
      dureeMinutes: 4,
      prix: 0,
      description: 'Marche vers Gare Nord',
    ),
    Segment(
      type: TypeSegment.transport,
      deLatitude: 5.3530,
      deLongitude: -4.0000,
      versLatitude: 5.3730,
      versLongitude: -4.0000,
      dureeMinutes: 7,
      prix: 300,
      description: 'Prends Woro-Woro direction Cocody',
      arretMontee: 'Gare Nord',
      arretDescente: 'Cocody',
    ),
    Segment(
      type: TypeSegment.piedVersDest,
      deLatitude: 5.3730,
      deLongitude: -4.0000,
      versLatitude: 5.3750,
      versLongitude: -4.0000,
      dureeMinutes: 3,
      prix: 0,
      description: 'Marche vers Sococé',
    ),
  ];

  const route = [
    LatLng(5.3500, -4.0000),
    LatLng(5.3515, -4.0000),
    LatLng(5.3530, -4.0000),
    LatLng(5.3630, -4.0000),
    LatLng(5.3730, -4.0000),
    LatLng(5.3750, -4.0000),
  ];

  setUp(() {
    service = NavigationService();
    service.resetForTest();
    service.configure(
      destination: const LatLng(5.3750, -4.0000),
      routePoints: route,
      segments: segments,
      initialSegmentIndex: 0,
    );
  });

  tearDown(() {
    service.resetForTest();
  });

  test('computeBearing renvoie les 4 points cardinaux', () {
    expect(
      NavigationService.computeBearing(
        const LatLng(5.35, -4.00),
        const LatLng(5.36, -4.00),
      ),
      closeTo(0, 1),
    );
    expect(
      NavigationService.computeBearing(
        const LatLng(5.35, -4.00),
        const LatLng(5.35, -3.99),
      ),
      closeTo(90, 1),
    );
    expect(
      NavigationService.computeBearing(
        const LatLng(5.36, -4.00),
        const LatLng(5.35, -4.00),
      ),
      closeTo(180, 1),
    );
    expect(
      NavigationService.computeBearing(
        const LatLng(5.35, -3.99),
        const LatLng(5.35, -4.00),
      ),
      closeTo(270, 1),
    );
  });

  test('calcule un cap sur le tracé quand le GPS ne fournit pas de heading', () {
    final snap = service.processPoint(const LatLng(5.3500, -4.0000));
    expect(snap.bearing, isNotNull);
    expect(snap.bearing!, closeTo(0, 2));
    expect(snap.activeSegmentIndex, 0);
  });

  test('avance automatiquement d\'étape à l\'approche de la gare', () {
    final start = service.processPoint(const LatLng(5.3500, -4.0000));
    expect(start.activeSegmentIndex, 0);

    // Arrivé à la gare de montée (5.3530, -4.0000) → passe en transport (index 1)
    final atStation = service.processPoint(const LatLng(5.3530, -4.0000));
    expect(atStation.activeSegmentIndex, 1);
    expect(atStation.nextInstruction, contains('Woro-Woro'));

    // Arrivé à l'arrêt de descente (5.3730, -4.0000) → passe en marche finale (index 2)
    final atDropOff = service.processPoint(const LatLng(5.3730, -4.0000));
    expect(atDropOff.activeSegmentIndex, 2);
    expect(atDropOff.hasArrived, isFalse);

    // Arrivé à destination
    final atDest = service.processPoint(const LatLng(5.3750, -4.0000));
    expect(atDest.hasArrived, isTrue);
    expect(atDest.remainingMinutes, 0);
  });

  test('l\'ETA tient compte de la vitesse transport vs marche', () {
    // Au début du segment transport (~2.2 km en Woro-Woro + 3 min de marche finale)
    // devrait être ~10 min, et non ~35 min à 4 km/h.
    final snap = service.processPoint(const LatLng(5.3530, -4.0000));
    expect(snap.activeSegmentIndex, 1);
    expect(snap.remainingMinutes, inInclusiveRange(7, 13));
  });

  test('startSimulation parcourt le tracé jusqu\'à l\'arrivée', () async {
    final snapshots = await service
        .startSimulation(
          tick: const Duration(milliseconds: 5),
          targetSteps: 6,
        )
        .toList();

    expect(snapshots, isNotEmpty);
    expect(snapshots.first.activeSegmentIndex, 0);
    expect(snapshots.last.hasArrived, isTrue);
    expect(snapshots.last.activeSegmentIndex, 2);
    expect(service.isSimulating, isFalse);
  });
}
