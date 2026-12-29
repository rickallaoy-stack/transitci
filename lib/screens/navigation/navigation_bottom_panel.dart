import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../app_theme.dart';
import '../../core/theme/explorer_theme.dart';
import '../../models/trajet.dart';

/// Panneau d'itinéraire de la navigation passager.
///
/// Il est volontairement autonome (aucune dépendance à MapLibre) pour rester
/// testable : l'écran de navigation lui passe uniquement les données du trajet
/// et l'état du guidage.
///
/// Le panneau est dépliable en trois positions :
/// * replié (12 % de la hauteur d'écran) : résumé compact ;
/// * intermédiaire (35 %) : guidage, prix et étapes ;
/// * plein (80 % maximum) : étapes longues.
class NavigationBottomPanel extends StatefulWidget {
  const NavigationBottomPanel({
    super.key,
    required this.trajet,
    required this.segmentActif,
    required this.isNavigating,
    required this.isNight,
    required this.accent,
    required this.hasArrived,
    required this.nextInstruction,
    required this.remainingMinutes,
    required this.remainingMeters,
    required this.onNextStep,
    this.controller,
  });

  /// Hauteur repliée, en fraction de l'écran.
  static const double collapsedSize = 0.12;

  /// Hauteur intermédiaire, en fraction de l'écran.
  static const double expandedSize = 0.35;

  /// Plafond absolu (le panneau laisse toujours la carte visible en haut).
  static const double maxSizeLimit = 0.8;

  /// Hauteur maximale : 80 % de l'écran, ou moins si l'écran est petit.
  static double maxSizeFor(double screenHeight) {
    if (screenHeight <= 0) return expandedSize;
    final ratio = (screenHeight - 180) / screenHeight;
    return math.max(expandedSize, math.min(maxSizeLimit, ratio));
  }

  final Trajet trajet;
  final int segmentActif;
  final bool isNavigating;
  final bool isNight;
  final Color accent;
  final bool hasArrived;
  final String nextInstruction;
  final int remainingMinutes;
  final double remainingMeters;
  final VoidCallback onNextStep;

  /// Contrôleur optionnel, injecté par les tests.
  final DraggableScrollableController? controller;

  @override
  State<NavigationBottomPanel> createState() => _NavigationBottomPanelState();
}

class _NavigationBottomPanelState extends State<NavigationBottomPanel> {
  DraggableScrollableController? _internalController;

