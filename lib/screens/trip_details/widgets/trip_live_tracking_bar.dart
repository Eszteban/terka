import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_tokens.dart';
import 'package:terka/theme/terka_semantic_colors.dart';

import '../../../controllers/trip_details_cubit.dart';
import '../../../services/live_trip_tracker/live_trip_tracker.dart';

/// Formats a delay in seconds into a concise Hungarian label.
String formatLiveDelayText(int? delaySeconds) {
  if (delaySeconds == null) {
    return 'Késés számítása…';
  }
  if (delaySeconds > 59) {
    final minutes = (delaySeconds / 60).round();
    return '+$minutes perc késés';
  }
  if (delaySeconds < -59) {
    final minutes = ((-delaySeconds) / 60).round();
    return '$minutes perc sietés';
  }
  return 'Pontos';
}

/// Action bar displaying live trip tracking controls, delay status,
/// delay source badge, anomaly prompt, auto-stop banner, and battery hint.
class TripLiveTrackingBar extends StatelessWidget {
  final TripDetailsLoaded state;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onContinueDetour;
  final VoidCallback onDismissStopBanner;
  final VoidCallback onDismissBatteryHint;

  const TripLiveTrackingBar({
    super.key,
    required this.state,
    required this.onStart,
    required this.onStop,
    required this.onContinueDetour,
    required this.onDismissStopBanner,
    required this.onDismissBatteryHint,
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];

    if (!state.isLiveTrackingActive) {
      if (state.liveStopReason != null) {
        children.add(_buildAutoStopBanner(context, state.liveStopReason!));
        children.add(const SizedBox(height: AppSpacing.xs));
      }
      children.add(_buildStartButton(context));
    } else if (state.liveTrackerState == TrackerState.waitingForBoarding) {
      children.add(_buildWaitingCard(context));
    } else if (state.liveTrackerState == TrackerState.tracking) {
      children.add(_buildTrackingCard(context));
      if (state.liveAnomaly != null) {
        children.add(const SizedBox(height: AppSpacing.xs));
        children.add(_buildAnomalyPromptCard(context, state.liveAnomaly!));
      }
    }

    if (state.isLiveTrackingActive && state.shouldShowBatteryOptimizationHint) {
      children.add(const SizedBox(height: AppSpacing.xs));
      children.add(_buildBatteryOptimizationBanner(context));
    }

    if (children.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.none,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _buildStartButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.tonalIcon(
        onPressed: onStart,
        icon: const Icon(Icons.sensors_rounded),
        label: const Text('Felszálltam – Élő követés'),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final nextStopName = _stopLabel(state.liveNextStop);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Várakozás az elindulásra…',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (nextStopName != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Következő: $nextStopName',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          _buildStopButton(context),
        ],
      ),
    );
  }

  Widget _buildTrackingCard(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semanticColors = context.semanticColors;
    final delayColor = _delayColor(
      state.liveDelaySeconds,
      colorScheme,
      semanticColors,
    );
    final delayText = formatLiveDelayText(state.liveDelaySeconds);
    final sourceBadge = _buildDelaySourceBadge(context, state.liveDelaySource);

    final showAtStop = state.liveIsAtStop && state.liveCurrentStop != null;
    final statusStopLabel = showAtStop
        ? _stopLabel(state.liveCurrentStop)
        : _stopLabel(state.liveNextStop);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: delayColor.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.sensors_rounded,
                size: 20,
                color: delayColor,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      delayText,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: delayColor,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    ?sourceBadge,
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              _buildStopButton(context),
            ],
          ),
          if (statusStopLabel != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Icon(
                  showAtStop
                      ? Icons.place_rounded
                      : Icons.arrow_forward_rounded,
                  size: 14,
                  color: showAtStop
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    showAtStop
                        ? 'Megállóban: $statusStopLabel'
                        : 'Következő: $statusStopLabel',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: showAtStop
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          fontWeight:
                              showAtStop ? FontWeight.w600 : FontWeight.w500,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnomalyPromptCard(
    BuildContext context,
    TrackingAnomaly anomaly,
  ) {
    final semanticColors = context.semanticColors;
    final colorScheme = Theme.of(context).colorScheme;
    final message = switch (anomaly) {
      TrackingAnomaly.detourDetected =>
        'Eltértünk a tervezett útvonaltól. Terelésen halad a járat, vagy már leszálltál?',
      TrackingAnomaly.movingAwayFromRoute =>
        'Távolodsz a következő megállótól. Terelésen halad a járat, vagy már leszálltál?',
      TrackingAnomaly.lowSpeedBetweenStops =>
        'Hosszabb ideje nem mozdult a pozíciód két megálló között. Még a járaton vagy?',
    };

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: semanticColors.alertWarningContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: semanticColors.alertWarning.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: semanticColors.alertWarning,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: semanticColors.onAlertWarningContainer,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              FilledButton.tonal(
                onPressed: onContinueDetour,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Még kövess (terelés)'),
              ),
              TextButton(
                onPressed: onStop,
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.error,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Leszálltam (Leállítás)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStopButton(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onStop,
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.error,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: const Text(
        'Leállítás',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget? _buildDelaySourceBadge(BuildContext context, DelaySource source) {
    final colorScheme = Theme.of(context).colorScheme;

    final ({IconData icon, String label, String tooltip})? meta = switch (source) {
      DelaySource.stopGeofence => (
          icon: Icons.place_rounded,
          label: 'Megállónál mérve',
          tooltip: 'Megállókör alapján megerősített késés',
        ),
      DelaySource.shapeInterpolated => (
          icon: Icons.route_rounded,
          label: 'Útvonalból becsülve',
          tooltip: 'Útvonal alapján becsült késés',
        ),
      DelaySource.heldLastDelay => (
          icon: Icons.history_rounded,
          label: 'Utolsó mért késés',
          tooltip: 'Az utolsó megállónál mért késés megtartva',
        ),
      DelaySource.straightLineFallback => (
          icon: Icons.straighten_rounded,
          label: 'Becsült',
          tooltip: 'Légvonal alapján becsült késés',
        ),
      DelaySource.unknown => null,
    };

    if (meta == null) return null;

    return Tooltip(
      message: meta.tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              meta.icon,
              size: 13,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              meta.label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAutoStopBanner(BuildContext context, StopReason reason) {
    final semanticColors = context.semanticColors;
    final message = switch (reason) {
      StopReason.likelyAlightedLowSpeed ||
      StopReason.likelyAlightedMovingAway =>
        'A követés automatikusan leállt (valószínűleg leszálltál).',
      StopReason.manual => 'Az élő követés leállt.',
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: semanticColors.alertInfoContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: semanticColors.alertInfo.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: semanticColors.alertInfo,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: semanticColors.onAlertInfoContainer,
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: semanticColors.onAlertInfoContainer,
            ),
            tooltip: 'Bezárás',
            visualDensity: VisualDensity.compact,
            onPressed: onDismissStopBanner,
          ),
        ],
      ),
    );
  }

  Widget _buildBatteryOptimizationBanner(BuildContext context) {
    final semanticColors = context.semanticColors;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.xs,
        AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: semanticColors.alertWarningContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: semanticColors.alertWarning.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.battery_saver_rounded,
            size: 18,
            color: semanticColors.alertWarning,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'A megbízható háttérkövetéshez érdemes kikapcsolni az akkumulátor-optimalizálást.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: semanticColors.onAlertWarningContainer,
                  ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: semanticColors.onAlertWarningContainer,
            ),
            tooltip: 'Bezárás',
            visualDensity: VisualDensity.compact,
            onPressed: onDismissBatteryHint,
          ),
        ],
      ),
    );
  }

  Color _delayColor(
    int? delaySeconds,
    ColorScheme colorScheme,
    TerkaSemanticColors semanticColors,
  ) {
    if (delaySeconds == null) return colorScheme.onSurfaceVariant;
    if (delaySeconds <= 59) return semanticColors.onTime;
    if (delaySeconds <= 180) return semanticColors.alertWarning;
    return semanticColors.delayed;
  }

  String? _stopLabel(TripStop? stop) {
    if (stop == null) return null;
    final name = stop.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    return stop.stopId.isNotEmpty ? stop.stopId : null;
  }
}
