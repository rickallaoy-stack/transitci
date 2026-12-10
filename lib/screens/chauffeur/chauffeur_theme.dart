import 'package:flutter/material.dart';

import '../../app_theme.dart';

/// Thème et jetons visuels du parcours chauffeur.
///
/// Le parcours chauffeur est volontairement clair dans les deux modes
/// système : tous les écrans partagent donc un `ThemeData` local unique.
///
/// Les écrans ne doivent plus coder de couleur, de rayon, de taille de
/// texte ou de style de bouton : ils utilisent les jetons ci-dessous ou
/// `Theme.of(context)`.
class ChauffeurTheme extends StatelessWidget {
  const ChauffeurTheme({super.key, required this.child});

  final Widget child;

  // ── Couleurs de marque ────────────────────────────────────────────────
  /// Orange de marque, réservé aux aplats décoratifs et aux teintes.
  static const Color orange = Color(0xFFFF6B2B);

  /// Orange foncé : fonds porteurs de texte blanc (5,1:1 sur blanc).
  static const Color orangeDeep = Color(0xFFC24400);

  /// Variante encore plus profonde, pour les dégradés.
  static const Color orangeDeepest = Color(0xFF9E3200);

  /// Orange lisible sur fond clair pour les liens et icônes (6,0:1).
  static const Color orangeText = Color(0xFFB23A00);

  /// Orange clair décoratif (badges, fonds d'icônes).
  static const Color orangeSoft = Color(0xFFFFA758);
  static const Color orangeTint = Color(0xFFFFEDD9);
  static const Color orangeTintAlt = Color(0xFFFFF3EA);

  static const Color danger = Color(0xFFC0392B);
  static const Color dangerSoft = Color(0xFFFDECEA);
  static const Color success = Color(0xFF2E7D32);
  static const Color warning = Color(0xFF9A5B00);

  // ── Surfaces ──────────────────────────────────────────────────────────
  static const Color background = Color(0xFFF5F4F0);
  static const Color surface = Colors.white;
  static const Color surfaceMuted = Color(0xFFF7F6F3);
  static const Color border = Color(0xFFE6E2DA);

  // ── Textes ────────────────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFF0A0A0A);
  static const Color textSecondary = Color(0xFF5A5A5A);
  static const Color textTertiary = Color(0xFF6B6B6B);
  static const Color placeholder = Color(0xFF767676);

  // ── Rayons ────────────────────────────────────────────────────────────
  static const double radiusCard = 20;
  static const double radiusField = 14;
  static const double radiusButton = 14;
  static const double radiusM = 12;
  static const double radiusIcon = 18;
  static const double radiusPill = 999;

  // ── Espacements ───────────────────────────────────────────────────────
  static const double gapXs = 4;
  static const double gapS = 8;
  static const double gapM = 12;
  static const double gapL = 16;
  static const double gapXl = 20;
  static const double gapXxl = 24;
  static const double gapHuge = 32;

  // ── Dimensions ────────────────────────────────────────────────────────
  static const double buttonHeight = 52;
  static const double iconBadgeSize = 64;
  static const double serviceButtonSize = 158;
  static const double serviceButtonInnerSize = 138;
  static const double maxFormWidth = 480;
  static const double maxContentWidth = 560;

