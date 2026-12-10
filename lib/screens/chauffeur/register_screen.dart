import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/phone_ci.dart';
import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;
  bool _obscure = true;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final rawEmail = _emailController.text.trim();
    final pass = _passwordController.text;

    if (name.isEmpty || (phone.isEmpty && rawEmail.isEmpty) || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Remplissez tous les champs obligatoires'),
      ));
      return;
    }

    // Téléphone ivoirien : normalisé en +225XXXXXXXXXX s'il est fourni.
    final telephone = phone.isEmpty ? null : PhoneCI.normaliser(phone);
    if (phone.isNotEmpty && telephone == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(PhoneCI.messageErreur)),
      );
      return;
    }

    final email = rawEmail.isEmpty
        ? '${telephone ?? phone}@transitci.com'
        : rawEmail;

    setState(() => _loading = true);
    late String message;
    bool success = false;
    try {
      // Inscription par e-mail ou par téléphone.
      final res = rawEmail.isNotEmpty
          ? await Supabase.instance.client.auth.signUp(
              email: email,
              password: pass,
            )
          : await Supabase.instance.client.auth.signUp(
              phone: telephone!,
              password: pass,
            );

      final user = res.user;
      if (user == null) {
        message = 'Inscription impossible : le compte n\'a pas été créé.';
      } else if (res.session == null) {
        message = 'Inscription réussie. Vérifiez votre e-mail ou SMS, '
            'puis connectez-vous.';
        success = true;
      } else {
        message = 'Inscription réussie ! Vous pouvez vous connecter.';
        success = true;
      }

      // La fiche `chauffeurs` est volontairement créée au premier login
      // (id = auth.uid()), et non ici : quand la confirmation e-mail est
      // active, il n'y a pas encore de session et la RLS refuserait l'insert.
    } on AuthException catch (e) {
      message = e.message;
    } catch (e) {
      message = 'Inscription impossible : $e';
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Inscription : $message')),
    );
    if (success) {
      Navigator.pushReplacementNamed(context, '/chauffeur/login');
    }
    setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
                    icon: Icons.person_add_alt_1,
                    title: 'Devenir partenaire',
                    subtitle: 'Rejoignez Transit CI dès aujourd\'hui',
                    leading: IconButton(
                      tooltip: 'Retour à la connexion',
                      icon: const Icon(Icons.arrow_back_ios_new),
                      color: theme.colorScheme.onPrimary,
                      onPressed: () => Navigator.pushReplacementNamed(
                        context,
                        '/chauffeur/login',
                      ),
                    ),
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
                        ChauffeurField(
                          label: 'Nom complet',
                          controller: _nameController,
                          icon: Icons.person_outline,
                          hint: 'Ex. Koffi Yao',
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        ChauffeurField(
                          label: 'Adresse e-mail',
                          controller: _emailController,
                          icon: Icons.email_outlined,
                          hint: 'chauffeur@transitci.com',
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        ChauffeurField(
                          label: 'Numéro de téléphone',
                          controller: _phoneController,
                          icon: Icons.phone_outlined,
                          hint: '+225 07 00 00 00 00',
                          helperText: 'Format : +225 suivi de 10 chiffres',
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.telephoneNumber],
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        ChauffeurField(
                          label: 'Mot de passe',
                          controller: _passwordController,
                          icon: Icons.lock_outline,
                          hint: 'Choisissez un mot de passe',
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.newPassword],
                          suffix: IconButton(
                            tooltip: _obscure
                                ? 'Afficher le mot de passe'
                                : 'Masquer le mot de passe',
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                        const SizedBox(height: ChauffeurTheme.gapXxl),
                        ChauffeurPrimaryButton(
                          label: 'Créer mon compte',
                          loading: _loading,
                          onPressed: _register,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapL),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'Déjà inscrit ?',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pushReplacementNamed(
                                context,
                                '/chauffeur/login',
                              ),
                              child: const Text('Se connecter'),
                            ),
                          ],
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
