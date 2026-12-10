import 'package:flutter/material.dart';

import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class ReglagesScreen extends StatelessWidget {
  const ReglagesScreen({
    super.key,
    required this.profil,
    required this.email,
    required this.onSeDeconnecter,
  });

  final Map<String, dynamic>? profil;
  final String email;
  final Future<void> Function() onSeDeconnecter;

  Future<void> _deconnexion(BuildContext context) async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Se déconnecter'),
        content: const Text('Voulez-vous vraiment vous déconnecter ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Déconnexion'),
          ),
        ],
      ),
    );

    if (confirme == true) {
      await onSeDeconnecter();
    }
  }

  String _initiales(String? nom) {
    final source = (nom?.trim().isNotEmpty ?? false)
        ? nom!.trim()
        : email.trim();
    if (source.isEmpty) return '??';
    final parties =
        source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parties.length >= 2) {
      return (parties[0][0] + parties[1][0]).toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nom = (profil?['nom'] as String?)?.trim();
    final telephone = (profil?['telephone'] as String?)?.trim();
    final typeVehicule =
        (profil?['type_vehicule'] as String?)?.trim();
    final afficheNom = (nom?.isNotEmpty ?? false) ? nom! : 'Mon profil';

    return ChauffeurRootScaffold(
      title: 'Réglages',
      body: ListView(
        children: [
          ChauffeurContent(
            maxWidth: ChauffeurTheme.maxContentWidth,
            padding: const EdgeInsets.all(ChauffeurTheme.gapL),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChauffeurCard(
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: ChauffeurTheme.orangeDeep,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _initiales(nom),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: ChauffeurTheme.gapM),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              afficheNom,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (email.isNotEmpty) ...[
                              const SizedBox(height: ChauffeurTheme.gapXs),
                              Text(
                                email,
                                style: theme.textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            if (telephone != null &&
                                telephone.isNotEmpty) ...[
                              const SizedBox(height: ChauffeurTheme.gapXs),
                              Text(
                                telephone,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                            if (typeVehicule != null &&
                                typeVehicule.isNotEmpty) ...[
                              const SizedBox(height: ChauffeurTheme.gapS),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: ChauffeurTag(label: typeVehicule),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: ChauffeurTheme.gapXl),
                const ChauffeurSection(
                  title: 'Compte',
                  children: [
                    ChauffeurOption(
                      icon: Icons.person_outline,
                      label: 'Modifier mon profil',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                    ChauffeurOption(
                      icon: Icons.directions_car_outlined,
                      label: 'Mon véhicule',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                    ChauffeurOption(
                      icon: Icons.lock_outline,
                      label: 'Changer le mot de passe',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                  ],
                ),
                const SizedBox(height: ChauffeurTheme.gapL),
                const ChauffeurSection(
                  title: 'Préférences',
                  children: [
                    ChauffeurOption(
                      icon: Icons.notifications_outlined,
                      label: 'Notifications',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                    ChauffeurOption(
                      icon: Icons.language_outlined,
                      label: 'Langue',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                  ],
                ),
                const SizedBox(height: ChauffeurTheme.gapL),
                const ChauffeurSection(
                  title: 'Support',
                  children: [
                    ChauffeurOption(
                      icon: Icons.help_outline,
                      label: 'Centre d\'aide',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                    ChauffeurOption(
                      icon: Icons.info_outline,
                      label: 'À propos de Transit CI',
                      trailing: ChauffeurTag(label: 'Bientôt'),
                    ),
                  ],
                ),
                const SizedBox(height: ChauffeurTheme.gapXxl),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _deconnexion(context),
                    icon: const Icon(Icons.logout, size: 18),
                    label: const Text('Se déconnecter'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
