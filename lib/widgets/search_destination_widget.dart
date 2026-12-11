import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../services/places_service.dart';
import '../data/suggestions_locales.dart';
import '../app_theme.dart';

class SearchDestinationWidget extends StatefulWidget {
  final Function(String nom, double lat, double lon) onDestinationSelected;
  final bool isNight;
  final ValueChanged<bool>? onSearchActive;
  final FocusNode? focusNode;

  /// État de recherche piloté par le parent (ex: `HomeBottomPanel`).
  /// Quand renseigné, la liste ne se ferme plus automatiquement à la perte
  /// de focus (ce qui empêchait les clics sur les résultats sur Web).
  final bool? isSearchActive;

  /// Quand `true`, la liste de résultats s'intègre directement dans le flux
  /// scrollable du parent (`DraggableScrollableSheet`) au lieu de créer un
  /// `ListView` imbriqué conflictuel.
  final bool useOuterScroll;

  const SearchDestinationWidget({
    super.key,
    required this.onDestinationSelected,
    required this.isNight,
    this.onSearchActive,
    this.focusNode,
    this.isSearchActive,
    this.useOuterScroll = false,
  });

  @override
  State<SearchDestinationWidget> createState() =>
      _SearchDestinationWidgetState();
}

class _SearchDestinationWidgetState extends State<SearchDestinationWidget> {
  final TextEditingController _controller = TextEditingController();
  final Uuid _uuid = const Uuid();
  late final FocusNode _focusNode;

  String _sessionToken = '';
  List<PlacePrediction> _predictions = [];
  List<SuggestionLocale> _suggestionsFiltrees = [];
  bool _isLoading = false;
  bool _internalShowResults = false;
  Timer? _searchDebounce;
  int _searchRequestId = 0;

  bool get _showResults => widget.isSearchActive ?? _internalShowResults;

  @override
  void initState() {
    super.initState();
    _sessionToken = _uuid.v4();
    _focusNode = widget.focusNode ?? FocusNode();
    _focusNode.addListener(_onFocusChanged);
    if (widget.isSearchActive == true) {
      _suggestionsFiltrees = suggestionsLocales.take(6).toList();
    }
  }

