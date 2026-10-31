import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../app_theme.dart';
import '../../services/favorites_service.dart';
import '../../services/profile_image_service.dart';
import '../../services/settings_service.dart';

class PassagerProfileScreen extends StatefulWidget {
  const PassagerProfileScreen({super.key});

  @override
  State<PassagerProfileScreen> createState() => _PassagerProfileScreenState();
}

class _PassagerProfileScreenState extends State<PassagerProfileScreen> {
  List<DestinationHistory> _historique = [];
  bool _nightMode = false;
  bool _loading = true;
  Uint8List? _avatar;

  static const _orange = Color(0xFFFF6B2B);

  bool get _isNight {
    return _nightMode;
  }

  Color get _bg =>
      _isNight ? const Color(0xFF0A0A0A) : const Color(0xFFF2F3F7);
  Color get _card => _isNight ? const Color(0xFF1A1A1A) : Colors.white;
  Color get _textPrimary =>
      _isNight ? Colors.white : const Color(0xFF0A0A0A);
  Color get _textSecondary =>
      _isNight ? Colors.white60 : Colors.grey.shade500;

  String get _salutation {
    final h = DateTime.now().hour;
    if (h < 12) return 'Bonjour 👋';
    if (h < 18) return 'Bon après-midi 👋';
    return 'Bonsoir 👋';
  }

  String get _kmEstimes {
    final km = _historique.length * 8;
    return km >= 1000 ? '${(km / 1000).toStringAsFixed(1)}k' : '$km';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final nightMode = await SettingsService.getNightMode();
    final hist = await FavoritesService.instance.getHistory();
    final avatar = await ProfileImageService.load();
    if (!mounted) return;
    setState(() {
      _nightMode = nightMode;
      _historique = hist;
      _avatar = avatar;
      _loading = false;
    });
  }

