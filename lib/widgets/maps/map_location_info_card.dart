import 'dart:ui';

import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

import 'map_popup_overlay.dart';

/// Solid circular anchor marker for an arbitrary selected map point.
/// The selection aura is rendered organically by [MapPopupOverlayLayer].
class MapLocationDot extends StatelessWidget {
  const MapLocationDot({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return SizedBox(
      width: 38,
      height: 38,
      child: Center(
        child: Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colorScheme.primary,
            border: Border.all(
              color: colorScheme.surface,
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.black.withValues(alpha: isDark ? 0.45 : 0.22),
                blurRadius: 5,
                offset: const Offset(0, 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Frosted-glass pop-up card for an arbitrary point picked on the map
/// (right-click on desktop or long-press on mobile), matching [StopInfoCard]
/// and [VehicleInfoCard].
class MapLocationInfoCard extends StatelessWidget {
  final LatLng point;
  final String? locationName;
  final bool isLoading;
  final VoidCallback onPlanFrom;
  final VoidCallback onPlanTo;

  const MapLocationInfoCard({
    super.key,
    required this.point,
    required this.locationName,
    this.isLoading = false,
    required this.onPlanFrom,
    required this.onPlanTo,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isEmbedded = MapPopupGlassScope.isEmbedded(context);

    final fallbackName =
        AppTexts.isHungarian ? 'Kijelölt hely' : 'Selected location';
    final displayName = (locationName != null && locationName!.trim().isNotEmpty)
        ? locationName!.trim()
        : fallbackName;

    final innerContent = Container(
      constraints: BoxConstraints(
        minWidth: 224,
        maxWidth: isEmbedded ? 288 : 296,
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.place_rounded,
                size: 16,
                color: colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: isLoading
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(
                            child: Text(
                              AppTexts.isHungarian
                                  ? 'Cím betöltése...'
                                  : 'Loading address...',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Text(
                        displayName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(
              '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            height: 1,
            color: colorScheme.outlineVariant.withValues(
              alpha: isDark ? 0.25 : 0.35,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _ActionButton(
            icon: Icons.trip_origin_rounded,
            label: AppTexts.isHungarian ? 'Tervezés innen' : 'Plan from here',
            onTap: onPlanFrom,
            filled: false,
          ),
          const SizedBox(height: 7),
          _ActionButton(
            icon: Icons.directions_rounded,
            label: AppTexts.isHungarian ? 'Tervezés ide' : 'Plan here',
            onTap: onPlanTo,
            filled: true,
          ),
        ],
      ),
    );

    if (isEmbedded) {
      return innerContent;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
        child: Container(
          decoration: BoxDecoration(
            color: isDark
                ? colorScheme.surface.withValues(alpha: 0.70)
                : colorScheme.surface.withValues(alpha: 0.66),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(
                alpha: isDark ? 0.42 : 0.58,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.black.withValues(alpha: isDark ? 0.34 : 0.14),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: innerContent,
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.filled,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final backgroundColor = filled
        ? colorScheme.primary
        : colorScheme.primary.withValues(alpha: isDark ? 0.14 : 0.08);
    final foregroundColor =
        filled ? colorScheme.onPrimary : colorScheme.primary;
    final border = filled
        ? null
        : Border.all(
            color: colorScheme.primary.withValues(alpha: isDark ? 0.42 : 0.35),
          );

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: border,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: foregroundColor),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
