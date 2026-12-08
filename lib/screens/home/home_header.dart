import 'package:flutter/material.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.isNightMode,
    required this.isLoading,
    required this.isNight,
    required this.onNightModeChanged,
    this.isOffline = false,
    this.lastSync,
  });

  final bool isNightMode;
  final bool isLoading;
  final bool isNight;
  final ValueChanged<bool> onNightModeChanged;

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
            _NightModeButton(
              isNightMode: isNightMode,
              isNight: isNight,
              onChanged: onNightModeChanged,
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

class _NightModeButton extends StatelessWidget {
  const _NightModeButton({
    required this.isNightMode,
    required this.isNight,
    required this.onChanged,
  });

  final bool isNightMode;
  final bool isNight;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final pillBg = isNightMode
        ? const Color.fromRGBO(24, 175, 192, 0.2)
        : (isNight
            ? const Color.fromRGBO(255, 255, 255, 0.15)
            : Colors.grey.shade200);
    final pillBorder = isNightMode
        ? const Color(0xFF18AFC0)
        : (isNight ? Colors.white24 : Colors.grey.shade300);

    return GestureDetector(
      onTap: () async {
        final newValue = !isNightMode;
        onChanged(newValue);
      },
      child: Tooltip(
        message: isNightMode ? 'Passer au mode jour' : 'Passer au mode nuit',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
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
                isNightMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 18,
                color: isNightMode
                    ? const Color(0xFF18AFC0)
                    : (isNight ? Colors.white70 : Colors.grey.shade700),
              ),
              const SizedBox(width: 5),
              Text(
                isNightMode ? 'Jour' : 'Nuit',
                style: TextStyle(
                  color: isNight ? Colors.white : const Color(0xFF16343B),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