  @override
  void didUpdateWidget(covariant SearchDestinationWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSearchActive != oldWidget.isSearchActive) {
      if (widget.isSearchActive == true) {
        if (_suggestionsFiltrees.isEmpty && _controller.text.isEmpty) {
          _afficherSuggestions('');
        }
      } else if (widget.isSearchActive == false) {
        _searchDebounce?.cancel();
        if (_focusNode.hasFocus) {
          _focusNode.unfocus();
        }
      }
    }
  }

  void _onFocusChanged() {
    if (!mounted) return;
    // On ouvre la recherche quand le champ reçoit le focus, mais on ne la
    // ferme JAMAIS sur un simple blur : sur Flutter Web, cliquer sur une
    // suggestion retire le focus du TextField avant que `onTap` ne s'exécute.
    if (_focusNode.hasFocus) {
      _openSearch();
    }
  }

  void _openSearch() {
    final alreadyOpen = _showResults;
    if (widget.isSearchActive == null && !_internalShowResults) {
      setState(() => _internalShowResults = true);
    }
    if (!alreadyOpen) {
      widget.onSearchActive?.call(true);
    }
    if (_controller.text.isEmpty && _suggestionsFiltrees.isEmpty) {
      _afficherSuggestions('');
    }
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    if (_focusNode.hasFocus) {
      _focusNode.unfocus();
    }
    if (widget.isSearchActive == null && _internalShowResults) {
      setState(() => _internalShowResults = false);
    }
    widget.onSearchActive?.call(false);
  }

  Color get _bgColor =>
      widget.isNight ? AppTheme.darkSurfaceBright : const Color(0xFFF5F5F5);
  Color get _cardColor =>
      widget.isNight ? AppTheme.darkSurface : Colors.white;
  Color get _textColor =>
      widget.isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);
  Color get _subColor =>
      widget.isNight ? AppTheme.darkTextTertiary : Colors.grey.shade500;
  Color get _dividerColor =>
      widget.isNight ? AppTheme.darkStroke : Colors.grey.shade200;

  void _afficherSuggestions(String input) {
    final query = input.toLowerCase();
    setState(() {
      _suggestionsFiltrees = query.isEmpty
          ? suggestionsLocales.take(6).toList()
          : suggestionsLocales
              .where((s) =>
                  s.nom.toLowerCase().contains(query) ||
                  s.categorie.toLowerCase().contains(query))
              .take(4)
              .toList();
    });
  }

  void _onChanged(String input) {
    _afficherSuggestions(input);
    _searchDebounce?.cancel();

    if (input.length < 2) {
      setState(() {
        _predictions = [];
        _isLoading = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 450), () async {
      final requestId = ++_searchRequestId;
      if (!mounted) return;
      setState(() => _isLoading = true);

      final predictions = await PlacesService.autocomplete(
        input: input,
        sessionToken: _sessionToken,
      );

      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _predictions = predictions;
        _isLoading = false;
      });
    });
  }

  Future<void> _onSubmitted(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;

    if (_suggestionsFiltrees.isNotEmpty) {
      _onSuggestionLocaleSelected(_suggestionsFiltrees.first);
      return;
    }

    if (_predictions.isNotEmpty) {
      await _onPredictionSelected(_predictions.first);
      return;
    }

    if (trimmed.length >= 2) {
      _searchDebounce?.cancel();
      final requestId = ++_searchRequestId;
      if (mounted) setState(() => _isLoading = true);

      final predictions = await PlacesService.autocomplete(
        input: trimmed,
        sessionToken: _sessionToken,
      );

      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        _predictions = predictions;
        _isLoading = false;
      });

      if (predictions.isNotEmpty) {
        await _onPredictionSelected(predictions.first);
      }
    }
  }

  Future<void> _onPredictionSelected(PlacePrediction prediction) async {
    _searchDebounce?.cancel();
    setState(() => _isLoading = true);
    _controller.text = prediction.mainText;

    final detail = await PlacesService.getPlaceDetail(
      placeId: prediction.placeId,
      sessionToken: _sessionToken,
    );

    _sessionToken = _uuid.v4();
    if (!mounted) return;

    setState(() {
      _isLoading = false;
      _predictions = [];
    });
    _closeSearch();

    if (detail != null) {
      widget.onDestinationSelected(
        detail.name,
        detail.latitude,
        detail.longitude,
      );
    }
  }

  void _onSuggestionLocaleSelected(SuggestionLocale s) {
    _searchDebounce?.cancel();
    _controller.text = s.nom;
    setState(() {
      _predictions = [];
      _isLoading = false;
    });
    _closeSearch();
    widget.onDestinationSelected(s.nom, s.latitude, s.longitude);
  }

  List<Widget> _buildResultChildren() {
    return [
      if (_suggestionsFiltrees.isNotEmpty) ...[
        _buildSectionHeader('Lieux populaires'),
        ..._suggestionsFiltrees.map(_buildSuggestionLocale),
      ],
      if (_predictions.isNotEmpty) ...[
        if (_suggestionsFiltrees.isNotEmpty)
          Divider(height: 1, color: _dividerColor),
        _buildSectionHeader('Résultats'),
        ..._predictions.map(_buildPrediction),
      ],
      if (_isLoading && _predictions.isEmpty && _suggestionsFiltrees.isEmpty)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Color(0xFFFF6B2B),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Recherche en cours...',
                style: TextStyle(color: _subColor, fontSize: 13),
              ),
            ],
          ),
        ),
      if (!_isLoading &&
          _predictions.isEmpty &&
          _suggestionsFiltrees.isEmpty &&
          _controller.text.trim().length >= 2)
        Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Aucun lieu trouvé',
            textAlign: TextAlign.center,
            style: TextStyle(color: _subColor, fontSize: 13),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hauteurEcran = MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final hauteurResultats = (hauteurEcran * 0.42).clamp(180.0, 340.0);
    final resultChildren = _showResults ? _buildResultChildren() : const <Widget>[];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _bgColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _showResults
                  ? const Color(0xFFFF6B2B).withValues(alpha: 0.5)
                  : _dividerColor,
              width: _showResults ? 1.5 : 1,
            ),
          ),
          child: TextField(
            key: const ValueKey('search-destination-field'),
            controller: _controller,
            focusNode: _focusNode,
            textInputAction: TextInputAction.search,
            cursorColor: AppTheme.primary,
            style: TextStyle(color: _textColor),
            onTap: _openSearch,
            onSubmitted: _onSubmitted,
            decoration: InputDecoration(
              filled: false,
              hintText: 'Destination (ex: Sococé, Bingerville...)',
              hintStyle: TextStyle(color: _subColor, fontSize: 14),
              prefixIcon: const Icon(Icons.search,
                  color: Color(0xFFFF6B2B), size: 20),
              suffixIcon: _isLoading
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFF6B2B),
                        ),
                      ),
                    )
                  : _controller.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Effacer',
                          icon: Icon(Icons.clear, color: _subColor, size: 18),
                          onPressed: () {
                            _controller.clear();
                            _searchDebounce?.cancel();
                            setState(() {
                              _predictions = [];
                              _isLoading = false;
                              _suggestionsFiltrees =
                                  suggestionsLocales.take(6).toList();
                            });
                            _focusNode.requestFocus();
                          },
                        )
                      : null,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                  vertical: 16, horizontal: 4),
            ),
            onChanged: _onChanged,
          ),
        ),

        if (_showResults && resultChildren.isNotEmpty)
          Container(
            key: const ValueKey('search-results-container'),
            margin: const EdgeInsets.only(top: 8),
            constraints: widget.useOuterScroll
                ? null
                : BoxConstraints(maxHeight: hauteurResultats),
            decoration: BoxDecoration(
              color: _cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _dividerColor),
              boxShadow: [
                BoxShadow(
                  color: widget.isNight
                      ? AppTheme.darkStroke
                      : Colors.black.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Material(
                color: Colors.transparent,
                child: widget.useOuterScroll
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: resultChildren,
                      )
                    : ListView(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        children: resultChildren,
                      ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSectionHeader(String titre) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Text(
        titre,
        style: TextStyle(
          color: _subColor,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildSuggestionLocale(SuggestionLocale s) {
    return InkWell(
      canRequestFocus: false,
      onTap: () => _onSuggestionLocaleSelected(s),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B2B).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(s.emoji, style: const TextStyle(fontSize: 16)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.nom,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    s.categorie,
                    style: TextStyle(color: _subColor, fontSize: 11),
                  ),
                ],
              ),
            ),
            Icon(Icons.north_west, color: _subColor, size: 14),
          ],
        ),
      ),
    );
  }

  Widget _buildPrediction(PlacePrediction p) {
    return InkWell(
      canRequestFocus: false,
      onTap: () => _onPredictionSelected(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0xFF2196F3).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.place,
                  color: Color(0xFF2196F3), size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.mainText,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    p.secondaryText,
                    style: TextStyle(color: _subColor, fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.north_west, color: _subColor, size: 14),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _focusNode.removeListener(_onFocusChanged);
    _controller.dispose();
    if (widget.focusNode == null) _focusNode.dispose();
    super.dispose();
  }
}
