import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:transit_ci/app_theme.dart';
import 'package:transit_ci/screens/chauffeur/chauffeur_theme.dart';

double _contraste(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final clair = la > lb ? la : lb;
  final sombre = la > lb ? lb : la;
  return (clair + 0.05) / (sombre + 0.05);
}

void main() {
  Future<ThemeData> themeInterne(WidgetTester tester, ThemeMode mode) async {
    late ThemeData resultat;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.buildTheme(),
        darkTheme: AppTheme.buildDarkTheme(),
        themeMode: mode,
        home: ChauffeurTheme(
          child: Builder(
            builder: (context) {
              resultat = Theme.of(context);
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      ),
    );
    return resultat;
  }

  testWidgets('le parcours chauffeur reste clair en mode système sombre',
      (tester) async {
    final theme = await themeInterne(tester, ThemeMode.dark);

    expect(theme.brightness, Brightness.light);
    expect(theme.scaffoldBackgroundColor, const Color(0xFFF5F4F0));
    expect(
      theme.textTheme.bodyMedium?.color?.computeLuminance(),
      lessThan(0.2),
    );
    expect(
      theme.inputDecorationTheme.labelStyle?.color?.computeLuminance(),
      lessThan(0.6),
    );
  });

  testWidgets('le parcours chauffeur reste clair en mode système clair',
      (tester) async {
    final theme = await themeInterne(tester, ThemeMode.light);

    expect(theme.brightness, Brightness.light);
    expect(
      theme.textTheme.bodyMedium?.color?.computeLuminance(),
      lessThan(0.2),
    );
  });

  testWidgets('les actions respectent le contraste AA sur fond clair',
      (tester) async {
    final theme = await themeInterne(tester, ThemeMode.dark);
    final etats = <WidgetState>{};

    expect(
      _contraste(theme.colorScheme.primary, theme.colorScheme.onPrimary),
      greaterThanOrEqualTo(4.5),
    );

    final bouton = theme.filledButtonTheme.style!;
    final fond = bouton.backgroundColor!.resolve(etats)!;
    final texte = bouton.foregroundColor!.resolve(etats)!;
    expect(_contraste(fond, texte), greaterThanOrEqualTo(4.5));

    final lien =
        theme.textButtonTheme.style!.foregroundColor!.resolve(etats)!;
    expect(_contraste(lien, Colors.white), greaterThanOrEqualTo(4.5));

    final ongletActif =
        theme.bottomNavigationBarTheme.selectedItemColor!;
    expect(_contraste(ongletActif, Colors.white), greaterThanOrEqualTo(4.5));
  });

  testWidgets('les champs et libellés héritent de couleurs lisibles',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        theme: AppTheme.buildTheme(),
        darkTheme: AppTheme.buildDarkTheme(),
        home: const ChauffeurTheme(
          child: Scaffold(
            body: Column(
              children: [
                TextField(decoration: InputDecoration(labelText: 'Nom')),
                Text('Modifier mon profil'),
              ],
            ),
          ),
        ),
      ),
    );

    // Texte saisi : la couleur effective vient de textTheme (pas du thème sombre).
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.style.color?.computeLuminance(), lessThan(0.2));

    // Libellé de ListTile / texte simple : noir, et non blanc.
    final paragraphe =
        tester.renderObject<RenderParagraph>(find.text('Modifier mon profil'));
    expect(paragraphe.text.style?.color?.computeLuminance(), lessThan(0.2));
  });
}
