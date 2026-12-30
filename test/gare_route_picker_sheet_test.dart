import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transit_ci/models/gare.dart';
import 'package:transit_ci/models/ligne.dart';
import 'package:transit_ci/screens/home/gare_route_picker_sheet.dart';
import 'package:transit_ci/services/gtfs_shape_service.dart';
import 'package:transit_ci/services/line_preview_service.dart';

void main() {
  group('GareRoutePickerSheet (V2)', () {
    testWidgets(
      'affiche le compteur "50 lignes à moins de 200 m", défile et filtre par recherche',
      (tester) async {
        final routes = List<RouteDirectionGroup>.generate(50, (i) {
          final nom = i == 42 ? 'Adjamé Liberté ↔ Yopougon' : 'Ligne $i ↔ Plateau';
          final aller = Ligne(
            id: 'route-${i}_A',
            nom: nom,
            type: i.isEven ? TransportType.gbaka : TransportType.woroWoro,
            terminusDepart: const Arret(
              nom: 'Adjamé',
              latitude: 5.356,
              longitude: -4.017,
            ),
            terminusArrivee: Arret(
              nom: i == 42 ? 'Yopougon' : 'Plateau $i',
              latitude: 5.32,
              longitude: -4.02,
            ),
            prix: 200,
            couleurVehicule: '#00C896',
            shapeId: 'shape-$i',
          );
          final retour = Ligne(
            id: 'route-${i}_R',
            nom: nom,
            type: aller.type,
            terminusDepart: aller.terminusArrivee,
            terminusArrivee: aller.terminusDepart,
            prix: 200,
            couleurVehicule: '#00C896',
            shapeId: 'shape-${i}r',
          );
          return RouteDirectionGroup(
            routeKey: 'route-$i',
            lignes: [aller, retour],
            aller: aller,
            retour: retour,
          );
        });

        RouteDirectionGroup? selected;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GareRoutePickerSheet(
                gareNom: 'Adjamé Liberté',
                routes: routes,
                isNight: false,
                onRouteSelected: (g) => selected = g,
              ),
            ),
          ),
        );

        expect(find.text('50 lignes à moins de 200 m'), findsOneWidget);
        expect(find.textContaining('affluence'), findsNothing);
        expect(find.text('Aller · Retour'), findsWidgets);

        // Filtre insensible aux accents ("adjame" -> "Adjamé Liberté ↔ Yopougon")
        await tester.enterText(find.byType(TextField), 'yopougon');
        await tester.pumpAndSettle();

        expect(find.text('Adjamé Liberté ↔ Yopougon'), findsOneWidget);
        await tester.tap(find.text('Adjamé Liberté ↔ Yopougon'));
        await tester.pump();
        expect(selected?.routeKey, 'route-42');
      },
    );

    testWidgets(
      'désactive une ligne sans tracé exploitable avec une courte explication',
      (tester) async {
        const sotra = Ligne(
          id: 'sotra-702',
          nom: 'Bus 702',
          type: TransportType.sotra,
          terminusDepart: Arret(nom: 'Cité Eden', latitude: 5.35, longitude: -3.97),
          terminusArrivee: Arret(nom: 'La Vie', latitude: 5.3501, longitude: -3.9701),
          prix: 200,
          couleurVehicule: '#2196F3',
        );
        const group = RouteDirectionGroup(
          routeKey: 'sotra-702',
          lignes: [sotra],
        );

        var tapped = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GareRoutePickerSheet(
                gareNom: 'Cité Eden',
                routes: const [group],
                isNight: true,
                onRouteSelected: (_) => tapped = true,
              ),
            ),
          ),
        );

        expect(find.text('1 ligne à moins de 200 m'), findsOneWidget);
        expect(
          find.text('Tracé détaillé non disponible pour cette ligne SOTRA.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Bus 702'));
        await tester.pump();
        expect(tapped, isFalse);
      },
    );
  });

  group('LinePreviewV2Sheet (V2)', () {
    testWidgets(
      'charge le tracé, permet de basculer Aller/Retour et affiche "N lignes à moins de 200 m"',
      (tester) async {
        const a1 = Arret(nom: 'Adjamé', latitude: 5.356, longitude: -4.017);
        const a2 = Arret(nom: 'Carrefour la Vie', latitude: 5.349, longitude: -4.003);
        const a3 = Arret(nom: 'Riviera', latitude: 5.355, longitude: -3.975);

        const aller = Ligne(
          id: '100-1_A',
          nom: 'Adjamé ↔ Riviera',
          type: TransportType.gbaka,
          terminusDepart: a1,
          terminusArrivee: a3,
          arretsPossibles: [a2],
          prix: 200,
          couleurVehicule: '#00C896',
          shapeId: 'shape-a',
        );
        const retour = Ligne(
          id: '100-1_R',
          nom: 'Riviera ↔ Adjamé',
          type: TransportType.gbaka,
          terminusDepart: a3,
          terminusArrivee: a1,
          arretsPossibles: [a2],
          prix: 200,
          couleurVehicule: '#00C896',
          shapeId: 'shape-r',
        );

        final fakeShapes = GtfsShapeService(
          assetLoader: () async =>
              'shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence\n'
              'shape-a,5.356,-4.017,0\n'
              'shape-a,5.349,-4.003,1\n'
              'shape-a,5.355,-3.975,2\n'
              'shape-r,5.355,-3.975,0\n'
              'shape-r,5.349,-4.003,1\n'
              'shape-r,5.356,-4.017,2\n',
        );

        const group = RouteDirectionGroup(
          routeKey: '100-1',
          lignes: [aller, retour],
          aller: aller,
          retour: retour,
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LinePreviewV2Sheet(
                group: group,
                toutesLesLignes: const [aller, retour],
                isNight: false,
                shapeService: fakeShapes,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        expect(find.text('Adjamé ↔ Riviera'), findsOneWidget);
        expect(find.textContaining('3 points GPS'), findsOneWidget);
        expect(find.text('Carrefour la Vie'), findsOneWidget);
        expect(find.text('1 ligne à moins de 200 m'), findsWidgets);
        expect(find.textContaining('affluence'), findsNothing);

        // Bascule sur Retour
        await tester.tap(find.text('Retour'));
        await tester.pumpAndSettle();
        expect(find.text('Riviera ↔ Adjamé'), findsOneWidget);
      },
    );
  });
}
