import 'package:flutter/material.dart';

import '../../services/chauffeur_service.dart';
import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, this.revision = 0});

  /// Incrémenté par la garde quand l'onglet est sélectionné.
  final int revision;

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  final ChauffeurService _service = ChauffeurService();
  bool _chargement = true;
  String? _erreur;

  int _trajetsAujourdhui = 0;
  double _gainsAujourdhui = 0;
  double _noteMoyenne = 0;
  int _nombreAvis = 0;
  int _tempsActifMinutes = 0;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  @override
  void didUpdateWidget(covariant StatsScreen oldWidget) {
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
      final stats = await _service.recupererStatsJour();
      final note = await _service.recupererNoteMoyenne();
      final temps = await _service.recupererTempsActifMinutes();

      if (!mounted) return;
      setState(() {
        _trajetsAujourdhui = stats['nombre_trajets'] as int;
        _gainsAujourdhui = (stats['gains_jour'] as num).toDouble();
        _noteMoyenne = (note['note_moyenne'] as num).toDouble();
        _nombreAvis = note['nombre_avis'] as int;
        _tempsActifMinutes = temps;
      });
    } catch (e) {
      debugPrint('Erreur chargement stats: $e');
      if (mounted) {
        setState(() => _erreur = 'Impossible de charger vos statistiques.');
      }
    }
    if (mounted) setState(() => _chargement = false);
  }

  String _formaterTempsActif() {
    final heures = _tempsActifMinutes ~/ 60;
    final minutes = _tempsActifMinutes % 60;
    if (heures == 0) return '${minutes}min';
    return '${heures}h${minutes.toString().padLeft(2, '0')}';
  }

  String _formatNumber(dynamic value, {int fractionDigits = 0}) {
    if (value == null) return '';
    if (value is num) return value.toStringAsFixed(fractionDigits);
    if (value is String) {
      final parsed = double.tryParse(value.replaceAll(',', '.'));
      if (parsed != null) return parsed.toStringAsFixed(fractionDigits);
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return ChauffeurRootScaffold(
      title: 'Statistiques',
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
    final aucunTrajet = _trajetsAujourdhui == 0 &&
        _gainsAujourdhui == 0 &&
        _tempsActifMinutes == 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _carteStat(
                icone: Icons.payments_outlined,
                couleur: ChauffeurTheme.orangeDeep,
                label: 'Gains aujourd\'hui',
                valeur:
                    '${_formatNumber(_gainsAujourdhui, fractionDigits: 0)} F',
              ),
            ),
            const SizedBox(width: ChauffeurTheme.gapM),
            Expanded(
              child: _carteStat(
                icone: Icons.local_taxi_outlined,
                couleur: ChauffeurTheme.orangeText,
                label: 'Trajets',
                valeur: '$_trajetsAujourdhui',
              ),
            ),
          ],
        ),
        const SizedBox(height: ChauffeurTheme.gapM),
        Row(
          children: [
            Expanded(
              child: _carteStat(
                icone: Icons.access_time,
                couleur: ChauffeurTheme.success,
                label: 'Temps actif',
                valeur: _formaterTempsActif(),
              ),
            ),
            const SizedBox(width: ChauffeurTheme.gapM),
            Expanded(
              child: _carteStat(
                icone: Icons.star_border,
                couleur: ChauffeurTheme.warning,
                label: 'Note moyenne',
                valeur: _noteMoyenne > 0
                    ? _formatNumber(_noteMoyenne, fractionDigits: 1)
                    : '—',
                sousTexte: '$_nombreAvis avis',
              ),
            ),
          ],
        ),
        const SizedBox(height: ChauffeurTheme.gapXl),
        ChauffeurCard(
          child: _buildRevenuMoyen(context),
        ),
        if (aucunTrajet) ...[
          const SizedBox(height: ChauffeurTheme.gapM),
          const ChauffeurCard(
            child: ChauffeurEmptyState(
              icon: Icons.insights_outlined,
              message: 'Aucun trajet aujourd\'hui — vos statistiques '
                  'apparaîtront après votre premier trajet.',
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRevenuMoyen(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Revenu moyen par trajet', style: theme.textTheme.bodySmall),
        const SizedBox(height: ChauffeurTheme.gapS),
        Text(
          _trajetsAujourdhui > 0
              ? '${_formatNumber(_gainsAujourdhui / _trajetsAujourdhui, fractionDigits: 0)} F'
              : '— F',
          style: theme.textTheme.headlineSmall,
        ),
      ],
    );
  }

  Widget _carteStat({
    required IconData icone,
    required Color couleur,
    required String label,
    required String valeur,
    String? sousTexte,
  }) {
    final theme = Theme.of(context);

    return ChauffeurCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 18, color: couleur),
          const SizedBox(height: ChauffeurTheme.gapS),
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: ChauffeurTheme.gapXs),
          Text(valeur, style: theme.textTheme.headlineSmall),
          if (sousTexte != null) ...[
            const SizedBox(height: ChauffeurTheme.gapXs),
            Text(sousTexte, style: theme.textTheme.labelSmall),
          ],
        ],
      ),
    );
  }
}