  Future<void> _changeAvatar() async {
    HapticFeedback.lightImpact();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: _orange),
              title: Text('Choisir dans la galerie',
                  style: TextStyle(color: _textPrimary)),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (!kIsWeb)
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined, color: _orange),
                title: Text('Prendre une photo',
                    style: TextStyle(color: _textPrimary)),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
            if (_avatar != null)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Supprimer la photo',
                    style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (action == null) return;
    try {
      if (action == 'remove') {
        await ProfileImageService.remove();
        if (mounted) setState(() => _avatar = null);
        return;
      }
      final bytes = await ProfileImageService.pick(
        action == 'camera' ? ImageSource.camera : ImageSource.gallery,
      );
      if (bytes != null && mounted) setState(() => _avatar = bytes);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible de charger la photo')),
      );
    }
  }

  Future<void> _clearHistory() async {
    HapticFeedback.mediumImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Effacer l\'historique', style: TextStyle(color: _textPrimary)),
        content: Text('Toutes tes destinations récentes seront supprimées.',
            style: TextStyle(color: _textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annuler', style: TextStyle(color: _textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Effacer', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await FavoritesService.instance.clearHistory();
      if (mounted) setState(() => _historique = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: _bg,
        body: const Center(child: CircularProgressIndicator(color: _orange)),
      );
    }

    return Scaffold(
      backgroundColor: _bg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildHeader(context)),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          SliverToBoxAdapter(child: _buildStats()),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          SliverToBoxAdapter(child: _buildSectionTitle('Accès rapides')),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          SliverToBoxAdapter(child: _buildQuickAccess(context)),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          SliverToBoxAdapter(
            child: _buildSectionTitle(
              'Destinations récentes',
              action: _historique.isNotEmpty
                  ? GestureDetector(
                      onTap: _clearHistory,
                      child: Text('Effacer',
                          style: TextStyle(
                              color: Colors.red.shade400,
                              fontSize: 13,
                              fontWeight: FontWeight.w500)),
                    )
                  : null,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          if (_historique.isEmpty)
            SliverToBoxAdapter(child: _buildEmptyHistory())
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, i) => _HistoryTile(
                  destination: _historique[i],
                  card: _card,
                  textPrimary: _textPrimary,
                  textSecondary: _textSecondary,
                   onTap: () {
                      Navigator.pop(context);
                   },
                ),
                childCount: _historique.length > 3 ? 3 : _historique.length,
              ),
            ),
          if (_historique.length > 3)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Text('Voir tout (${_historique.length})',
                      style: const TextStyle(
                          color: _orange,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
          SliverToBoxAdapter(child: _buildSectionTitle('Plus')),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
          SliverToBoxAdapter(child: _buildPlus(context)),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.of(context).padding.bottom + 32),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFFF6B2B), Color(0xFFFF9A5C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: EdgeInsets.fromLTRB(20, topPad + 12, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white, size: 20),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.location_on_rounded, color: Colors.white, size: 13),
                    SizedBox(width: 4),
                    Text('Abidjan, CI',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              GestureDetector(
                onTap: _changeAvatar,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.6), width: 2),
                        image: _avatar == null
                            ? null
                            : DecorationImage(
                                image: MemoryImage(_avatar!), fit: BoxFit.cover),
                      ),
                      child: _avatar == null
                          ? const Icon(Icons.person_rounded, color: Colors.white, size: 32)
                          : null,
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle),
                        child: const Icon(Icons.camera_alt_rounded,
                            size: 12, color: _orange),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_salutation,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 13)),
                    const SizedBox(height: 2),
                    const Text('Passager Transit CI',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('Prêt pour ton prochain trajet ?',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStats() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _StatCard(
            icon: Icons.route_rounded,
            value: '${_historique.length}',
            label: 'Trajets',
            sublabel: 'Au total',
            color: _orange,
            card: _card,
            textPrimary: _textPrimary,
            textSecondary: _textSecondary,
          ),
          const SizedBox(width: 10),
          _StatCard(
            icon: Icons.straighten_rounded,
            value: _kmEstimes,
            label: 'km',
            sublabel: 'Estimés',
            color: const Color(0xFF2196F3),
            card: _card,
            textPrimary: _textPrimary,
            textSecondary: _textSecondary,
          ),
          const SizedBox(width: 10),
          _StatCard(
            icon: Icons.directions_bus_rounded,
            value: _historique.isEmpty ? '0' : '3+',
            label: 'Lignes',
            sublabel: 'Utilisées',
            color: const Color(0xFF00C896),
            card: _card,
            textPrimary: _textPrimary,
            textSecondary: _textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAccess(BuildContext context) {
    final items = [
      _QuickItem(
        icon: Icons.search_rounded,
        label: 'Rechercher\nun trajet',
        color: _orange,
        onTap: () {
          Navigator.pop(context);
        },
      ),
      _QuickItem(
        icon: Icons.smart_toy_outlined,
        label: 'Assistant\nIA',
        color: const Color(0xFF00C896),
        onTap: () => Navigator.pushNamed(context, '/assistant'),
      ),
      _QuickItem(
        icon: Icons.favorite_rounded,
        label: 'Mes\nfavoris',
        color: const Color(0xFFE91E63),
        onTap: () => ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Favoris — bientôt disponible')),
        ),
      ),
      _QuickItem(
        icon: Icons.play_circle_rounded,
        label: 'Mode\ndémo',
        color: const Color(0xFF9C27B0),
        onTap: () => Navigator.pushNamed(context, '/demo'),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.85,
        children: items.map((item) {
          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              item.onTap();
            },
            child: Container(
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2)),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: item.color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(item.icon, color: item.color, size: 20),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPlus(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _PlusCard(
                  icon: Icons.drive_eta_outlined,
                  title: 'Compte Chauffeur',
                  subtitle: 'Gérez vos courses',
                  color: const Color(0xFF2196F3),
                  card: _card,
                  textPrimary: _textPrimary,
                  textSecondary: _textSecondary,
                  onTap: () =>
                      Navigator.pushNamed(context, '/chauffeur/login'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PlusCard(
                  icon: Icons.settings_outlined,
                  title: 'Paramètres',
                  subtitle: 'Personnaliser l\'app',
                  color: _orange,
                  card: _card,
                  textPrimary: _textPrimary,
                  textSecondary: _textSecondary,
                  onTap: () => Navigator.pushNamed(context, '/settings'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _ActionTile(
            icon: Icons.help_outline_rounded,
            label: 'Aide et support (IA)',
            subtitle: 'Poser une question à l\'assistant',
            color: const Color(0xFF00C896),
            card: _card,
            textPrimary: _textPrimary,
            textSecondary: _textSecondary,
            onTap: () => Navigator.pushNamed(context, '/assistant'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, {Widget? action}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Text(title,
              style: TextStyle(
                  color: _textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800)),
          if (action != null) ...[const Spacer(), action],
        ],
      ),
    );
  }

  Widget _buildEmptyHistory() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: _card, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            Icon(Icons.history_rounded,
                color: _textSecondary.withValues(alpha: 0.5), size: 28),
            const SizedBox(width: 14),
            Text('Aucune destination récente',
                style: TextStyle(color: _textSecondary, fontSize: 13)),
          ],
        ),
      ),
    );
  }
}

// ── Widgets internes ──────────────────────────────────────────────────

class _QuickItem {
  const _QuickItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.sublabel,
    required this.color,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
  });
  final IconData icon;
  final String value;
  final String label;
  final String sublabel;
  final Color color;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.05), blurRadius: 8,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(height: 8),
            RichText(
              textAlign: TextAlign.center,
              text: TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                        color: textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: ' $label',
                    style: TextStyle(
                        color: color,
                        fontSize: 11,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            Text(sublabel,
                style: TextStyle(color: textSecondary, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.destination,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });
  final DestinationHistory destination;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.04), blurRadius: 6),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFF6B2B).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.location_on_outlined,
                color: Color(0xFFFF6B2B), size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(destination.name,
                    style: TextStyle(
                        color: textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(_formatDate(destination.visitedAt),
                    style: TextStyle(color: textSecondary, fontSize: 11)),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B2B).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: const Color(0xFFFF6B2B).withValues(alpha: 0.3)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Reprendre',
                      style: TextStyle(
                          color: Color(0xFFFF6B2B),
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                  SizedBox(width: 4),
                  Icon(Icons.arrow_forward_ios_rounded,
                      color: Color(0xFFFF6B2B), size: 10),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 60) return 'Il y a ${diff.inMinutes} min · Dernière visite';
    if (diff.inHours < 24) return 'Il y a ${diff.inHours}h · Dernière visite';
    if (diff.inDays == 1) return 'Hier · Dernière visite';
    return 'Il y a ${diff.inDays} jours · Dernière visite';
  }
}

class _PlusCard extends StatelessWidget {
  const _PlusCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            Text(title,
                style: TextStyle(
                    color: textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(subtitle,
                style: TextStyle(color: textSecondary, fontSize: 11)),
            const SizedBox(height: 8),
            Row(children: [
              const Spacer(),
              Icon(Icons.arrow_forward_rounded, color: color, size: 16),
            ]),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.04), blurRadius: 6),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          color: textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(color: textSecondary, fontSize: 11)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios_rounded,
                color: textSecondary, size: 14),
          ],
        ),
      ),
    );
  }
}
