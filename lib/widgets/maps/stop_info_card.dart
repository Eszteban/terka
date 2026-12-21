import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';
import 'package:terka/theme/terka_semantic_colors.dart';

import '../../models/trip_stop_quick_info.dart';
import 'map_popup_overlay.dart';

/// Frosted-glass pop-up card for transit stops, matching [VehicleInfoCard]'s
/// translucency and displaying upcoming departures within 2 hours.
class StopInfoCard extends StatelessWidget {
  static const String _spanFontFamily = 'MNR2007';
  static const double _spanFontScale = 28 / 16;

  final String stopName;
  final List<TripStopQuickRoute> lines;
  final List<TripStopQuickDeparture> upcomingDepartures;
  final bool isLoading;
  final VoidCallback? onTap;
  final DateTime? nowUtc;

  const StopInfoCard({
    super.key,
    required this.stopName,
    required this.lines,
    this.upcomingDepartures = const [],
    this.isLoading = false,
    this.onTap,
    this.nowUtc,
  });

  String _formatCountdown(TripStopQuickDeparture dep, DateTime referenceUtc) {
    final diffMinutes = dep.departureTime.difference(referenceUtc).inMinutes;
    if (diffMinutes <= 0) {
      return AppTexts.stopDepartingNow;
    }
    if (diffMinutes < 60) {
      return '$diffMinutes ${AppTexts.delayMinutesUnit}';
    }
    return dep.formattedTime;
  }

  Color _timeColor(
    TripStopQuickDeparture dep,
    ColorScheme colorScheme,
    TerkaSemanticColors semantic,
  ) {
    if (!dep.isRealtime) return colorScheme.onSurface;
    if (dep.delaySeconds >= 60) return semantic.delayed;
    if (dep.delaySeconds <= -60) return semantic.early;
    return semantic.onTime;
  }

  Widget _buildCompactBadge({
    required String label,
    required Color backgroundColor,
    required Color textColor,
    required bool usesSpanFont,
  }) {
    return Container(
      padding: usesSpanFont
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w700,
          fontSize: usesSpanFont ? 11 * _spanFontScale : 11,
          fontFamily: usesSpanFont ? _spanFontFamily : null,
          leadingDistribution:
              usesSpanFont ? TextLeadingDistribution.even : null,
          height: usesSpanFont ? 1.0 : 1.15,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final semantic = context.semanticColors;
    final isEmbedded = MapPopupGlassScope.isEmbedded(context);
    final referenceUtc = (nowUtc ?? DateTime.now()).toUtc();

    final innerContent = Container(
      constraints: BoxConstraints(
        minWidth: 210,
        maxWidth: isEmbedded ? 296 : 300,
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.directions_transit_rounded,
                size: 16,
                color: colorScheme.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  stopName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
          if (!isLoading && lines.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: lines
                  .map(
                    (line) => _buildCompactBadge(
                      label: line.label,
                      backgroundColor: line.backgroundColor,
                      textColor: line.textColor,
                      usesSpanFont: line.usesSpanFont,
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Divider(
            height: 1,
            thickness: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (upcomingDepartures.isEmpty)
            Row(
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 14,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    AppTexts.stopNoDeparturesWithinTwoHours,
                    style: TextStyle(
                      fontSize: 12.5,
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            )
          else ...[
            Text(
              AppTexts.stopNextDepartures,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < upcomingDepartures.length; i++) ...[
              if (i > 0) const SizedBox(height: 5),
              Row(
                children: [
                  _buildCompactBadge(
                    label: upcomingDepartures[i].lineLabel,
                    backgroundColor: upcomingDepartures[i].backgroundColor,
                    textColor: upcomingDepartures[i].textColor,
                    usesSpanFont: upcomingDepartures[i].usesSpanFont,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      upcomingDepartures[i].headsign.isNotEmpty
                          ? upcomingDepartures[i].headsign
                          : '-',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    _formatCountdown(upcomingDepartures[i], referenceUtc),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: _timeColor(
                        upcomingDepartures[i],
                        colorScheme,
                        semantic,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );

    final cardContent = isEmbedded
        ? innerContent
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: AppColors.black.withValues(
                    alpha: isDark ? 0.34 : 0.14,
                  ),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark
                        ? colorScheme.surface.withValues(alpha: 0.70)
                        : colorScheme.surface.withValues(alpha: 0.66),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.38 : 0.55,
                      ),
                    ),
                  ),
                  child: innerContent,
                ),
              ),
            ),
          );

    return Material(
      color: AppColors.transparent,
      child: onTap != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: cardContent,
            )
          : cardContent,
    );
  }
}
