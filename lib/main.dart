import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_theme.dart';
import 'config/supabase_config.dart';
import 'services/arret_service.dart';
import 'services/offline_cache_service.dart';
import 'screens/chauffeur/chauffeur_navigation.dart';
import 'screens/chauffeur/chauffeur_theme.dart';
import 'screens/assistant/assistant_screen.dart';
import 'screens/chauffeur/login_screen.dart';
import 'screens/chauffeur/register_screen.dart';
import 'screens/home_screen.dart';
import 'screens/passager/map_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/demo_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Neutralise les logs debugPrint en build release (Android/iOS/Web).
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  debugPrint('🚀 App démarrage...');
  debugPrint('Supabase URL: ${SupabaseConfig.url}');
  debugPrint('Supabase key présente: ${SupabaseConfig.publishableKey.isNotEmpty}');

  // Cache hors ligne en premier : il doit être prêt avant tout appel réseau
  // pour que l'app puisse démarrer même sans connexion.
  await OfflineCacheService.instance.init();

  try {
    if (SupabaseConfig.isConfigured) {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.publishableKey,
      );
      debugPrint('✅ Supabase OK');
    } else {
      debugPrint(
        '⚠️ Supabase non configuré (SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY) '
        '— démarrage en mode hors ligne',
      );
    }
  } catch (e) {
    // Ne bloque pas le démarrage : les services basculeront sur le cache Hive.
    debugPrint('⚠️ Supabase.initialize a échoué, mode hors ligne: $e');
  }

  // Chargement des arrêts (44 gares) + walking edges en ARRIÈRE-PLAN, une seule
  // fois. Non bloquant : l'UI démarre immédiatement et le routing enrichit les
  // correspondances dès que le cache est prêt (échec/lenteur sans impact).
  ArretService.instance.initialize().catchError((e) {
  debugPrint('⚠️ ArretService init erreur: $e');
});

  runApp(const TransitCIApp());
}

class TransitCIApp extends StatelessWidget {
  const TransitCIApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Transit CI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(),
      darkTheme: AppTheme.buildDarkTheme(),
      initialRoute: '/',
      routes: {
        '/': (context) => const HomeScreen(),
        '/passager/map': (context) => const MapScreen(),
        '/chauffeur/login': (context) =>
            const ChauffeurTheme(child: LoginScreen()),
        '/chauffeur/register': (context) =>
            const ChauffeurTheme(child: RegisterScreen()),
        '/chauffeur/home': (context) =>
            const ChauffeurTheme(child: ChauffeurNavigation()),
        '/chauffeur': (context) =>
            const ChauffeurTheme(child: ChauffeurNavigation()),
        '/assistant': (context) => const AssistantScreen(),
        '/settings': (context) => const SettingsScreen(),
        '/demo': (context) => const DemoScreen(),
      },
      onUnknownRoute: (settings) => MaterialPageRoute(
        builder: (_) => const _PlaceholderScreen(
          title: 'Page introuvable',
          message: 'Cette route n\'existe pas encore.',
        ),
      ),
    );
  }
}

class _PlaceholderScreen extends StatelessWidget {
  const _PlaceholderScreen({
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final isNight = Theme.of(context).brightness == Brightness.dark;
    final bg = isNight ? AppTheme.darkSurface : Colors.white;
    final textColor = isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);
    final subText = isNight ? AppTheme.darkTextSecondary : Colors.grey.shade600;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(title),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.traffic_outlined,
                size: 56,
                color: Color.fromARGB(189, 255, 107, 43),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: subText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
