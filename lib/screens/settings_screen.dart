import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/settings_service.dart';
import '../core/theme/explorer_theme.dart';
import '../app_theme.dart';
import 'tutorial_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ExplorerAmbienceMode _ambienceMode =
      SettingsService.ambienceModeNotifier.value;
  ExplorerGraphicsQuality _graphicsQuality = ExplorerGraphicsQuality.auto;

  @override
  void initState() {
    super.initState();
    SettingsService.ambienceModeNotifier.addListener(_onAmbienceChanged);
    _loadSettings();
  }

  @override
  void dispose() {
    SettingsService.ambienceModeNotifier.removeListener(_onAmbienceChanged);
    super.dispose();
  }

  void _onAmbienceChanged() {
    if (!mounted) return;
    setState(() {
      _ambienceMode = SettingsService.ambienceModeNotifier.value;
    });
  }

  Future<void> _loadSettings() async {
    final mode = await SettingsService.getAmbienceMode();
    final quality = await SettingsService.getExplorerGraphicsQuality();
    if (!mounted) return;
    setState(() {
      _ambienceMode = mode;
      _graphicsQuality = quality;
    });
  }

  bool get _isNight => _ambienceMode.resolve() == ExplorerAmbience.night;

  Color get _bgColor => _isNight ? AppTheme.darkBg : const Color(0xFFF5F5F5);
  Color get _cardColor => _isNight ? AppTheme.darkSurfaceBright : Colors.white;
  Color get _textColor => _isNight ? AppTheme.darkTextPrimary : const Color(0xFF0A0A0A);
  Color get _subTextColor => _isNight ? AppTheme.darkTextSecondary : Colors.grey.shade600;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildSection('Apparence', [
                  _buildAmbienceControl(),
                  _buildQualityControl(),
                ]),

                const SizedBox(height: 8),

                _buildSection('A propos', [
                  _buildTile(
                    icon: Icons.play_circle_outline,
                    titre: 'Tutoriel',
                    description: 'Revoir comment utiliser TransitCI',
                    couleur: const Color(0xFF00C896),
                    onTap: () {
                      HapticFeedback.mediumImpact();
                      Navigator.push(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (_, animation, __) =>
                              const TutorialScreen(fromSettings: true),
                          transitionsBuilder: (_, animation, __, child) {
                            return SlideTransition(
                              position: Tween<Offset>(
                                begin: const Offset(0, 1),
                                end: Offset.zero,
                              ).animate(CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutCubic,
                              )),
                              child: child,
                            );
                          },
                        ),
                      );
                    },
                  ),
                  _buildTile(
                    icon: Icons.info_outline,
                    titre: 'Version',
                    description: 'TransitCI v1.0.0 — MVP Abidjan',
                    couleur: const Color(0xFF2196F3),
                    onTap: () {},
                  ),
                  _buildTile(
                    icon: Icons.favorite_outline,
                    titre: 'Fait avec a Abidjan',
                    description: 'Par l\'équipe TransitCI',
                    couleur: const Color(0xFFFF6B2B),
                    onTap: () {},
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmbienceControl() {
    final resolved = _ambienceMode.resolve();
    final accent = switch (resolved) {
      ExplorerAmbience.twilight => ExplorerTheme.mango,
      ExplorerAmbience.night => ExplorerTheme.lagoon,
      ExplorerAmbience.day => const Color(0xFFFF6B2B),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(ExplorerTheme.radiusSmall),
            ),
            child: Icon(_ambienceMode.icon, color: accent, size: 18),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ambiance carte',
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                Text(
                  _ambienceMode.descriptionFor(),
                  style: TextStyle(color: _subTextColor, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<ExplorerAmbienceMode>(
            value: _ambienceMode,
            dropdownColor: _cardColor,
            style: TextStyle(color: _textColor, fontSize: 13),
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(ExplorerTheme.radiusSmall),
            items: ExplorerAmbienceMode.values
                .map((mode) => DropdownMenuItem(
                      value: mode,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(mode.icon, size: 16, color: accent),
                          const SizedBox(width: 6),
                          Text(mode.label),
                        ],
                      ),
                    ))
                .toList(),
            onChanged: (mode) async {
              if (mode == null) return;
              HapticFeedback.selectionClick();
              await SettingsService.setAmbienceMode(mode);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildQualityControl() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: ExplorerTheme.lagoon.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(ExplorerTheme.radiusSmall),
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: ExplorerTheme.lagoonDeep,
              size: 18,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Qualité graphique',
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                Text(
                  _graphicsQuality.description,
                  style: TextStyle(color: _subTextColor, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<ExplorerGraphicsQuality>(
            value: _graphicsQuality,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(ExplorerTheme.radiusSmall),
            items: ExplorerGraphicsQuality.values
                .map((quality) => DropdownMenuItem(
                      value: quality,
                      child: Text(quality.label),
                    ))
                .toList(),
            onChanged: (quality) async {
              if (quality == null) return;
              HapticFeedback.selectionClick();
              await SettingsService.setExplorerGraphicsQuality(quality);
              if (mounted) setState(() => _graphicsQuality = quality);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 16, 16, 16),
      decoration: BoxDecoration(
        color: _cardColor,
        boxShadow: [
          BoxShadow(
            color: _isNight ? AppTheme.darkStroke : Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _isNight ? AppTheme.darkStroke : Colors.grey.shade100,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.arrow_back, color: _textColor, size: 20),
            ),
          ),
          const SizedBox(width: 14),
          Text(
            'Paramètres',
            style: TextStyle(
              color: _textColor,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String titre, List<Widget> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
          child: Text(
            titre,
            style: TextStyle(
              color: _subTextColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: _cardColor,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: _isNight ? AppTheme.darkStroke : Colors.black.withValues(alpha: 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            children: items.asMap().entries.map((e) {
              final isLast = e.key == items.length - 1;
              return Column(
                children: [
                  e.value,
                  if (!isLast)
                    Divider(
                      height: 1,
                      indent: 56,
                      color: _isNight ? AppTheme.darkStroke : Colors.grey.shade100,
                    ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildTile({
    required IconData icon,
    required String titre,
    required String description,
    required Color couleur,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(
                color: couleur.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: couleur, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titre,
                      style: TextStyle(
                          color: _textColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                  Text(description,
                      style: TextStyle(
                          color: _subTextColor, fontSize: 11)),
                ],
              ),
            ),
            Icon(Icons.chevron_right,
                color: _subTextColor, size: 18),
          ],
        ),
      ),
    );
  }
}
