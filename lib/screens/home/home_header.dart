import 'package:flutter/material.dart';
import '../../core/theme/explorer_theme.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.ambienceMode,
    required this.resolvedAmbience,
    required this.isLoading,
    required this.isNight,
    required this.onAmbienceModeChanged,
    this.isOffline = false,
    this.lastSync,
  });

  final ExplorerAmbienceMode ambienceMode;
  final ExplorerAmbience resolvedAmbience;
  final bool isLoading;
  final bool isNight;
  final ValueChanged<ExplorerAmbienceMode> onAmbienceModeChanged;

  /// `true` quand les données affichées proviennent du cache Hive.
  final bool isOffline;

  /// Date de la dernière synchronisation réseau réussie, si connue.
  final DateTime? lastSync;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B2B),
                borderRadius: BorderRadius.circular(10),
                boxShadow: const [
                  BoxShadow(
                    color: Color.fromRGBO(255, 107, 43, 0.35),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: const Text(
                'Transit',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'CI',
              style: TextStyle(
                color: isNight ? Colors.white : const Color(0xFF0A0A0A),
                fontWeight: FontWeight.w900,
                fontSize: 17,
              ),
            ),
            const Spacer(),
            _AmbienceModeButton(
              ambienceMode: ambienceMode,
              resolvedAmbience: resolvedAmbience,
              isNight: isNight,
              onChanged: onAmbienceModeChanged,
            ),
          ],
        ),
        if (isOffline) ...[
          const SizedBox(height: 6),
          _OfflineBadge(isNight: isNight, lastSync: lastSync),
        ],
      ],
    );
  }
}

class _OfflineBadge extends StatelessWidget {
  const _OfflineBadge({required this.isNight, this.lastSync});

  final bool isNight;
  final DateTime? lastSync;

  String get _label {
    final sync = lastSync;
    if (sync == null) return 'Hors ligne — cache local';
    final d = sync.toLocal();
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    final hh = d.hour.toString().padLeft(2, '0');
    final min = d.minute.toString().padLeft(2, '0');
    return 'Hors ligne — données du $dd/$mm à $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isNight ? const Color(0x33241A00) : const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFFFFB300).withValues(alpha: 0.75),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 14,
            color: Color(0xFFE65100),
          ),
          const SizedBox(width: 5),
          Text(
            _label,
            style: TextStyle(
              color: isNight ? const Color(0xFFFFD180) : const Color(0xFF8A4B00),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AmbienceModeButton extends StatelessWidget {
  const _AmbienceModeButton({
    required this.ambienceMode,
    required this.resolvedAmbience,
    required this.isNight,
    required this.onChanged,
  });

  final ExplorerAmbienceMode ambienceMode;
  final ExplorerAmbience resolvedAmbience;
  final bool isNight;
  final ValueChanged<ExplorerAmbienceMode> onChanged;

  Color get _accentColor => switch (resolvedAmbience) {
    ExplorerAmbience.night => ExplorerTheme.lagoon,
    ExplorerAmbience.twilight => ExplorerTheme.mango,
    ExplorerAmbience.day => ExplorerTheme.lagoonDeep,
  };

  @override
  Widget build(BuildContext context) {
    final isTwilight = resolvedAmbience == ExplorerAmbience.twilight;
    final pillBg = isNight
        ? const Color.fromRGBO(24, 175, 192, 0.2)
        : (isTwilight
            ? const Color.fromRGBO(245, 167, 66, 0.22)
            : Colors.white.withValues(alpha: 0.92));
    final pillBorder = isNight
        ? ExplorerTheme.lagoon
        : (isTwilight ? ExplorerTheme.mango : Colors.grey.shade300);
    final labelColor = isNight ? Colors.white : ExplorerTheme.ink;
    final menuBg = isNight ? ExplorerTheme.nightSurface : Colors.white;

    return PopupMenuButton<ExplorerAmbienceMode>(
      key: const ValueKey('ambience-mode-button'),
      tooltip: 'Choisir l’ambiance de la carte',
      initialValue: ambienceMode,
      offset: const Offset(0, 52),
      color: menuBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => ExplorerAmbienceMode.values.map((mode) {
        final selected = mode == ambienceMode;
        final itemLabel = mode == ExplorerAmbienceMode.auto
            ? '${mode.label} (${mode.resolve().label})'
            : mode.label;
        final itemAccent = switch (mode) {
          ExplorerAmbienceMode.twilight => ExplorerTheme.mango,
          ExplorerAmbienceMode.night => ExplorerTheme.lagoon,
          _ => ExplorerTheme.lagoonDeep,
        };
        return PopupMenuItem<ExplorerAmbienceMode>(
          key: ValueKey('ambience-mode-${mode.name}'),
          value: mode,
          child: Row(
            children: [
              Icon(
                mode.icon,
                size: 18,
                color: selected
                    ? itemAccent
                    : (isNight ? Colors.white70 : Colors.grey.shade700),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  itemLabel,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, size: 16, color: itemAccent),
            ],
          ),
        );
      }).toList(),
      child: Container(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: pillBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: pillBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ambienceMode == ExplorerAmbienceMode.auto
                  ? Icons.brightness_auto_rounded
                  : resolvedAmbience.icon,
              size: 18,
              color: _accentColor,
            ),
            const SizedBox(width: 5),
            Text(
              ambienceMode.label,
              style: TextStyle(
                color: labelColor,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: isNight ? Colors.white70 : Colors.grey.shade700,
            ),
          ],
        ),
      ),
    );
  }
}
