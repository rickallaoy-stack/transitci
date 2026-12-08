import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/chauffeur_service.dart';
import 'completer_profil_screen.dart';
import 'home_screen.dart';
import 'stats_screen.dart';
import 'gains_screen.dart';
import 'reglages_screen.dart';
import 'login_screen.dart';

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
  StreamSubscription<AuthState>? _authSubscription;
  final ChauffeurService _service = ChauffeurService();

  _EtatChauffeur _etat = _EtatChauffeur.chargement;
  String? _erreur;

  final List<Widget> _ecrans = const [
    HomeScreen(),
    StatsScreen(),
    GainsScreen(),
    ReglagesScreen(),
  ];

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
      setState(() => _etat = _EtatChauffeur.nonConnecte);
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
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    setState(() => _etat = _EtatChauffeur.nonConnecte);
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
        return CompleterProfilScreen(onProfilCree: _verifierAcces);

      case _EtatChauffeur.erreur:
        return _buildErreur();

      case _EtatChauffeur.pret:
        return _buildApplication();
    }
  }

  Widget _buildErreur() {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F4F0),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_outlined,
                    size: 46, color: Colors.black38),
                const SizedBox(height: 12),
                const Text(
                  'Impossible de vérifier votre profil chauffeur.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  _erreur ?? 'Erreur inconnue',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _verifierAcces,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF6B00),
                  ),
                  child: const Text('Réessayer'),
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
    );
  }

  Widget _buildApplication() {
    return Scaffold(
      body: IndexedStack(
        index: _indexActuel,
        children: _ecrans,
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.black12, width: 0.5)),
        ),
        child: BottomNavigationBar(
          currentIndex: _indexActuel,
          onTap: (index) => setState(() => _indexActuel = index),
          type: BottomNavigationBarType.fixed,
          selectedItemColor: const Color(0xFFFF6B00),
          unselectedItemColor: Colors.black38,
          backgroundColor: Colors.white,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          elevation: 0,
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
