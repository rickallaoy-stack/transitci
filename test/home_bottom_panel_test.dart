import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_ci/screens/home/home_bottom_panel.dart';

void main() {
  late DraggableScrollableController controller;

  setUp(() {
    controller = DraggableScrollableController();
  });

  tearDown(() {
    controller.dispose();
  });

  Future<void> pumpPanel(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    bool isNight = false,
    bool canSearch = false,
    bool hasCurrentPosition = true,
    void Function(String nom, double lat, double lon)? onDestinationSelected,
    ValueChanged<bool>? onSearchActiveChanged,
    VoidCallback? onGo,
  }) async {
    tester.view.physicalSize = size;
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
                child: HomeBottomPanel(
                  key: ValueKey('${size.width}x${size.height}'),
                  controller: controller,
                  isNight: isNight,
                  canSearch: canSearch,
                  hasCurrentPosition: hasCurrentPosition,
                  onReportProblem: () {},
                  onAddStop: () {},
                  onDestinationSelected:
                      onDestinationSelected ?? (_, __, ___) {},
                  onGo: onGo,
                  onSearchActiveChanged: onSearchActiveChanged,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
      'cliquer une suggestion reste fonctionnel même si le TextField perd le focus (cas Web)',
      (tester) async {
    String? selectedNom;
    double? selectedLat;
    double? selectedLon;
    final activeStates = <bool>[];

    await pumpPanel(
      tester,
      size: const Size(1280, 720),
      onDestinationSelected: (nom, lat, lon) {
        selectedNom = nom;
        selectedLat = lat;
        selectedLon = lon;
      },
      onSearchActiveChanged: activeStates.add,
    );

    await tester.tap(find.byKey(const ValueKey('search-destination-field')));
    await tester.pumpAndSettle();

    expect(activeStates, [true]);
    expect(find.text('Lieux populaires'), findsOneWidget);
    expect(find.text('Sococé'), findsOneWidget);

    // Simule un blur navigateur avant le tap sur la suggestion (cause du bug Web).
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    // La liste doit rester ouverte et cliquable malgré la perte de focus.
    expect(find.text('Sococé'), findsOneWidget);

    await tester.tap(find.text('Sococé'));
    await tester.pumpAndSettle();

    expect(selectedNom, 'Sococé');
    expect(selectedLat, isNotNull);
    expect(selectedLon, isNotNull);
    expect(activeStates.last, isFalse);
  });

  testWidgets('valider au clavier (Entrée) sélectionne le premier résultat',
      (tester) async {
    String? selectedNom;

    await pumpPanel(
      tester,
      size: const Size(1280, 720),
      onDestinationSelected: (nom, _, __) => selectedNom = nom,
    );

    final field = find.byKey(const ValueKey('search-destination-field'));
    await tester.tap(field);
    await tester.pumpAndSettle();

    await tester.enterText(field, 'Bingerville');
    await tester.pumpAndSettle();

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(selectedNom, 'Bingerville');
  });

  testWidgets('le bouton Fermer quitte proprement le mode recherche',
      (tester) async {
    final activeStates = <bool>[];

    await pumpPanel(
      tester,
      size: const Size(1280, 720),
      onSearchActiveChanged: activeStates.add,
    );

    await tester.tap(find.byKey(const ValueKey('search-destination-field')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-search-close')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-search-close')));
    await tester.pumpAndSettle();

    expect(activeStates, [true, false]);
    expect(find.text('Lieux populaires'), findsNothing);
    expect(find.byKey(const ValueKey('home-search-close')), findsNothing);
  });

  testWidgets('le panneau est centré et limité en largeur sur grand écran Web',
      (tester) async {
    await pumpPanel(tester, size: const Size(1280, 720));

    final sheetBox = tester.getSize(find.byType(DraggableScrollableSheet));
    expect(sheetBox.width, lessThanOrEqualTo(HomeBottomPanel.maxDesktopWidth));
    expect(tester.takeException(), isNull);
  });

  testWidgets('aucun débordement sur mobile (400x800) ni sur Web (1280x720)',
      (tester) async {
    for (final size in const [Size(400, 800), Size(1280, 720)]) {
      controller = DraggableScrollableController();
      await pumpPanel(tester, size: size);

      await tester.tap(find.byKey(const ValueKey('home-panel-toggle')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('search-destination-field')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('le bouton principal ouvre la recherche si aucune destination',
      (tester) async {
    var searchOpened = false;

    await pumpPanel(
      tester,
      size: const Size(400, 800),
      canSearch: false,
      onSearchActiveChanged: (active) => searchOpened = active,
    );

    await tester.ensureVisible(find.text('Choisis ta destination'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choisis ta destination'));
    await tester.pumpAndSettle();

    expect(searchOpened, isTrue);
    expect(find.text('Lieux populaires'), findsOneWidget);
  });

  testWidgets(
      'redimensionner le viewport ne déclenche pas setState during build',
      (tester) async {
    await pumpPanel(tester, size: const Size(400, 800));
    await tester.tap(find.byKey(const ValueKey('home-panel-toggle')));
    await tester.pumpAndSettle();

    // Simule un changement de taille (clavier / rotation) qui notifie le
    // DraggableScrollableController pendant la phase de layout.
    tester.view.physicalSize = const Size(400, 520);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
