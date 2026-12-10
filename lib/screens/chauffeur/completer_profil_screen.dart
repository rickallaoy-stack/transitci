import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/chauffeur_service.dart';
import '../../utils/phone_ci.dart';

/// Écran affiché quand un compte authentifié n'a pas encore de fiche
/// `chauffeurs`. La fiche est créée ici, avec `id = auth.uid()` : c'est la
/// seule façon fiable, car au moment du signUp la session peut être absente
/// (confirmation e-mail) et la RLS refuse alors l'insertion.
class CompleterProfilScreen extends StatefulWidget {
  const CompleterProfilScreen({super.key, required this.onProfilCree});

  final VoidCallback onProfilCree;

  @override
  State<CompleterProfilScreen> createState() => _CompleterProfilScreenState();
}

class _CompleterProfilScreenState extends State<CompleterProfilScreen> {
  final _nomController = TextEditingController();
  final _telephoneController = TextEditingController();
  final _service = ChauffeurService();

  String _typeVehicule = 'Gbaka';
  bool _enregistrement = false;
  String? _erreur;

  static const _types = ['Gbaka', 'Woro-Woro', 'SOTRA', 'Yango'];

  @override
  void dispose() {
    _nomController.dispose();
    _telephoneController.dispose();
    super.dispose();
  }

  Future<void> _enregistrer() async {
    final nom = _nomController.text.trim();
    final telephone = PhoneCI.normaliser(_telephoneController.text);

    if (nom.isEmpty) {
      setState(() => _erreur = 'Le nom est obligatoire.');
      return;
    }
    if (telephone == null) {
      setState(() => _erreur = PhoneCI.messageErreur);
      return;
    }

    setState(() {
      _enregistrement = true;
      _erreur = null;
    });

    try {
      await _service.creerProfilChauffeur(
        nom: nom,
        telephone: telephone,
        typeVehicule: _typeVehicule,
      );
      if (!mounted) return;
      widget.onProfilCree();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() {
        _erreur = e.code == '23505'
            ? 'Ce numéro de téléphone est déjà utilisé par un autre compte.'
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erreur = 'Création impossible : $e');
    } finally {
      if (mounted) setState(() => _enregistrement = false);
    }
  }

  Future<void> _seDeconnecter() async {
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    Navigator.pushNamedAndRemoveUntil(
      context,
      '/chauffeur/login',
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFFF5F4F0),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black12, width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.badge_outlined,
                      size: 44, color: Color(0xFFFF6B00)),
                  const SizedBox(height: 12),
                  const Text(
                    'Compléter mon profil chauffeur',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0A0A0A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    email.isEmpty
                        ? 'Votre compte doit être relié à une fiche chauffeur '
                            'avant de pouvoir publier votre position.'
                        : 'Compte : $email',
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _nomController,
                    textInputAction: TextInputAction.next,
                    decoration: _decoration('Nom complet'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _telephoneController,
                    keyboardType: TextInputType.phone,
                    decoration: _decoration('Téléphone (ex. +225 07 00 00 00)'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _typeVehicule,
                    decoration: _decoration('Type de véhicule'),
                    items: _types
                        .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _typeVehicule = v);
                    },
                  ),
                  if (_erreur != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _erreur!,
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFFD32F2F)),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _enregistrement ? null : _enregistrer,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF6B00),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _enregistrement
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Créer ma fiche chauffeur'),
                  ),
                  TextButton(
                    onPressed: _enregistrement ? null : _seDeconnecter,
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

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: const Color(0xFFF7F6F3),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );
  }
}
