import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../app_theme.dart';
import '../../widgets/search_destination_widget.dart';

class HomeBottomPanel extends StatefulWidget {
  const HomeBottomPanel({
    super.key,
    required this.isNight,
    required this.canSearch,
    required this.hasCurrentPosition,
    required this.onReportProblem,
    required this.onAddStop,
    required this.onDestinationSelected,
    required this.onGo,
    this.hasCustomDeparture = false,
    this.onToggleDepartureMode,
    this.onResetDeparture,
    this.departureLabel,
    this.onSearchActiveChanged,
    this.controller,
  });

  /// Largeur maximale du panneau sur écran large (Web / tablette), afin de
  /// laisser la carte et les boutons latéraux dégagés.
  static const double maxDesktopWidth = 540;

  /// Seuil à partir duquel le panneau adopte un gabarit centré.
  static const double wideBreakpoint = 640;

  /// Hauteur minimale du panneau (laisse le champ de recherche visible
  /// au-dessus de la barre de navigation).
  static double minSizeFor(double screenHeight, double bottomPad) {
    if (screenHeight <= 0) return 0.24;
    return ((148 + bottomPad) / screenHeight).clamp(0.18, 0.36);
  }

  /// Hauteur par défaut au repos (en-tête + départ + champ de recherche).
  static double initialSizeFor(double screenHeight, double bottomPad) {
    if (screenHeight <= 0) return 0.42;
    final minSize = minSizeFor(screenHeight, bottomPad);
    final maxSize = maxSizeFor(screenHeight, 0);
    final target = ((256 + bottomPad) / screenHeight).clamp(0.36, 0.50);
    return target.clamp(minSize + 0.05, math.max(minSize + 0.05, maxSize - 0.1));
  }

  /// Hauteur maximale : préserve toujours l'en-tête (`HomeHeader`) en haut.
  static double maxSizeFor(double screenHeight, double topPad) {
    if (screenHeight <= 0) return 0.78;
    final clearance = topPad + 96;
    final ratio = (screenHeight - clearance) / screenHeight;
    return ratio.clamp(0.58, 0.82);
  }

  final bool isNight;
  final bool canSearch;
  final bool hasCurrentPosition;
  final bool hasCustomDeparture;
  final VoidCallback onReportProblem;
  final VoidCallback onAddStop;
  final void Function(String nom, double lat, double lon) onDestinationSelected;
  final VoidCallback? onGo;
  final VoidCallback? onToggleDepartureMode;
  final VoidCallback? onResetDeparture;
  final String? departureLabel;

  /// Prévient l'écran d'accueil que la recherche est active, afin qu'il
  /// masque la barre de navigation et affiche le voile de fond.
  final ValueChanged<bool>? onSearchActiveChanged;

  /// Contrôleur optionnel, injectable dans les tests.
  final DraggableScrollableController? controller;

  @override
  State<HomeBottomPanel> createState() => HomeBottomPanelState();
}

class HomeBottomPanelState extends State<HomeBottomPanel> {
  bool _isSearching = false;
  DraggableScrollableController? _internalController;
  final FocusNode _searchFocusNode = FocusNode();

  DraggableScrollableController get _controller =>
      widget.controller ?? _internalController!;

