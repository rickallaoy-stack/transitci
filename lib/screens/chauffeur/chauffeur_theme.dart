import 'package:flutter/material.dart';

import '../../app_theme.dart';

/// Thème clair dédié au parcours chauffeur.
///
/// `MaterialApp` n'a pas de `themeMode` : il suit la luminosité du système
/// (`ThemeMode.system`). Les écrans chauffeur utilisent des fonds clairs
/// fixes (`Colors.white`, `#F5F4F0`) mais laissaient textes, labels et champs
/// hériter du thème sombre : d'où le texte blanc sur fond blanc.
///
/// Ce thème local rétablit des couleurs sombres pour tout le parcours, sans
/// dépendre des couleurs codées en dur écran par écran.
class ChauffeurTheme extends StatelessWidget {
  const ChauffeurTheme({super.key, required this.child});

  final Widget child;

  static const Color _texte = Color(0xFF0A0A0A);
  static const Color _texteSecondaire = Color(0xFF5A5A5A);
  static const Color _indice = Color(0xFF8A8A8A);
  static const Color _fondChamp = Color(0xFFF7F6F3);

  @override
  Widget build(BuildContext context) {
    final base = AppTheme.buildTheme();

    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: const Color(0xFFF5F4F0),
        textTheme: base.textTheme.apply(
          bodyColor: _texte,
          displayColor: _texte,
        ),
        primaryTextTheme: base.primaryTextTheme.apply(
          bodyColor: _texte,
          displayColor: _texte,
        ),
        iconTheme: const IconThemeData(color: _texteSecondaire),
        inputDecorationTheme: InputDecorationThemeData(
          filled: true,
          fillColor: _fondChamp,
          labelStyle: const TextStyle(color: _texteSecondaire),
          hintStyle: const TextStyle(color: _indice),
          floatingLabelStyle: const TextStyle(color: AppTheme.primary),
          prefixIconColor: _texteSecondaire,
          suffixIconColor: _texteSecondaire,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
          ),
        ),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: AppTheme.primary,
          selectionColor: Color(0x33FF6B2B),
          selectionHandleColor: AppTheme.primary,
        ),
        listTileTheme: const ListTileThemeData(
          textColor: _texte,
          iconColor: _texteSecondaire,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF2B2B2B),
          contentTextStyle: TextStyle(color: Colors.white),
        ),
        dialogTheme: const DialogThemeData(
          backgroundColor: Colors.white,
          titleTextStyle: TextStyle(
            color: _texte,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
          contentTextStyle: TextStyle(color: _texteSecondaire, fontSize: 14),
        ),
        dropdownMenuTheme: const DropdownMenuThemeData(
          textStyle: TextStyle(color: _texte),
        ),
      ),
      child: child,
    );
  }
}
