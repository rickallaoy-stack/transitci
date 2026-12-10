import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_ci/app_theme.dart';
import 'package:transit_ci/screens/chauffeur/chauffeur_theme.dart';
import 'package:transit_ci/screens/chauffeur/reglages_screen.dart';

Widget _app(Widget child) {
  return MaterialApp(
    theme: AppTheme.buildTheme(),
    home: ChauffeurTheme(child: child),
  );
}

void main() {
  testWidgets('Réglages ne montre pas de flèche retour (onglet racine)',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        home: const Scaffold(body: Text('Espace passager')),
      ),
    );

    // On empile Réglages pour reproduire la pile réelle : le route peut
    // « pop », mais l'onglet racine ne doit pas afficher de retour.
    tester.state<NavigatorState>(find.byType(Navigator)).push(
          MaterialPageRoute<void>(
            builder: (_) => ChauffeurTheme(
              child: ReglagesScreen(
                profil: const {
                  'nom': 'Koffi Yao',
                  'telephone': '+2250700000000',
                  'type_vehicule': 'Gbaka',
                },
                email: 'koffi@example.com',
                onSeDeconnecter: () async {},
              ),
            ),
          ),
        );
    await tester.pumpAndSettle();

    expect(find.byType(BackButton), findsNothing);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byIcon(Icons.arrow_back_ios_new), findsNothing);
  });

  testWidgets('Réglages affiche le nom, le téléphone et le véhicule',
      (tester) async {
    await tester.pumpWidget(
      _app(
        ReglagesScreen(
          profil: const {
            'nom': 'Koffi Yao',
            'telephone': '+2250700000000',
            'type_vehicule': 'Gbaka',
          },
          email: 'koffi@example.com',
          onSeDeconnecter: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Koffi Yao'), findsOneWidget);
    expect(find.text('+2250700000000'), findsOneWidget);
    expect(find.text('Gbaka'), findsOneWidget);
    expect(find.text('KY'), findsOneWidget);
    expect(find.text('Bientôt'), findsWidgets);
  });

  testWidgets('La déconnexion demande confirmation puis appelle la garde',
      (tester) async {
    var appele = false;

    await tester.pumpWidget(
      _app(
        ReglagesScreen(
          profil: const {'nom': 'Koffi Yao'},
          email: 'koffi@example.com',
          onSeDeconnecter: () async {
            appele = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bouton = find.text('Se déconnecter');
    await tester.ensureVisible(bouton);
    await tester.pumpAndSettle();
    await tester.tap(bouton);
    await tester.pumpAndSettle();
    expect(find.text('Voulez-vous vraiment vous déconnecter ?'),
        findsOneWidget);

    await tester.tap(find.text('Déconnexion'));
    await tester.pumpAndSettle();

    expect(appele, isTrue);
  });
}
