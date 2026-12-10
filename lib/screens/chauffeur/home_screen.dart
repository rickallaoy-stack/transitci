import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/chauffeur_service.dart';
import 'chauffeur_theme.dart';
import 'widgets/chauffeur_ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.nom});

  /// Nom du chauffeur chargé par la garde, pour l'en-tête.
  final String? nom;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final supabase = Supabase.instance.client;
  final ChauffeurService _service = ChauffeurService();

  bool _enService = false;
  bool _chargementInitial = true;
  bool _envoiEnCours = false;
  String? _ligneSelectionnee;
  Timer? _gpsTimer;

  /// Incrémenté à chaque arrêt (ou dispose) : un envoi GPS encore en vol
  /// devient obsolète et ne doit pas recréer la ligne supprimée.
  int _generation = 0;

  List<Map<String, dynamic>> _lignes = [];
  List<Map<String, dynamic>> _activitesRecentes = [];

  double _gainsAujourdhui = 0;
  int _nombreTrajets = 0;
  double _noteChauffeur = 0;
  int _tempsActifMinutes = 0;

  StreamSubscription? _activitesSub;
  StreamSubscription? _trajetsSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialiser();
  }

  Future<void> _initialiser() async {
    await Future.wait([
      _chargerLignes(),
      _chargerStats(),
    ]);
    _ecouterActivitesTempsReel();
    _ecouterTrajetsTempsReel();
    if (mounted) setState(() => _chargementInitial = false);
  }

  Future<void> _chargerLignes() async {
    try {
      final lignes = await _service.recupererLignes();
      if (mounted) setState(() => _lignes = lignes);
    } catch (e) {
      debugPrint('Erreur chargement lignes: $e');
    }
  }

  Future<void> _chargerStats() async {
    try {
      final stats = await _service.recupererStatsJour();
      final note = await _service.recupererNoteMoyenne();
      final temps = await _service.recupererTempsActifMinutes();
      final activites = await _service.recupererActivitesRecentes();

      if (!mounted) return;
      setState(() {
        _gainsAujourdhui = (stats['gains_jour'] as num).toDouble();
        _nombreTrajets = stats['nombre_trajets'] as int;
        _noteChauffeur = (note['note_moyenne'] as num).toDouble();
        _tempsActifMinutes = temps;
        _activitesRecentes = activites;
      });
    } catch (e) {
      debugPrint('Erreur chargement stats: $e');
    }
  }

  // Met à jour le fil d'activité en direct dès qu'une ligne change côté serveur
  void _ecouterActivitesTempsReel() {
    _activitesSub = _service.streamActivites().listen((data) {
      if (mounted) setState(() => _activitesRecentes = data);
    });
  }

  // Recalcule gains + nombre de trajets dès qu'un trajet est ajouté
  void _ecouterTrajetsTempsReel() {
    _trajetsSub = _service.streamTrajetsAujourdhui().listen((data) {
      if (!mounted) return;
      final termines = data.where((t) => t['statut'] == 'termine');
      final total = termines.fold<double>(
        0,
        (somme, t) => somme + (t['montant'] as num).toDouble(),
      );
      setState(() {
        _nombreTrajets = termines.length;
        _gainsAujourdhui = total;
      });
    });
  }

  Future<void> _toggleService() async {
    if (_ligneSelectionnee == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sélectionnez une ligne d\'abord')),
      );
      return;
    }

    if (_enService) {
      await _arreterService();
    } else {
      await _demarrerService();
    }
  }

  Future<void> _demarrerService() async {
    if (_enService || _gpsTimer != null) return;

    final permissionOk = await _demanderPermissionGPS();
    if (!permissionOk) return;

    try {
      await _service.demarrerSession(_ligneSelectionnee!);
      _generation++;
      await _envoyerPosition();

      _demarrerTimerGps();

      if (!mounted) return;
      setState(() => _enService = true);
    } catch (e) {
      if (!mounted) return;
      _afficherMessage('Erreur au démarrage: $e');
    }
  }

  void _demarrerTimerGps() {
    _gpsTimer?.cancel();
    _gpsTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _envoyerPosition();
    });
  }

  Future<void> _arreterService() async {
    // Invalide un éventuel envoi en cours avant de supprimer la ligne.
    _generation++;
    _gpsTimer?.cancel();
    _gpsTimer = null;

    try {
      // Position + toutes les sessions ouvertes (pas seulement la session
      // courante, qui peut être perdue si l'app a redémarré).
      await _service.arreterProprement();
      await _service.arreterSession();
    } catch (e) {
      debugPrint('Erreur arrêt service: $e');
    }

    if (!mounted) return;
    setState(() => _enService = false);
    await _chargerStats();
  }

  Future<bool> _demanderPermissionGPS() async {
    final serviceActif = await Geolocator.isLocationServiceEnabled();
    if (!serviceActif) {
      _afficherMessage('Activez la localisation sur votre téléphone');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _afficherMessage('Permission GPS refusée');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _afficherMessage('Permission GPS bloquée. Activez-la dans les réglages.');
      return false;
    }

    return true;
  }

  void _afficherMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _envoyerPosition() async {
    // Anti-chevauchement : si l'acquisition GPS précédente n'est pas terminée,
    // on saute ce tick plutôt que d'empiler les requêtes.
    if (_envoiEnCours) return;
    _envoiEnCours = true;
    final generation = _generation;

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );

      // Le service a été arrêté pendant l'acquisition : on n'écrit pas.
      if (generation != _generation) return;

      await _service.envoyerPosition(
        ligneId: _ligneSelectionnee!,
        latitude: position.latitude,
        longitude: position.longitude,
        vitesse: position.speed,
      );
    } catch (e) {
      debugPrint('Erreur envoi position: $e');
    } finally {
      _envoiEnCours = false;
    }
  }

  String _nomLigneSelectionnee() {
    if (_ligneSelectionnee == null) return '';
    final ligne = _lignes.firstWhere(
      (l) => l['id'] == _ligneSelectionnee,
      orElse: () => {},
    );
    return (ligne['nom'] as String?) ?? '';
  }

  String _formaterTempsActif() {
    final heures = _tempsActifMinutes ~/ 60;
    final minutes = _tempsActifMinutes % 60;
    if (heures == 0) return '${minutes}min';
    return '${heures}h${minutes.toString().padLeft(2, '0')}';
  }

  String _initiales() {
    final source = (widget.nom?.trim().isNotEmpty ?? false)
        ? widget.nom!.trim()
        : (supabase.auth.currentUser?.email ?? '');
    if (source.isEmpty) return '??';
    final parties =
        source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parties.length >= 2) {
      return (parties[0][0] + parties[1][0]).toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    // En arrière-plan on ne supprime PAS la position et on ne clôt PAS la
    // session : le chauffeur reste visible sur la carte. On suspend seulement
    // l'envoi pour ne pas empiler des requêtes inutiles.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _gpsTimer?.cancel();
      _gpsTimer = null;
      return;
    }

    if (state == AppLifecycleState.resumed && _enService && _gpsTimer == null) {
      _demarrerTimerGps();
      _envoyerPosition();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _gpsTimer?.cancel();
    _gpsTimer = null;

    // Nettoyage au mieux : dispose() ne peut pas attendre. Si le service
    // tournait encore (route remplacée sans arrêt explicite), on supprime la
    // position et on clôt les sessions ; sans utilisateur connecté, la méthode
    // ne fait rien.
    if (_enService) {
      unawaited(_service.arreterProprement());
    }

    _activitesSub?.cancel();
    _trajetsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _chargementInitial
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _chargerStats,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ChauffeurContent(
                    maxWidth: ChauffeurTheme.maxContentWidth,
                    padding: const EdgeInsets.all(ChauffeurTheme.gapL),
                    child: ChauffeurCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _buildHeader(),
                          _buildBody(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  // ---------- En-tête ----------
  Widget _buildHeader() {
    final theme = Theme.of(context);
    final onHeader = theme.colorScheme.onPrimary;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXl,
        ChauffeurTheme.gapXxl,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [ChauffeurTheme.orangeDeep, ChauffeurTheme.orangeDeepest],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: onHeader.withValues(alpha: 0.18),
                      borderRadius:
                          BorderRadius.circular(ChauffeurTheme.radiusM),
                    ),
                    child: Icon(
                      Icons.directions_car_filled,
                      color: onHeader,
                      size: 17,
                    ),
                  ),
                  const SizedBox(width: ChauffeurTheme.gapS),
                  Text(
                    'Transit CI Pro',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: onHeader,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: () =>
                        _afficherMessage('Notifications bientôt disponibles.'),
                    icon: const Icon(Icons.notifications_outlined, size: 18),
                    color: onHeader,
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: ChauffeurTheme.gapXs),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: onHeader.withValues(alpha: 0.22),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _initiales(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: onHeader,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: ChauffeurTheme.gapM),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bonjour',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: onHeader,
                      ),
                    ),
                    const SizedBox(height: ChauffeurTheme.gapXs),
                    Text(
                      'Prêt à démarrer ?',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: onHeader,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: ChauffeurTheme.gapM,
                  vertical: ChauffeurTheme.gapXs,
                ),
                decoration: BoxDecoration(
                  color: onHeader.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(ChauffeurTheme.radiusPill),
                ),
                child: Row(
                  children: [
                    Icon(Icons.star, color: onHeader, size: 12),
                    const SizedBox(width: ChauffeurTheme.gapXs),
                    Text(
                      _noteChauffeur > 0
                          ? _formatNumber(_noteChauffeur, 1)
                          : '—',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: onHeader,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------- Corps principal ----------
  Widget _buildBody() {
    return Transform.translate(
      offset: const Offset(0, -10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ChauffeurTheme.gapL,
          0,
          ChauffeurTheme.gapL,
          ChauffeurTheme.gapXl,
        ),
        child: Column(
          children: [
            _buildSelecteurLigne(),
            const SizedBox(height: ChauffeurTheme.gapL),
            _buildBoutonService(),
            const SizedBox(height: ChauffeurTheme.gapL),
            _buildStatsCards(),
            const SizedBox(height: ChauffeurTheme.gapM),
            _buildActiviteRecente(),
            const SizedBox(height: ChauffeurTheme.gapM),
            _buildBandeauConnexion(),
          ],
        ),
      ),
    );
  }

  Widget _buildSelecteurLigne() {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ChauffeurTheme.gapM,
        vertical: ChauffeurTheme.gapXs,
      ),
      decoration: BoxDecoration(
        color: ChauffeurTheme.surfaceMuted,
        borderRadius: BorderRadius.circular(ChauffeurTheme.radiusField),
        border: Border.all(color: ChauffeurTheme.border),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.alt_route,
            size: 18,
            color: ChauffeurTheme.textTertiary,
          ),
          const SizedBox(width: ChauffeurTheme.gapS),
          Expanded(
            child: _lignes.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: ChauffeurTheme.gapM,
                    ),
                    child: Text(
                      'Aucune ligne disponible',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _ligneSelectionnee,
                      hint: Text(
                        'Sélectionner votre ligne',
                        style: theme.textTheme.bodyMedium,
                      ),
                      style: theme.textTheme.bodyMedium,
                      dropdownColor: theme.colorScheme.surface,
                      borderRadius:
                          BorderRadius.circular(ChauffeurTheme.radiusField),
                      items: _lignes.map((ligne) {
                        return DropdownMenuItem<String>(
                          value: ligne['id'] as String,
                          child: Text(
                            ligne['nom'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: _enService
                          ? null
                          : (value) =>
                              setState(() => _ligneSelectionnee = value),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBoutonService() {
    final theme = Theme.of(context);
    final onFilled = theme.colorScheme.onPrimary;
    final couleurFond =
        _enService ? ChauffeurTheme.dangerSoft : ChauffeurTheme.orangeTint;
    final couleurPlein =
        _enService ? ChauffeurTheme.danger : ChauffeurTheme.orangeDeep;

    return Column(
      children: [
        GestureDetector(
          onTap: _toggleService,
          child: SizedBox(
            width: ChauffeurTheme.serviceButtonSize,
            height: ChauffeurTheme.serviceButtonSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: ChauffeurTheme.serviceButtonSize,
                  height: ChauffeurTheme.serviceButtonSize,
                  decoration: BoxDecoration(
                    color: couleurFond,
                    shape: BoxShape.circle,
                  ),
                ),
                Container(
                  width: ChauffeurTheme.serviceButtonInnerSize,
                  height: ChauffeurTheme.serviceButtonInnerSize,
                  decoration: BoxDecoration(
                    color: couleurPlein,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: couleurPlein.withValues(alpha: 0.28),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _enService
                            ? Icons.stop_rounded
                            : Icons.play_arrow_rounded,
                        color: onFilled,
                        size: 34,
                      ),
                      const SizedBox(height: ChauffeurTheme.gapS),
                      Text(
                        _enService ? 'En service' : 'Démarrer',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: onFilled,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: ChauffeurTheme.gapM),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: _enService
                    ? ChauffeurTheme.success
                    : ChauffeurTheme.textTertiary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: ChauffeurTheme.gapS),
            Flexible(
              child: Text(
                _enService
                    ? 'En service — ${_nomLigneSelectionnee()}'
                    : 'Hors service',
                style: theme.textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatsCards() {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            icone: Icons.payments_outlined,
            couleurIcone: ChauffeurTheme.orangeDeep,
            label: 'Gains aujourd\'hui',
            valeur: '${_formatNumber(_gainsAujourdhui, 0)} F',
          ),
        ),
        const SizedBox(width: ChauffeurTheme.gapM),
        Expanded(
          child: _statCard(
            icone: Icons.timer_outlined,
            couleurIcone: ChauffeurTheme.orangeText,
            label: 'Temps actif',
            valeur: _formaterTempsActif(),
            note: '$_nombreTrajets trajets',
          ),
        ),
      ],
    );
  }

  Widget _statCard({
    required IconData icone,
    required Color couleurIcone,
    required String label,
    required String valeur,
    String? note,
  }) {
    final theme = Theme.of(context);

    return ChauffeurCard(
      color: ChauffeurTheme.surfaceMuted,
      border: false,
      radius: ChauffeurTheme.radiusField,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 16, color: couleurIcone),
          const SizedBox(height: ChauffeurTheme.gapS),
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: ChauffeurTheme.gapXs),
          Text(valeur, style: theme.textTheme.headlineSmall),
          if (note != null) ...[
            const SizedBox(height: ChauffeurTheme.gapXs),
            Text(note, style: theme.textTheme.labelSmall),
          ],
        ],
      ),
    );
  }

  Widget _buildActiviteRecente() {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Activité récente', style: theme.textTheme.titleSmall),
        const SizedBox(height: ChauffeurTheme.gapS),
        if (_activitesRecentes.isEmpty)
          const ChauffeurEmptyState(
            icon: Icons.history,
            message: 'Aucune activité pour le moment',
          )
        else
          ..._activitesRecentes.map((activite) {
            final type = activite['type'] as String;
            final estTrajet = type == 'trajet';
            final montant = activite['montant'];
            final montantFormatte = montant is num
                ? montant
                : num.tryParse(montant?.toString() ?? '');

            return Container(
              padding: const EdgeInsets.symmetric(
                vertical: ChauffeurTheme.gapS,
              ),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: ChauffeurTheme.border,
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: estTrajet
                          ? ChauffeurTheme.orangeTint
                          : ChauffeurTheme.orangeTintAlt,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      estTrajet ? Icons.check : Icons.info_outline,
                      size: 14,
                      color: estTrajet
                          ? ChauffeurTheme.orangeDeep
                          : ChauffeurTheme.orangeText,
                    ),
                  ),
                  const SizedBox(width: ChauffeurTheme.gapS),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activite['titre'] as String,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: ChauffeurTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: ChauffeurTheme.gapXs),
                        Text(
                          _formaterDate(activite['created_at'] as String),
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  if (montantFormatte != null)
                    Text(
                      '+${montantFormatte.toStringAsFixed(0)}F',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: ChauffeurTheme.orangeDeep,
                      ),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  String _formatNumber(num? value, int digits) {
    if (value == null || !value.isFinite) return '0';
    return value.toStringAsFixed(digits);
  }

  String _formaterDate(String iso) {
    final date = DateTime.parse(iso).toLocal();
    final diff = DateTime.now().difference(date);

    if (diff.inMinutes < 1) return 'À l\'instant';
    if (diff.inMinutes < 60) return 'Il y a ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Il y a ${diff.inHours}h';
    return 'Il y a ${diff.inDays}j';
  }

  Widget _buildBandeauConnexion() {
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: ChauffeurTheme.gapM,
        vertical: ChauffeurTheme.gapS,
      ),
      decoration: BoxDecoration(
        color: ChauffeurTheme.orangeTintAlt,
        borderRadius: BorderRadius.circular(ChauffeurTheme.radiusM),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.bolt,
            size: 16,
            color: ChauffeurTheme.orangeDeep,
          ),
          const SizedBox(width: ChauffeurTheme.gapS),
          Expanded(
            child: Text(
              _enService
                  ? 'Connexion stable — position mise à jour toutes les 10s'
                  : 'GPS inactif — démarrez le service pour partager votre position',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
