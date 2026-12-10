import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/chauffeur_service.dart';
import 'chauffeur_theme.dart';
import 'completer_profil_screen.dart';
import 'gains_screen.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'reglages_screen.dart';
import 'stats_screen.dart';
import 'widgets/chauffeur_ui.dart';

/// Garde d'accès de l'espace chauffeur.
///
/// 1. Auth : une session Supabase est obligatoire.
/// 2. Rôle : une fiche `chauffeurs` doit exister pour `auth.uid()`.
///    Sans elle, l'utilisateur est un simple compte (passager, admin…)
///    et les écritures seraient de toute façon refusées par la FK/RLS.
enum _EtatChauffeur { chargement, nonConnecte, profilManquant, pret, erreur }

class ChauffeurNavigation extends StatefulWidget {
  const ChauffeurNavigation({super.key});

  @override
  State<ChauffeurNavigation> createState() => _ChauffeurNavigationState();
}

class _ChauffeurNavigationState extends State<ChauffeurNavigation> {
  int _indexActuel = 0;
  int _revisionStats = 0;
  int _revisionGains = 0;

  StreamSubscription<AuthState>? _authSubscription;
  final ChauffeurService _service = ChauffeurService();

  _EtatChauffeur _etat = _EtatChauffeur.chargement;
  String? _erreur;
  Map<String, dynamic>? _profil;
  String _email = '';

  @override
  void initState() {
    super.initState();
    _verifierAcces();
    _authSubscription =
        Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      if (mounted) _verifierAcces();
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _verifierAcces() async {
    final auth = Supabase.instance.client.auth;

    if (auth.currentSession == null) {
      if (!mounted) return;
      setState(() {
        _profil = null;
        _email = '';
        _etat = _EtatChauffeur.nonConnecte;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _etat = _EtatChauffeur.chargement;
        _erreur = null;
      });
    }

    try {
      final profil = await _service.profilChauffeur();
      if (!mounted) return;
      setState(() {
        _profil = profil;
        _email = auth.currentUser?.email ?? '';
        _etat = profil == null
            ? _EtatChauffeur.profilManquant
            : _EtatChauffeur.pret;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _etat = _EtatChauffeur.erreur;
        _erreur = e.toString();
      });
    }
  }

  Future<void> _seDeconnecter() async {
    // Supprime la position live et clôt les sessions AVANT signOut :
    // après la déconnexion, la RLS interdit toute écriture.
    await _service.arreterProprement();
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    setState(() {
      _profil = null;
      _email = '';
      _etat = _EtatChauffeur.nonConnecte;
    });
  }

  void _changerOnglet(int index) {
    setState(() {
      _indexActuel = index;
      if (index == 1) _revisionStats++;
      if (index == 2) _revisionGains++;
    });
  }

  @override
  Widget build(BuildContext context) {
    switch (_etat) {
      case _EtatChauffeur.chargement:
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );

      case _EtatChauffeur.nonConnecte:
        return const LoginScreen();

      case _EtatChauffeur.profilManquant:
        return CompleterProfilScreen(
          onProfilCree: _verifierAcces,
          email: _email,
        );

      case _EtatChauffeur.erreur:
        return _buildErreur();

      case _EtatChauffeur.pret:
        return _buildApplication();
    }
  }

  Widget _buildErreur() {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ChauffeurContent(
            maxWidth: ChauffeurTheme.maxFormWidth,
            child: ChauffeurCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_outlined,
                    size: 46,
                    color: ChauffeurTheme.textTertiary,
                  ),
                  const SizedBox(height: ChauffeurTheme.gapM),
                  Text(
                    'Impossible de vérifier votre profil chauffeur.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: ChauffeurTheme.gapS),
                  Text(
                    _erreur ?? 'Erreur inconnue',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: ChauffeurTheme.gapL),
                  ChauffeurPrimaryButton(
                    label: 'Réessayer',
                    onPressed: _verifierAcces,
                  ),
                  TextButton(
                    onPressed: _seDeconnecter,
                    child: const Text('Se déconnecter'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildApplication() {
    final ecrans = [
      HomeScreen(nom: _profil?['nom'] as String?),
      StatsScreen(revision: _revisionStats),
      GainsScreen(revision: _revisionGains),
      ReglagesScreen(
        profil: _profil,
        email: _email,
        onSeDeconnecter: _seDeconnecter,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _indexActuel,
        children: ecrans,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: ChauffeurTheme.border, width: 0.5),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _indexActuel,
          onTap: _changerOnglet,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'Accueil',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.bar_chart_outlined),
              activeIcon: Icon(Icons.bar_chart),
              label: 'Stats',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.account_balance_wallet_outlined),
              activeIcon: Icon(Icons.account_balance_wallet),
              label: 'Gains',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.settings_outlined),
              activeIcon: Icon(Icons.settings),
              label: 'Réglages',
            ),
          ],
        ),
      ),
    );
  }
}
