// lib/screens/chauffeur/login_screen.dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscure = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _isLoading = true);

    final rawEmail = _emailController.text.trim();
    final email = rawEmail.contains('@') ? rawEmail : '$rawEmail@transitci.com';

    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: _passwordController.text,
      );
      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/chauffeur/home');
    } catch (e) {
      final errorMessage = e is AuthException ? e.message : e.toString();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erreur de connexion : $errorMessage')),
      );
    }

    if (mounted) setState(() => _isLoading = false);
  }

  void _bientot(String fonctionnalite) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$fonctionnalite bientôt disponible.')),
    );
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
                  const ChauffeurHeader(
                    icon: Icons.drive_eta,
                    title: 'Transit CI Pro',
                    subtitle: 'Espace chauffeur',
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
                          'Connexion',
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapS),
                        Text(
                          'Accédez à votre espace pour démarrer votre service',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapXl),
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
                          label: 'Mot de passe',
                          controller: _passwordController,
                          icon: Icons.lock_outline,
                          hint: 'Votre mot de passe',
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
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
                        const SizedBox(height: ChauffeurTheme.gapS),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () =>
                                _bientot('La récupération du mot de passe'),
                            child: const Text('Mot de passe oublié ?'),
                          ),
                        ),
                        const SizedBox(height: ChauffeurTheme.gapM),
                        ChauffeurPrimaryButton(
                          label: 'Se connecter',
                          loading: _isLoading,
                          onPressed: _login,
                        ),
                        const SizedBox(height: ChauffeurTheme.gapXl),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                'Pas encore inscrit ?',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pushReplacementNamed(
                                context,
                                '/chauffeur/register',
                              ),
                              child: const Text('Créer un compte'),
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
