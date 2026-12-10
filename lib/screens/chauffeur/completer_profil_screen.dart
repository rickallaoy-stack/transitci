import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/chauffeur_service.dart';
import '../../utils/phone_ci.dart';
import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

/// Écran affiché quand un compte authentifié n'a pas encore de fiche
/// `chauffeurs`. La fiche est créée ici, avec `id = auth.uid()` : c'est la
/// seule façon fiable, car au moment du signUp la session peut être absente
/// (confirmation e-mail) et la RLS refuse alors l'insertion.
class CompleterProfilScreen extends StatefulWidget {
  const CompleterProfilScreen({
    super.key,
    required this.onProfilCree,
    required this.email,
  });

  final VoidCallback onProfilCree;
  final String email;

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
    final theme = Theme.of(context);
    final email = widget.email;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: ChauffeurContent(
            maxWidth: ChauffeurTheme.maxFormWidth,
            padding: const EdgeInsets.symmetric(
              horizontal: ChauffeurTheme.gapL,
              vertical: ChauffeurTheme.gapXl,
            ),
            child: ChauffeurCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ChauffeurHeader(
                    icon: Icons.badge_outlined,
                    title: 'Compléter mon profil',
                    subtitle: email.isEmpty
                        ? 'Reliez votre compte à une fiche chauffeur.'
                        : 'Compte : $email',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      ChauffeurTheme.gapXl,
                      ChauffeurTheme.gapXxl,
                      ChauffeurTheme.gapXl,
                      ChauffeurTheme.gapXl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Vos informations',
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapS),
                        Text(
                          'Ces informations servent à identifier votre véhicule '
                          'et à publier votre position sur la carte.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapXl),
                        ChauffeurField(
                          label: 'Nom complet',
                          controller: _nomController,
                          icon: Icons.person_outline,
                          hint: 'Ex. Koffi Yao',
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        ChauffeurField(
                          label: 'Téléphone',
                          controller: _telephoneController,
                          icon: Icons.phone_outlined,
                          hint: '+225 07 00 00 00 00',
                          helperText: 'Format : +225 suivi de 10 chiffres',
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.telephoneNumber],
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        ChauffeurDropdownField<String>(
                          label: 'Type de véhicule',
                          value: _typeVehicule,
                          icon: Icons.directions_car_outlined,
                          items: _types
                              .map((t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(t),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _typeVehicule = v);
                            }
                          },
                        ),
                        if (_erreur != null) ...[
                          const SizedBox(height: ChauffeurTheme.gapM),
                          Text(
                            _erreur!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: ChauffeurTheme.gapXl),
                        ChauffeurPrimaryButton(
                          label: 'Créer ma fiche chauffeur',
                          loading: _enregistrement,
                          onPressed: _enregistrer,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapS),
                        TextButton(
                          onPressed:
                              _enregistrement ? null : _seDeconnecter,
                          child: const Text('Se déconnecter'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
