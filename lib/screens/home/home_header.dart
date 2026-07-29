import 'package:flutter/material.dart';

import '../../services/settings_service.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.autoTheme,
    required this.isLoading,
    required this.isNight,
    required this.onAutoThemeChanged,
  });

  final bool autoTheme;
  final bool isLoading;
  final bool isNight;
  final ValueChanged<bool> onAutoThemeChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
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
        _GpsIndicator(isNight: isNight),
const SizedBox(width: 8),
      _AutoThemeButton(
        autoTheme: autoTheme,
        isNight: isNight,
        onChanged: onAutoThemeChanged,
      ),
    ],
    );
  }
}

class _AutoThemeButton extends StatelessWidget {
  const _AutoThemeButton({
    required this.autoTheme,
    required this.isNight,
    required this.onChanged,
  });

  final bool autoTheme;
  final bool isNight;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final pillBg = autoTheme
        ? const Color.fromRGBO(255, 107, 43, 0.2)
        : (isNight
            ? const Color.fromRGBO(255, 255, 255, 0.15)
            : Colors.grey.shade200);
    final pillBorder = autoTheme
        ? const Color(0xFFFF6B2B)
        : (isNight ? Colors.white24 : Colors.grey.shade300);

    return GestureDetector(
      onTap: () async {
        final newValue = !autoTheme;
        await SettingsService.setAutoTheme(newValue);
        onChanged(newValue);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: pillBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: pillBorder),
        ),
        child: Icon(
          autoTheme ? Icons.brightness_auto : Icons.wb_sunny,
          size: 14,
          color: autoTheme
              ? const Color(0xFFFF6B2B)
              : (isNight ? Colors.white54 : Colors.grey.shade700),
        ),
      ),
    );
  }
}

class _GpsIndicator extends StatelessWidget {
  const _GpsIndicator({required this.isNight});
  final bool isNight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isNight
            ? const Color.fromRGBO(255, 255, 255, 0.15)
            : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color.fromRGBO(0, 200, 150, 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.circle, size: 7, color: Color(0xFF00C896)),
          const SizedBox(width: 4),
          Text(
            'GPS actif',
            style: TextStyle(
              color: isNight ? Colors.white : const Color(0xFF0A0A0A),
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}