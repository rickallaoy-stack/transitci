import 'package:flutter/material.dart';

import '../../models/gare.dart';
import '../../models/ligne.dart';
import '../../services/gtfs_shape_service.dart';
import '../../services/line_preview_service.dart';

Color _colorForMode(TransportType type) => switch (type) {
  TransportType.sotra => const Color(0xFF2196F3),
  TransportType.gbaka => const Color(0xFF00C896),
  TransportType.woroWoro => const Color(0xFFFF6B2B),
  TransportType.yango => const Color(0xFF607D8B),
};

IconData _iconForMode(TransportType type) => switch (type) {
  TransportType.sotra => Icons.directions_bus_rounded,
  TransportType.gbaka => Icons.airport_shuttle_rounded,
  TransportType.woroWoro => Icons.local_taxi_rounded,
  TransportType.yango => Icons.commute_rounded,
};

/// Bottom sheet de sélection de ligne pour une gare desservie par plusieurs
/// routes (ex. grands pôles avec ~50 lignes).
///
/// - Regroupe aller et retour par [RouteDirectionGroup.routeKey].
/// - Propose une barre de recherche tolérante aux accents.
/// - Désactive toute route sans tracé exploitable avec une courte explication.
/// - Affiche le compteur factuel `"N lignes à moins de 200 m"`.
class GareRoutePickerSheet extends StatefulWidget {
  const GareRoutePickerSheet({
    super.key,
    required this.gareNom,
    required this.routes,
    required this.isNight,
    required this.onRouteSelected,
  });

  final String gareNom;
  final List<RouteDirectionGroup> routes;
  final bool isNight;
  final ValueChanged<RouteDirectionGroup> onRouteSelected;

  @override
  State<GareRoutePickerSheet> createState() => _GareRoutePickerSheetState();
}

class _GareRoutePickerSheetState extends State<GareRoutePickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _queryNormalise = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<RouteDirectionGroup> get _routesFiltrees {
    if (_queryNormalise.isEmpty) return widget.routes;
    return widget.routes
        .where((g) => g.texteRechercheNormalise.contains(_queryNormalise))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.isNight ? const Color(0xFF1A1A1A) : Colors.white;
    final fg = widget.isNight ? Colors.white : const Color(0xFF0A0A0A);
    final muted = widget.isNight ? Colors.white60 : const Color(0xFF666666);
    final surface = widget.isNight
        ? const Color(0xFF252525)
        : const Color(0xFFF5F6F8);
    final borderColor = widget.isNight
        ? Colors.white12
        : const Color(0xFFE4E7EC);

