import 'package:flutter/material.dart';
import '../../app_theme.dart';

class HomeMapControls extends StatelessWidget {
  const HomeMapControls({
    super.key,
    required this.followUser,
    required this.onToggleFollow,
    required this.selectingDepartureMode,
    required this.onToggleDepartureMode,
    required this.is3DMode,
    required this.onToggle3D,
    this.hasCustomDeparture = false,
    this.onResetDeparture,
    required this.isNight,
  });

  final bool followUser;
  final VoidCallback onToggleFollow;
  final bool selectingDepartureMode;
  final VoidCallback onToggleDepartureMode;
  final bool is3DMode;
  final VoidCallback onToggle3D;
  final bool hasCustomDeparture;
  final VoidCallback? onResetDeparture;

  /// Mode nuit de l'application (et non la luminosité du thème système :
  /// les deux étaient désynchronisés et les boutons apparaissaient noirs
  /// sur la carte claire).
  final bool isNight;

  @override
  Widget build(BuildContext context) {
    final btnBg = isNight ? AppTheme.darkSurfaceBright : Colors.white;
    final btnIcon = isNight ? AppTheme.darkTextPrimary : const Color(0xFF333333);
    final shadow = BoxShadow(
      color: isNight ? AppTheme.darkStroke : Colors.black.withAlpha(46),
      blurRadius: 12,
      offset: const Offset(0, 3),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onToggleFollow,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: followUser
                  ? AppTheme.primary
                  : btnBg,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [shadow],
            ),
            child: Icon(
              Icons.my_location,
              color: followUser ? Colors.white : btnIcon,
              size: 24,
            ),
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: onToggle3D,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: is3DMode ? AppTheme.primary : btnBg,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [shadow],
            ),
            child: Icon(
              Icons.view_in_ar_rounded,
              color: is3DMode ? Colors.white : btnIcon,
              size: 22,
            ),
          ),
        ),
        if (hasCustomDeparture || selectingDepartureMode) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: selectingDepartureMode ? onToggleDepartureMode : (onResetDeparture ?? onToggleDepartureMode),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: selectingDepartureMode
                    ? AppTheme.primary
                    : (hasCustomDeparture ? AppTheme.primary.withValues(alpha: 0.15) : btnBg),
                borderRadius: BorderRadius.circular(14),
                border: hasCustomDeparture && !selectingDepartureMode
                    ? Border.all(color: AppTheme.primary, width: 1.5)
                    : null,
                boxShadow: [shadow],
              ),
              child: Icon(
                selectingDepartureMode ? Icons.close : Icons.location_pin,
                color: selectingDepartureMode
                    ? Colors.white
                    : (hasCustomDeparture ? AppTheme.primary : btnIcon),
                size: 22,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
