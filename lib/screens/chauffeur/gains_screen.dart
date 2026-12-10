import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class GainsScreen extends StatefulWidget {
  const GainsScreen({super.key, this.revision = 0});

  /// Incrémenté par la garde quand l'onglet est sélectionné.
  final int revision;

  @override
  State<GainsScreen> createState() => _GainsScreenState();
}

class _GainsScreenState extends State<GainsScreen> {
  final supabase = Supabase.instance.client;
  bool _chargement = true;
  String? _erreur;
  List<Map<String, dynamic>> _trajets = [];
  double _totalSemaine = 0;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void didUpdateWidget(covariant GainsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision) {
      _charger();
    }
  }

  Future<void> _charger() async {
    if (mounted) {
      setState(() {
        _chargement = true;
        _erreur = null;
      });
    }
    try {
      final chauffeurId = supabase.auth.currentUser?.id;
      if (chauffeurId == null) {
        if (mounted) {
          setState(() {
            _trajets = [];
            _totalSemaine = 0;
          });
        }
        return;
      }
      final ilYA7Jours = DateTime.now().subtract(const Duration(days: 7));

      final data = await supabase
          .from('trajets_historique')
          .select('*, lignes(nom)')
          .eq('chauffeur_id', chauffeurId)
          .eq('statut', 'termine')
          .gte('created_at', ilYA7Jours.toIso8601String())
          .order('created_at', ascending: false);

      final trajets = List<Map<String, dynamic>>.from(data);
      final total = trajets.fold<double>(
        0,
        (somme, t) =>
            somme + ((t['montant'] as num?)?.toDouble() ?? 0),
      );

      if (!mounted) return;
      setState(() {
        _trajets = trajets;
        _totalSemaine = total;
      });
    } catch (e) {
      debugPrint('Erreur chargement gains: $e');
      if (mounted) {
        setState(() => _erreur = 'Impossible de charger vos gains.');
      }
    }
    if (mounted) setState(() => _chargement = false);
  }

  String _formaterDate(String iso) {
    final date = DateTime.parse(iso).toLocal();
    final jours = [
      'Lundi',
      'Mardi',
      'Mercredi',
      'Jeudi',
      'Vendredi',
      'Samedi',
      'Dimanche',
    ];
    final jour = jours[date.weekday - 1];
    final heure =
        '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    return '$jour, $heure';
  }

  @override
  Widget build(BuildContext context) {
    return ChauffeurRootScaffold(
      title: 'Mes gains',
      body: _chargement
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _charger,
              child: ListView(
                children: [
                  ChauffeurContent(
                    maxWidth: ChauffeurTheme.maxContentWidth,
                    padding: const EdgeInsets.all(ChauffeurTheme.gapL),
                    child: _erreur != null
                        ? ChauffeurCard(
                            child: ChauffeurEmptyState(
                              icon: Icons.cloud_off_outlined,
                              message: _erreur!,
                              actionLabel: 'Réessayer',
                              onAction: _charger,
                            ),
                          )
                        : _buildContenu(),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildContenu() {
    final theme = Theme.of(context);
    final onPrimary = theme.colorScheme.onPrimary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                ChauffeurTheme.orangeDeep,
                ChauffeurTheme.orangeDeepest,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(ChauffeurTheme.radiusCard),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Total des 7 derniers jours',
                style: theme.textTheme.bodySmall?.copyWith(color: onPrimary),
              ),
              const SizedBox(height: ChauffeurTheme.gapS),
              Text(
                '${_totalSemaine.toStringAsFixed(0)} F',
                style: theme.textTheme.displaySmall?.copyWith(
                  color: onPrimary,
                ),
              ),
              const SizedBox(height: ChauffeurTheme.gapXs),
              Text(
                '${_trajets.length} trajets effectués',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: onPrimary.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: ChauffeurTheme.gapXl),
        Text('Historique', style: theme.textTheme.titleSmall),
        const SizedBox(height: ChauffeurTheme.gapS),
        if (_trajets.isEmpty)
          const ChauffeurCard(
            child: ChauffeurEmptyState(
              icon: Icons.receipt_long_outlined,
              message: 'Aucun trajet enregistré cette semaine',
            ),
          )
        else
          ..._trajets.map((trajet) {
            final ligne = trajet['lignes'] as Map<String, dynamic>?;
            final montant = (trajet['montant'] as num?)?.toDouble() ?? 0;

            return Padding(
              padding: const EdgeInsets.only(bottom: ChauffeurTheme.gapS),
              child: ChauffeurCard(
                padding: const EdgeInsets.all(ChauffeurTheme.gapM),
                radius: ChauffeurTheme.radiusField,
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: ChauffeurTheme.orangeTint,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.directions_car_outlined,
                        size: 16,
                        color: ChauffeurTheme.orangeDeep,
                      ),
                    ),
                    const SizedBox(width: ChauffeurTheme.gapM),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ligne?['nom'] as String? ?? 'Ligne inconnue',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: ChauffeurTheme.gapXs),
                          Text(
                            _formaterDate(trajet['created_at'] as String),
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: ChauffeurTheme.gapS),
                    Text(
                      '+${montant.toStringAsFixed(0)}F',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: ChauffeurTheme.orangeDeep,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