    final routesFiltrees = _routesFiltrees;
    final maxHeight = MediaQuery.of(context).size.height * 0.80;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: widget.isNight ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.gareNom,
                      style: TextStyle(
                        color: fg,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      LinePreviewService.libelleNombreLignes(
                        widget.routes.length,
                      ),
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fermer',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            onChanged: (value) {
              setState(() {
                _queryNormalise = LinePreviewService.normaliserRecherche(value);
              });
            },
            style: TextStyle(color: fg, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Rechercher une ligne, un terminus ou un mode...',
              hintStyle: TextStyle(color: muted, fontSize: 13),
              prefixIcon: Icon(Icons.search_rounded, color: muted, size: 20),
              suffixIcon: _queryNormalise.isNotEmpty
                  ? IconButton(
                      tooltip: 'Effacer la recherche',
                      icon: Icon(Icons.clear_rounded, color: muted, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _queryNormalise = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: surface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: Color(0xFF00C896),
                  width: 1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: routesFiltrees.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'Aucune ligne ne correspond à « ${_searchController.text.trim()} ».',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 14),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: routesFiltrees.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final group = routesFiltrees[index];
                      return _RouteGroupTile(
                        group: group,
                        isNight: widget.isNight,
                        onTap: group.aTraceExploitable
                            ? () => widget.onRouteSelected(group)
                            : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RouteGroupTile extends StatelessWidget {
  const _RouteGroupTile({
    required this.group,
    required this.isNight,
    required this.onTap,
  });

  final RouteDirectionGroup group;
  final bool isNight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = group.aTraceExploitable && onTap != null;
    final color = _colorForMode(group.type);
    final fg = isNight ? Colors.white : const Color(0xFF101828);
    final muted = isNight ? Colors.white60 : const Color(0xFF667085);
    final tileBg = isNight ? const Color(0xFF242424) : const Color(0xFFF8F9FB);
    final borderColor = isNight
        ? Colors.white12
        : const Color(0xFFE4E7EC);

    final principale = group.principale;
    final subtitleTerminus =
        '${principale.terminusDepart.nom} ↔ ${principale.terminusArrivee.nom}';

    return Opacity(
      opacity: enabled ? 1.0 : 0.62,
      child: Material(
        color: tileBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(_iconForMode(group.type), color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.nomAffiche,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: fg,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (group.aAllerEtRetour) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Aller · Retour',
                                style: TextStyle(
                                  color: color,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitleTerminus,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            LinePreviewService.libelleMode(group.type),
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (group.prix > 0) ...[
                            Text(
                              ' · ${group.prix} FCFA',
                              style: TextStyle(
                                color: muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!enabled && group.raisonIndisponible != null) ...[
                        const SizedBox(height: 5),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 14,
                              color: isNight
                                  ? const Color(0xFFFFB74D)
                                  : const Color(0xFFB54708),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                group.raisonIndisponible!,
                                style: TextStyle(
                                  color: isNight
                                      ? const Color(0xFFFFB74D)
                                      : const Color(0xFFB54708),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Icon(
                    enabled
                        ? Icons.chevron_right_rounded
                        : Icons.block_rounded,
                    color: muted,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fiche d'aperçu V2 d'une ligne sélectionnée via « Voir le trajet ».
///
/// Charge le tracé à la demande via [GtfsShapeService] (sans dessiner encore
/// sur la carte MapLibre, prévu à l'étape V3) et affiche la liste ordonnée des
/// arrêts principaux avec le compteur factuel `"N lignes à moins de 200 m"`.
class LinePreviewV2Sheet extends StatefulWidget {
  const LinePreviewV2Sheet({
    super.key,
    required this.group,
    required this.toutesLesLignes,
    required this.isNight,
    this.shapeService,
  });

  final RouteDirectionGroup group;
  final List<Ligne> toutesLesLignes;
  final bool isNight;
  final GtfsShapeService? shapeService;

  @override
  State<LinePreviewV2Sheet> createState() => _LinePreviewV2SheetState();
}

class _LinePreviewV2SheetState extends State<LinePreviewV2Sheet> {
  late Ligne _directionCourante;
  late List<ArretPrincipalPreview> _arretsPrincipaux;
  LigneTraceResult? _trace;
  Object? _erreurTrace;
  bool _chargementTrace = true;

  GtfsShapeService get _service =>
      widget.shapeService ?? GtfsShapeService.instance;

  @override
  void initState() {
    super.initState();
    _directionCourante = widget.group.principale;
    _recalculerArretsEtChargerTrace();
  }

  void _recalculerArretsEtChargerTrace() {
    _arretsPrincipaux = LinePreviewService.extraireArretsPrincipaux(
      _directionCourante,
      toutesLesLignes: widget.toutesLesLignes,
    );
    _chargerTrace();
  }

  Future<void> _chargerTrace() async {
    final cible = _directionCourante;
    setState(() {
      _chargementTrace = true;
      _erreurTrace = null;
      _trace = null;
    });
    try {
      final result = await _service.chargerTraceLigne(cible);
      if (!mounted || _directionCourante.id != cible.id) return;
      setState(() {
        _trace = result;
        _chargementTrace = false;
      });
    } catch (e) {
      if (!mounted || _directionCourante.id != cible.id) return;
      setState(() {
        _erreurTrace = e;
        _chargementTrace = false;
      });
    }
  }

  void _changerDirection(Ligne nouvelle) {
    if (nouvelle.id == _directionCourante.id) return;
    setState(() {
      _directionCourante = nouvelle;
    });
    _recalculerArretsEtChargerTrace();
  }

  @override
  Widget build(BuildContext context) {
    final color = _colorForMode(_directionCourante.type);
    final bg = widget.isNight ? const Color(0xFF1A1A1A) : Colors.white;
    final fg = widget.isNight ? Colors.white : const Color(0xFF0A0A0A);
    final muted = widget.isNight ? Colors.white60 : const Color(0xFF667085);
    final surface = widget.isNight
        ? const Color(0xFF242424)
        : const Color(0xFFF5F6F8);
    final maxHeight = MediaQuery.of(context).size.height * 0.82;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).padding.bottom + 18,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: widget.isNight ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _iconForMode(_directionCourante.type),
                  color: color,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _directionCourante.nom,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${LinePreviewService.libelleMode(_directionCourante.type)}'
                      '${_directionCourante.prix > 0 ? ' · ${_directionCourante.prix} FCFA' : ''}',
                      style: TextStyle(
                        color: color,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fermer',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: muted),
              ),
            ],
          ),
          if (widget.group.aAllerEtRetour) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _DirectionChip(
                    label: 'Aller',
                    actif: _directionCourante.id == widget.group.aller!.id,
                    color: color,
                    isNight: widget.isNight,
                    onTap: () => _changerDirection(widget.group.aller!),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DirectionChip(
                    label: 'Retour',
                    actif: _directionCourante.id == widget.group.retour!.id,
                    color: color,
                    isNight: widget.isNight,
                    onTap: () => _changerDirection(widget.group.retour!),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          _buildTraceBanner(surface: surface, fg: fg, muted: muted, color: color),
          const SizedBox(height: 14),
          Text(
            'Arrêts principaux (${_arretsPrincipaux.length})',
            style: TextStyle(
              color: fg,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _arretsPrincipaux.length,
              itemBuilder: (context, index) {
                final item = _arretsPrincipaux[index];
                final isFirst = index == 0;
                final isLast = index == _arretsPrincipaux.length - 1;
                return _ArretPrincipalRow(
                  item: item,
                  color: color,
                  fg: fg,
                  muted: muted,
                  isNight: widget.isNight,
                  isFirst: isFirst,
                  isLast: isLast,
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: fg,
                side: BorderSide(
                  color: widget.isNight ? Colors.white24 : Colors.black12,
                ),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Fermer',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTraceBanner({
    required Color surface,
    required Color fg,
    required Color muted,
    required Color color,
  }) {
    if (_chargementTrace) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Chargement du tracé de la ligne…',
                style: TextStyle(color: muted, fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }

    if (_erreurTrace != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: Colors.orange, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Impossible de charger le tracé pour le moment.',
                style: TextStyle(color: fg, fontSize: 12.5),
              ),
            ),
            TextButton(
              onPressed: _chargerTrace,
              child: const Text('Réessayer'),
            ),
          ],
        ),
      );
    }

    final trace = _trace;
    final detail = (trace != null && trace.disponible)
        ? switch (trace.source) {
            SourceTraceLigne.gtfsShape =>
              'Tracé prêt (${trace.points.length} points GPS).',
            SourceTraceLigne.arretsOrdonnes =>
              'Tracé prêt (${trace.points.length} arrêts ordonnés).',
            SourceTraceLigne.indisponible =>
              trace.raisonIndisponible ?? 'Tracé non disponible.',
          }
        : (trace?.raisonIndisponible ?? 'Tracé non disponible.');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.map_outlined, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$detail L\'affichage du tracé sur la carte sera activé à l\'étape suivante (V3).',
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DirectionChip extends StatelessWidget {
  const _DirectionChip({
    required this.label,
    required this.actif,
    required this.color,
    required this.isNight,
    required this.onTap,
  });

  final String label;
  final bool actif;
  final Color color;
  final bool isNight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = actif
        ? color
        : (isNight ? const Color(0xFF262626) : const Color(0xFFF2F4F7));
    final fg = actif
        ? Colors.white
        : (isNight ? Colors.white70 : const Color(0xFF344054));

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ArretPrincipalRow extends StatelessWidget {
  const _ArretPrincipalRow({
    required this.item,
    required this.color,
    required this.fg,
    required this.muted,
    required this.isNight,
    required this.isFirst,
    required this.isLast,
  });

  final ArretPrincipalPreview item;
  final Color color;
  final Color fg;
  final Color muted;
  final bool isNight;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: 2,
                    color: isFirst
                        ? Colors.transparent
                        : color.withValues(alpha: 0.4),
                  ),
                ),
                Container(
                  width: item.estTerminus ? 12 : 9,
                  height: item.estTerminus ? 12 : 9,
                  decoration: BoxDecoration(
                    color: item.estTerminus ? color : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2.2),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: isLast
                        ? Colors.transparent
                        : color.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.arret.nom,
                          style: TextStyle(
                            color: fg,
                            fontSize: item.estTerminus ? 14 : 13.5,
                            fontWeight: item.estTerminus
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isFirst || isLast)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isFirst ? 'Départ' : 'Terminus',
                            style: TextStyle(
                              color: color,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.libelleCorrespondances,
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
