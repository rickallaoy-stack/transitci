import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_ci/app_theme.dart';
import 'package:transit_ci/models/trajet.dart';
import 'package:transit_ci/screens/navigation/navigation_bottom_panel.dart';

const _segmentPiedDepart = Segment(
  type: TypeSegment.piedVersGare,
  deLatitude: 5.35,
  deLongitude: -4.00,
  versLatitude: 5.36,
  versLongitude: -4.01,
  dureeMinutes: 3,
  prix: 0,
  description: 'Marchez vers la gare',
);

const _segmentGbaka = Segment(
  type: TypeSegment.transport,
  deLatitude: 5.36,
  deLongitude: -4.01,
  versLatitude: 5.40,
  versLongitude: -4.05,
  dureeMinutes: 20,
  prix: 500,
  description: 'Prenez le Gbaka direction Adjamé',
  conseil: 'Demandez au chauffeur de vous déposer à la gare',
);

const _segmentWoro = Segment(
  type: TypeSegment.transport,
  deLatitude: 5.40,
  deLongitude: -4.05,
  versLatitude: 5.42,
  versLongitude: -4.08,
  dureeMinutes: 10,
  prix: 300,
  description: 'Correspondance Woro-Woro',
);

const _segmentPiedArrivee = Segment(
  type: TypeSegment.piedVersDest,
  deLatitude: 5.42,
  deLongitude: -4.08,
  versLatitude: 5.43,
  versLongitude: -4.09,
  dureeMinutes: 4,
  prix: 0,
  description: 'Marchez jusqu\'à destination',
);

/// Trajet avec une correspondance (2 segments en transport).
const _trajetAvecCorrespondance = Trajet(
  segments: [
    _segmentPiedDepart,
    _segmentGbaka,
    _segmentWoro,
    _segmentPiedArrivee,
  ],
  dureeTotal: 37,
  prixTotal: 800,
  score: 0.9,
  resume: 'Gbaka → Woro-Woro',
);

/// Trajet direct (aucune correspondance).
const _trajetDirect = Trajet(
  segments: [
    _segmentPiedDepart,
    _segmentGbaka,
    _segmentPiedArrivee,
  ],
  dureeTotal: 27,
  prixTotal: 500,
  score: 0.95,
  resume: 'Gbaka',
);

void main() {
  late DraggableScrollableController controller;

  setUp(() {
    controller = DraggableScrollableController();
  });

  tearDown(() {
    controller.dispose();
  });

  Future<void> pumpPanneau(
    WidgetTester tester, {
    Trajet trajet = _trajetAvecCorrespondance,
    VoidCallback? onNextStep,
    Size taille = const Size(400, 800),
    bool isNight = false,
  }) async {
    tester.view.physicalSize = taille;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(
                child: ColoredBox(color: Color(0xFFE0E0E0)),
              ),
              Positioned.fill(
                child: NavigationBottomPanel(
                  controller: controller,
                  trajet: trajet,
                  segmentActif: 1,
                  isNavigating: true,
                  isNight: isNight,
                  accent: const Color(0xFFFF6B2B),
                  hasArrived: false,
                  nextInstruction: 'Tournez à droite',
                  remainingMinutes: 12,
                  remainingMeters: 3200,
                  onNextStep: onNextStep ?? () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('le panneau démarre replié à 12 % de l\'écran', (tester) async {
    await pumpPanneau(tester);

    expect(controller.size, closeTo(0.12, 0.002));
    expect(find.text('Étapes du trajet'), findsNothing);
  });

  testWidgets('un tap sur la poignée déplie le panneau à 35 %',
      (tester) async {
    await pumpPanneau(tester);

    await tester.tap(find.byKey(const ValueKey('navigation-panel-handle')));
    await tester.pumpAndSettle();

    expect(controller.size, closeTo(0.35, 0.002));
    expect(find.text('Total'), findsOneWidget);
  });

  testWidgets('un second tap replie le panneau', (tester) async {
    await pumpPanneau(tester);

    final poignee = find.byKey(const ValueKey('navigation-panel-handle'));
    await tester.tap(poignee);
    await tester.pumpAndSettle();
    expect(controller.size, closeTo(0.35, 0.002));

    await tester.tap(poignee);
    await tester.pumpAndSettle();
    expect(controller.size, closeTo(0.12, 0.002));
  });

  testWidgets('le panneau affiche le prix et masque la tuile Durée',
      (tester) async {
    await pumpPanneau(tester, trajet: _trajetAvecCorrespondance);

    await tester.tap(find.byKey(const ValueKey('navigation-panel-handle')));
    await tester.pumpAndSettle();

    expect(find.text('800 FCFA'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Durée'), findsNothing);
  });

  testWidgets('la ligne correspondances est masquée quand elle vaut 0',
      (tester) async {
    await pumpPanneau(tester, trajet: _trajetDirect);

    await tester.tap(find.byKey(const ValueKey('navigation-panel-handle')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Corresp'), findsNothing);
    expect(find.text('500 FCFA'), findsOneWidget);
  });

  testWidgets('la ligne correspondances apparaît quand elle existe',
      (tester) async {
    await pumpPanneau(tester, trajet: _trajetAvecCorrespondance);

    await tester.tap(find.byKey(const ValueKey('navigation-panel-handle')));
    await tester.pumpAndSettle();

    expect(find.text('Corresp.'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('les étapes du trajet sont listées', (tester) async {
    await pumpPanneau(tester, trajet: _trajetAvecCorrespondance);

    controller.animateTo(
      NavigationBottomPanel.maxSizeFor(800),
      duration: const Duration(milliseconds: 100),
      curve: Curves.linear,
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Marchez vers la gare'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('navigation-step-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-step-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-step-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('navigation-step-3')), findsOneWidget);
    expect(find.text('Marchez vers la gare'), findsOneWidget);
    expect(find.text('Correspondance Woro-Woro'), findsOneWidget);
  });

  testWidgets('la hauteur maximale reste sous 80 % de l\'écran',
      (tester) async {
    expect(NavigationBottomPanel.maxSizeFor(800), closeTo(0.775, 0.001));
    expect(NavigationBottomPanel.maxSizeFor(200),
        NavigationBottomPanel.expandedSize);
    expect(NavigationBottomPanel.maxSizeFor(0),
        NavigationBottomPanel.expandedSize);
  });

  testWidgets('le bouton Étape suivante déclenche le callback',
      (tester) async {
    var appels = 0;
    await pumpPanneau(
      tester,
      onNextStep: () => appels++,
    );

    controller.animateTo(
      NavigationBottomPanel.maxSizeFor(800),
      duration: const Duration(milliseconds: 100),
      curve: Curves.linear,
    );
    await tester.pumpAndSettle();

    final bouton = find.text('Étape suivante');
    await tester.ensureVisible(bouton);
    await tester.pumpAndSettle();
    await tester.tap(bouton);
    await tester.pumpAndSettle();

    expect(appels, 1);
  });

  testWidgets('aucun débordement à 400 px ni à 1200 px', (tester) async {
    for (final taille in const [
      Size(400, 800),
      Size(1200, 800),
    ]) {
      controller = DraggableScrollableController();
      await pumpPanneau(tester, taille: taille);

      controller.animateTo(
        NavigationBottomPanel.maxSizeFor(taille.height),
        duration: const Duration(milliseconds: 100),
        curve: Curves.linear,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Total'), findsOneWidget);
    }
  });

  testWidgets('le mode nuit utilise les surfaces sombres', (tester) async {
    await pumpPanneau(tester, isNight: true);

    final fond = find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == AppTheme.darkBg,
    );
    expect(fond, findsOneWidget);
  });
}