  Color get _textPrimary =>
      widget.isNight ? Colors.white : const Color(0xFF0A0A0A);
  Color get _textTertiary =>
      widget.isNight ? Colors.white.withValues(alpha: 0.6) : Colors.grey.shade600;
  Color get _iconColor => widget.isNight
      ? Colors.white.withValues(alpha: 0.75)
      : const Color(0xFF555555);

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _internalController = DraggableScrollableController();
    }
    _controller.addListener(_onSheetSizeChanged);
  }

  void _onSheetSizeChanged() {
    if (!mounted || !_controller.isAttached) return;
    final nextExpanded = _controller.size > _lastMidpoint;
    if (nextExpanded == _lastExpanded) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      if (_sheetRebuildScheduled) return;
      _sheetRebuildScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _sheetRebuildScheduled = false;
        if (!mounted || !_controller.isAttached) return;
        final currentExpanded = _controller.size > _lastMidpoint;
        if (currentExpanded != _lastExpanded) {
          setState(() => _lastExpanded = currentExpanded);
        }
      });
      return;
    }
    setState(() => _lastExpanded = nextExpanded);
  }

  double _lastAvailableHeight = 0;
  double _lastMidpoint = 0.55;
  bool _lastExpanded = false;
  bool _sheetRebuildScheduled = false;

  double _currentMinSize(BuildContext context) {
    final height = _lastAvailableHeight > 0
        ? _lastAvailableHeight
        : MediaQuery.sizeOf(context).height;
    final pad = MediaQuery.paddingOf(context);
    return HomeBottomPanel.minSizeFor(height, pad.bottom);
  }

  double _currentInitialSize(BuildContext context) {
    final height = _lastAvailableHeight > 0
        ? _lastAvailableHeight
        : MediaQuery.sizeOf(context).height;
    final pad = MediaQuery.paddingOf(context);
    return HomeBottomPanel.initialSizeFor(height, pad.bottom);
  }

  double _currentMaxSize(BuildContext context) {
    final height = _lastAvailableHeight > 0
        ? _lastAvailableHeight
        : MediaQuery.sizeOf(context).height;
    final pad = MediaQuery.paddingOf(context);
    return HomeBottomPanel.maxSizeFor(height, pad.top);
  }

  bool _isExpandedFor(double initialSize, double maxSize) {
    if (!_controller.isAttached) return false;
    return _controller.size > (initialSize + maxSize) / 2;
  }

  void _animateSheetTo(double target) {
    if (!_controller.isAttached) return;
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _onSearchActive(bool active) {
    if (_isSearching != active) {
      setState(() => _isSearching = active);
      widget.onSearchActiveChanged?.call(active);
    }

    if (!mounted) return;
    final target = active
        ? _currentMaxSize(context)
        : _currentInitialSize(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _animateSheetTo(target);
    });
  }

  void _toggleExpanded() {
    if (_isSearching) {
      closeSearch();
      return;
    }
    if (!_controller.isAttached) return;
    HapticFeedback.selectionClick();
    final minSize = _currentMinSize(context);
    final initialSize = _currentInitialSize(context);
    final maxSize = _currentMaxSize(context);
    final current = _controller.size;

    final double cible;
    if (current < (minSize + initialSize) / 2) {
      cible = initialSize;
    } else if (current < (initialSize + maxSize) / 2) {
      cible = maxSize;
    } else {
      cible = initialSize;
    }
    _animateSheetTo(cible);
  }

  void activateSearch() {
    _onSearchActive(true);
    _searchFocusNode.requestFocus();
  }

  void closeSearch() {
    if (_searchFocusNode.hasFocus) {
      _searchFocusNode.unfocus();
    }
    if (_isSearching) {
      _onSearchActive(false);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onSheetSizeChanged);
    _internalController?.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight.isFinite &&
                constraints.maxHeight > 0
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final availableWidth = constraints.maxWidth.isFinite &&
                constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        _lastAvailableHeight = availableHeight;

        final isWide = availableWidth > HomeBottomPanel.wideBreakpoint;
        final minSize = HomeBottomPanel.minSizeFor(
          availableHeight,
          padding.bottom,
        );
        final maxSize = HomeBottomPanel.maxSizeFor(
          availableHeight,
          padding.top,
        );
        final initialSize = HomeBottomPanel.initialSizeFor(
          availableHeight,
          padding.bottom,
        ).clamp(minSize, maxSize);

        final snapSizes = <double>{
          minSize,
          initialSize,
          maxSize,
        }.toList()
          ..sort();

        final expanded = _isExpandedFor(initialSize, maxSize);
        _lastMidpoint = (initialSize + maxSize) / 2;
        _lastExpanded = expanded;

        return PopScope(
          canPop: !_isSearching,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _isSearching) {
              closeSearch();
            }
          },
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isWide
                    ? HomeBottomPanel.maxDesktopWidth
                    : double.infinity,
              ),
              child: DraggableScrollableSheet(
                controller: _controller,
                initialChildSize: initialSize,
                minChildSize: minSize,
                maxChildSize: maxSize,
                snap: true,
                snapSizes: snapSizes,
                builder: (context, scrollController) {
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.isNight
                          ? const Color(0xFF111111)
                          : Colors.white,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 30,
                          offset: Offset(0, -8),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                      child: ScrollConfiguration(
                        behavior: const _PanelScrollBehavior(),
                        child: ListView(
                          controller: scrollController,
                          padding: EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            _isSearching ? padding.bottom + 24 : 20,
                          ),
                          children: [
                            _buildHandle(expanded: expanded),
                            _buildTopHeader(expanded: expanded),
                            const SizedBox(height: 10),
                            if (widget.hasCustomDeparture &&
                                widget.departureLabel != null)
                              _buildDepartureIndicator(customDeparture: true)
                            else
                              _buildDepartureIndicator(customDeparture: false),
                            _buildSearchBar(),
                            const SizedBox(height: 10),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: _isSearching
                                  ? const SizedBox.shrink()
                                  : Column(
                                      key: const ValueKey('extra'),
                                      children: [
                                        _buildGoButton(),
                                        const SizedBox(height: 10),
                                        _buildMenuSecondaire(),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHandle({required bool expanded}) {
    return GestureDetector(
      key: const ValueKey('home-panel-handle'),
      behavior: HitTestBehavior.opaque,
      onTap: _toggleExpanded,
      child: Semantics(
        button: true,
        label: _isSearching
            ? 'Fermer la recherche'
            : (expanded
                ? 'Réduire le panneau d\'accueil'
                : 'Agrandir le panneau d\'accueil'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: widget.isNight ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader({required bool expanded}) {
    if (_isSearching) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Où veux-tu aller ?',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          TextButton.icon(
            key: const ValueKey('home-search-close'),
            onPressed: closeSearch,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Fermer'),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      );
    }

    final h = DateTime.now().hour;
    final salut = h < 12 ? 'Bonjour' : h < 18 ? 'Bonsoir' : 'Bonne nuit';
    return Row(
      children: [
        Expanded(
          child: Text(
            '$salut 👋  Où veux-tu aller ?',
            style: TextStyle(
              color: _textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('home-panel-toggle'),
          tooltip: expanded ? 'Réduire le panneau' : 'Agrandir le panneau',
          onPressed: _toggleExpanded,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          icon: Icon(
            expanded
                ? Icons.keyboard_arrow_down_rounded
                : Icons.keyboard_arrow_up_rounded,
            color: _iconColor,
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar() {
    return SearchDestinationWidget(
      isNight: widget.isNight,
      isSearchActive: _isSearching,
      useOuterScroll: true,
      onDestinationSelected: widget.onDestinationSelected,
      onSearchActive: _onSearchActive,
      focusNode: _searchFocusNode,
    );
  }

  Widget _buildDepartureIndicator({required bool customDeparture}) {
    final label = customDeparture
        ? widget.departureLabel ?? 'Départ personnalisé'
        : (widget.hasCurrentPosition
            ? 'Ma position actuelle'
            : 'Abidjan (départ par défaut)');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.location_pin, size: 14, color: AppTheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: widget.onToggleDepartureMode,
              child: Text(
                customDeparture
                    ? 'Départ : $label'
                    : 'Départ : $label • modifier',
                style: const TextStyle(
                  color: AppTheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (customDeparture)
            GestureDetector(
              onTap: widget.onResetDeparture,
              child: const Icon(Icons.close, size: 16, color: AppTheme.primary),
            )
          else
            GestureDetector(
              onTap: widget.onToggleDepartureMode,
              child: const Icon(
                Icons.edit_location_alt_rounded,
                size: 16,
                color: AppTheme.primary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGoButton() {
    return GestureDetector(
      onTap: widget.canSearch ? widget.onGo : activateSearch,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFF6B2B), Color(0xFFFF8C55)],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: widget.canSearch
              ? const [
                  BoxShadow(
                    color: Color.fromRGBO(255, 107, 43, 0.4),
                    blurRadius: 20,
                    offset: Offset(0, 6),
                  ),
                ]
              : [],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.bolt, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.canSearch
                    ? 'Trouver le meilleur transport'
                    : 'Choisis ta destination',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuSecondaire() {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: widget.onReportProblem,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: widget.isNight
                    ? AppTheme.darkSurfaceBright
                    : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.report_outlined, size: 14, color: _iconColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Signaler',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: _textTertiary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: widget.onAddStop,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: widget.isNight
                    ? AppTheme.darkSurfaceBright
                    : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_location_outlined,
                      size: 14, color: _iconColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Ajouter arrêt',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: _textTertiary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Active le glissement à la souris en plus du tactile/trackpad pour que le
/// `DraggableScrollableSheet` et la liste de résultats fonctionnent sur Web.
class _PanelScrollBehavior extends MaterialScrollBehavior {
  const _PanelScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };
}