  @override
  Widget build(BuildContext context) {
    final base = AppTheme.buildTheme();

    final scheme = ColorScheme.fromSeed(
      seedColor: orange,
      brightness: Brightness.light,
      primary: orangeDeep,
      onPrimary: Colors.white,
      primaryContainer: orangeTint,
      onPrimaryContainer: textPrimary,
      secondary: orangeText,
      onSecondary: Colors.white,
      surface: surface,
      onSurface: textPrimary,
      error: danger,
      onError: Colors.white,
      outline: border,
    );

    final baseText = base.textTheme.apply(
      bodyColor: textPrimary,
      displayColor: textPrimary,
    );

    final textTheme = baseText.copyWith(
      displaySmall: baseText.displaySmall?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1.15,
        color: textPrimary,
      ),
      headlineMedium: baseText.headlineMedium?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: textPrimary,
      ),
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: textPrimary,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      titleSmall: baseText.titleSmall?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: textSecondary,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(
        fontSize: 15,
        height: 1.45,
        color: textPrimary,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.4,
        color: textPrimary,
      ),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12,
        height: 1.35,
        color: textSecondary,
      ),
      labelLarge: baseText.labelLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      labelMedium: baseText.labelMedium?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: textSecondary,
      ),
      labelSmall: baseText.labelSmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: textTertiary,
      ),
    );

    return Theme(
      data: base.copyWith(
        brightness: Brightness.light,
        colorScheme: scheme,
        scaffoldBackgroundColor: background,
        canvasColor: background,
        cardColor: surface,
        dividerColor: border,
        textTheme: textTheme,
        primaryTextTheme: base.primaryTextTheme.apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        iconTheme: const IconThemeData(color: textTertiary, size: 20),
        appBarTheme: AppBarTheme(
          backgroundColor: background,
          foregroundColor: textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: textTheme.headlineSmall,
          iconTheme: const IconThemeData(color: textPrimary),
          actionsIconTheme: const IconThemeData(color: textPrimary),
        ),
        cardTheme: CardThemeData(
          color: surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusCard),
            side: const BorderSide(color: border),
          ),
        ),
        inputDecorationTheme: InputDecorationThemeData(
          filled: true,
          fillColor: surfaceMuted,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: gapL,
            vertical: gapL,
          ),
          labelStyle: textTheme.bodyMedium,
          floatingLabelStyle: textTheme.labelMedium?.copyWith(
            color: orangeText,
          ),
          hintStyle: textTheme.bodyMedium?.copyWith(color: placeholder),
          prefixIconColor: textTertiary,
          suffixIconColor: textTertiary,
          errorStyle: textTheme.labelSmall?.copyWith(color: danger),
          helperStyle: textTheme.labelSmall,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: border),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: orangeDeep, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: danger),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radiusField),
            borderSide: const BorderSide(color: danger, width: 1.5),
          ),
        ),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: orangeDeep,
          selectionColor: Color(0x33FF6B2B),
          selectionHandleColor: orangeDeep,
        ),
        listTileTheme: const ListTileThemeData(
          textColor: textPrimary,
          iconColor: textTertiary,
        ),
        dividerTheme: const DividerThemeData(
          color: border,
          thickness: 0.5,
          space: 0.5,
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: orangeDeep,
          linearTrackColor: surfaceMuted,
          circularTrackColor: surfaceMuted,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: const Color(0xFF2B2B2B),
          contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusField),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusCard),
          ),
          titleTextStyle: textTheme.titleLarge,
          contentTextStyle: textTheme.bodyMedium,
        ),
        dropdownMenuTheme: DropdownMenuThemeData(
          textStyle: textTheme.bodyMedium,
          menuStyle: MenuStyle(
            backgroundColor: const WidgetStatePropertyAll(surface),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radiusField),
              ),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: orangeDeep,
            foregroundColor: Colors.white,
            disabledBackgroundColor: border,
            disabledForegroundColor: textTertiary,
            minimumSize: const Size(0, buttonHeight),
            padding: const EdgeInsets.symmetric(horizontal: gapXl),
            textStyle: textTheme.labelLarge,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusButton),
            ),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: orangeDeep,
            foregroundColor: Colors.white,
            disabledBackgroundColor: border,
            disabledForegroundColor: textTertiary,
            elevation: 0,
            minimumSize: const Size(0, buttonHeight),
            padding: const EdgeInsets.symmetric(horizontal: gapXl),
            textStyle: textTheme.labelLarge,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusButton),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: orangeText,
            minimumSize: const Size(0, buttonHeight),
            padding: const EdgeInsets.symmetric(horizontal: gapXl),
            textStyle: textTheme.labelLarge,
            side: const BorderSide(color: orangeText, width: 1.2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusButton),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: orangeText,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: gapS),
            textStyle: textTheme.labelLarge?.copyWith(fontSize: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusM),
            ),
          ),
        ),
        bottomNavigationBarTheme: BottomNavigationBarThemeData(
          backgroundColor: surface,
          selectedItemColor: orangeText,
          unselectedItemColor: textTertiary,
          selectedLabelStyle: textTheme.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: textTheme.labelSmall?.copyWith(fontSize: 11),
          type: BottomNavigationBarType.fixed,
          elevation: 0,
          showUnselectedLabels: true,
        ),
      ),
      child: child,
    );
  }
}