  DraggableScrollableController get _controller =>
      widget.controller ?? _internalController!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _internalController = DraggableScrollableController();
    }
    _controller.addListener(_surTaillePanel);
  }

  bool _lastExpanded = false;
  bool _panelRebuildScheduled = false;

  void _surTaillePanel() {
    // Met à jour la flèche et le libellé d'accessibilité quand le panneau
    // franchit le seuil replié/déplié, sans jamais appeler setState pendant
    // build/layout.
    if (!mounted) return;
    final nextExpanded = _isExpanded;
    if (nextExpanded == _lastExpanded) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_panelRebuildScheduled) return;
      _panelRebuildScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _panelRebuildScheduled = false;
        if (!mounted) return;
        final currentExpanded = _isExpanded;
        if (currentExpanded != _lastExpanded) {
          setState(() => _lastExpanded = currentExpanded);
        }
      });
      return;
    }
    setState(() => _lastExpanded = nextExpanded);
  }

  @override
  void dispose() {
    _controller.removeListener(_surTaillePanel);
    _internalController?.dispose();
    super.dispose();
  }

  bool get _isExpanded =>
      _controller.isAttached &&
      _controller.size > (NavigationBottomPanel.collapsedSize +
              NavigationBottomPanel.expandedSize) /
          2;

  void _toggle() {
    if (!_controller.isAttached) return;
    HapticFeedback.selectionClick();
    final cible = _isExpanded
        ? NavigationBottomPanel.collapsedSize
        : NavigationBottomPanel.expandedSize;
    _controller.animateTo(
      cible,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Color get _bgColor => widget.isNight ? AppTheme.darkBg : Colors.white;
  Color get _textColor =>
      widget.isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);
  Color get _subTextColor =>
      widget.isNight ? AppTheme.darkTextSecondary : Colors.grey.shade600;
  Color get _surfaceColor =>
      widget.isNight ? AppTheme.darkSurfaceBright : const Color(0xFFF5F5F5);

  Segment get _segmentCourant => widget.trajet.segments[
      widget.segmentActif.clamp(0, widget.trajet.segments.length - 1)];

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxSize = NavigationBottomPanel.maxSizeFor(screenHeight);
    _lastExpanded = _isExpanded;

    return DraggableScrollableSheet(
      controller: _controller,
      expand: true,
      initialChildSize: NavigationBottomPanel.collapsedSize,
      minChildSize: NavigationBottomPanel.collapsedSize,
      maxChildSize: maxSize,
      snap: true,
      snapSizes: const [
        NavigationBottomPanel.collapsedSize,
        NavigationBottomPanel.expandedSize,
      ],
      builder: (context, scrollController) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: _bgColor,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: [
              BoxShadow(
                color: widget.isNight
                    ? AppTheme.darkStroke
                    : Colors.black.withValues(alpha: 0.25),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          child: ListView(
            controller: scrollController,
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.paddingOf(context).bottom + 20,
            ),
            children: [
              _buildPoignee(),
              _buildResume(),
              if (widget.isNavigating) ...[
                const SizedBox(height: 10),
                _buildGuidage(),
              ],
              const SizedBox(height: 12),
              _buildProgression(),
              const SizedBox(height: 12),
              _buildTuiles(),
              const SizedBox(height: 16),
              _buildEtapes(),
              if (widget.segmentActif < widget.trajet.segments.length - 1) ...[
                const SizedBox(height: 12),
                _buildBoutonEtapeSuivante(),
              ],
            ],
          ),
        );
      },
    );
  }

  // ── Poignée ────────────────────────────────────────────────────────────

  Widget _buildPoignee() {
    return GestureDetector(
      key: const ValueKey('navigation-panel-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: _toggle,
      child: Semantics(
        button: true,
        label: _isExpanded
            ? 'Replier le panneau d\'itinéraire'
            : 'Déplier le panneau d\'itinéraire',
        child: SizedBox(
          height: 24,
          child: Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: widget.isNight ? AppTheme.darkStroke : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Résumé compact (visible panneau replié) ────────────────────────────

  Widget _buildResume() {
    final s = _segmentCourant;
    final isTransport = s.type == TypeSegment.transport;

    return GestureDetector(
      onTap: _toggle,
      behavior: HitTestBehavior.opaque,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isTransport ? Icons.directions_bus : Icons.directions_walk,
              color: widget.accent,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '${widget.trajet.dureeTotal} min · '
                  '${widget.trajet.prixTotal} FCFA',
                  style: TextStyle(color: _subTextColor, fontSize: 11),
                ),
              ],
            ),
          ),
          Icon(
            _isExpanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up,
            color: _subTextColor,
            size: 22,
          ),
        ],
      ),
    );
  }

  // ── Guidage ────────────────────────────────────────────────────────────

  Widget _buildGuidage() {
    final color = widget.hasArrived ? ExplorerTheme.leaf : widget.accent;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              widget.hasArrived ? Icons.check_circle : Icons.navigation,
              color: color,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.hasArrived ? 'Arrivé' : 'Prochaine manœuvre',
                  style: TextStyle(
                    color: color,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  widget.nextInstruction,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${widget.remainingMinutes} min',
                style: TextStyle(
                  color: _textColor,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '${(widget.remainingMeters / 1000).toStringAsFixed(1)} km',
                style: TextStyle(color: _subTextColor, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Progression ────────────────────────────────────────────────────────

  Widget _buildProgression() {
    if (widget.trajet.segments.isEmpty) return const SizedBox.shrink();

    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: (widget.segmentActif + 1) / widget.trajet.segments.length,
        minHeight: 4,
        backgroundColor: _surfaceColor,
        valueColor: AlwaysStoppedAnimation<Color>(widget.accent),
      ),
    );
  }

  // ── Tuiles prix / correspondances ──────────────────────────────────────

  Widget _buildTuiles() {
    final correspondances = widget.trajet.correspondances;

    return Row(
      children: [
        _buildInfoChip(
          Icons.payments_outlined,
          '${widget.trajet.prixTotal} FCFA',
          'Total',
          widget.accent,
        ),
        if (correspondances > 0) ...[
          const SizedBox(width: 10),
          _buildInfoChip(
            Icons.swap_horiz,
            '$correspondances',
            'Corresp.',
            ExplorerTheme.leafDeep,
          ),
        ],
      ],
    );
  }

  Widget _buildInfoChip(
    IconData icon,
    String valeur,
    String label,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(height: 4),
            Text(
              valeur,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 11,
                color: _textColor,
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 9, color: _subTextColor),
            ),
          ],
        ),
      ),
    );
  }

  // ── Étapes ─────────────────────────────────────────────────────────────

  Widget _buildEtapes() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Étapes du trajet',
            style: TextStyle(
              color: _textColor,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 10),
          ...widget.trajet.segments.asMap().entries.map((e) {
            final i = e.key;
            final s = e.value;
            return _buildEtapeRow(s, i, i == widget.segmentActif);
          }),
        ],
      ),
    );
  }

  Widget _buildEtapeRow(Segment s, int index, bool isActive) {
    final isTransport = s.type == TypeSegment.transport;
    final base = isTransport ? widget.accent : ExplorerTheme.leaf;
    final color = isActive ? base : base.withValues(alpha: 0.5);

    return Padding(
      key: ValueKey('navigation-step-$index'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
              border:
                  isActive ? Border.all(color: color, width: 1.5) : null,
            ),
            child: Icon(
              isTransport ? Icons.directions_bus : Icons.directions_walk,
              color: color,
              size: 14,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.description,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isActive ? _textColor : _subTextColor,
                    fontSize: 11,
                    fontWeight:
                        isActive ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                if (s.conseil != null && s.conseil!.isNotEmpty)
                  Text(
                    s.conseil!,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive
                          ? _subTextColor
                          : _subTextColor.withValues(alpha: 0.7),
                      fontSize: 10,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            '${s.dureeMinutes} min',
            style: TextStyle(
              color: isActive ? _textColor : _subTextColor,
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  // ── Action ─────────────────────────────────────────────────────────────

  Widget _buildBoutonEtapeSuivante() {
    return GestureDetector(
      onTap: widget.onNextStep,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              widget.accent,
              widget.accent.withValues(alpha: 0.7),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: widget.accent.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.skip_next, color: Colors.white, size: 18),
            SizedBox(width: 8),
            Text(
              'Étape suivante',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
