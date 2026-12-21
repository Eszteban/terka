import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

import 'map_marker_dots.dart';

const String _hiddenVehicleCategoriesPrefsKey = 'map_hidden_vehicle_categories';

enum MapVehicleCategory {
  rail,
  railReplacement,
  coach,
  bus,
  tram,
  trolleybus,
  subway,
  ferry;

  Set<String> get modes {
    switch (this) {
      case MapVehicleCategory.rail:
        return const {'RAIL', 'SUBURBAN_RAILWAY', 'TRAMTRAIN'};
      case MapVehicleCategory.railReplacement:
        return const {'RAIL_REPLACEMENT_BUS'};
      case MapVehicleCategory.coach:
        return const {'COACH'};
      case MapVehicleCategory.bus:
        return const {'BUS'};
      case MapVehicleCategory.tram:
        return const {'TRAM'};
      case MapVehicleCategory.trolleybus:
        return const {'TROLLEYBUS'};
      case MapVehicleCategory.subway:
        return const {'SUBWAY'};
      case MapVehicleCategory.ferry:
        return const {'FERRY'};
    }
  }

  String get representativeMode {
    switch (this) {
      case MapVehicleCategory.rail:
        return 'RAIL';
      case MapVehicleCategory.railReplacement:
        return 'RAIL_REPLACEMENT_BUS';
      case MapVehicleCategory.coach:
        return 'COACH';
      case MapVehicleCategory.bus:
        return 'BUS';
      case MapVehicleCategory.tram:
        return 'TRAM';
      case MapVehicleCategory.trolleybus:
        return 'TROLLEYBUS';
      case MapVehicleCategory.subway:
        return 'SUBWAY';
      case MapVehicleCategory.ferry:
        return 'FERRY';
    }
  }

  String get label {
    switch (this) {
      case MapVehicleCategory.rail:
        return AppTexts.isHungarian ? 'Vonat / HÉV' : 'Train / HÉV';
      case MapVehicleCategory.railReplacement:
        return AppTexts.isHungarian ? 'Vonatpótló' : 'Rail replacement';
      case MapVehicleCategory.coach:
        return AppTexts.isHungarian ? 'Helyközi busz' : 'Regional bus';
      case MapVehicleCategory.bus:
        return AppTexts.isHungarian ? 'Helyi busz' : 'City bus';
      case MapVehicleCategory.tram:
        return AppTexts.isHungarian ? 'Villamos' : 'Tram';
      case MapVehicleCategory.trolleybus:
        return AppTexts.isHungarian ? 'Trolibusz' : 'Trolleybus';
      case MapVehicleCategory.subway:
        return AppTexts.isHungarian ? 'Metró' : 'Metro';
      case MapVehicleCategory.ferry:
        return AppTexts.isHungarian ? 'Hajó' : 'Ferry';
    }
  }
}

Set<String> allowedModesForCategories(
  Set<MapVehicleCategory> enabledCategories,
) {
  final result = <String>{};
  for (final category in enabledCategories) {
    result.addAll(category.modes);
  }
  return result;
}

bool isModeEnabled(
  String mode,
  Set<MapVehicleCategory> enabledCategories,
) {
  final normalized = mode.toUpperCase().trim();
  for (final category in enabledCategories) {
    if (category.modes.contains(normalized)) {
      return true;
    }
  }
  return false;
}

Future<Set<MapVehicleCategory>> loadEnabledMapVehicleCategories() async {
  final prefs = await SharedPreferences.getInstance();
  final hidden = prefs.getStringList(_hiddenVehicleCategoriesPrefsKey);
  if (hidden == null || hidden.isEmpty) {
    return Set<MapVehicleCategory>.from(MapVehicleCategory.values);
  }
  final hiddenSet = hidden.toSet();
  return MapVehicleCategory.values
      .where((c) => !hiddenSet.contains(c.name))
      .toSet();
}

Future<void> saveEnabledMapVehicleCategories(
  Set<MapVehicleCategory> enabled,
) async {
  final prefs = await SharedPreferences.getInstance();
  final hidden = MapVehicleCategory.values
      .where((c) => !enabled.contains(c))
      .map((c) => c.name)
      .toList();
  await prefs.setStringList(_hiddenVehicleCategoriesPrefsKey, hidden);
}

Future<void> showMapVehicleFilterSheet({
  required BuildContext context,
  required Set<MapVehicleCategory> initialEnabled,
  required ValueChanged<Set<MapVehicleCategory>> onChanged,
}) async {
  final current = Set<MapVehicleCategory>.from(initialEnabled);

  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    backgroundColor: AppColors.transparent,
    barrierColor: AppColors.black.withValues(alpha: 0.30),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          final theme = Theme.of(context);
          final colorScheme = theme.colorScheme;
          final isDark = theme.brightness == Brightness.dark;
          final allSelected =
              current.length == MapVehicleCategory.values.length;

          return ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? colorScheme.surface.withValues(alpha: 0.88)
                      : colorScheme.surface.withValues(alpha: 0.90),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.35 : 0.45,
                      ),
                    ),
                    left: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.35 : 0.45,
                      ),
                    ),
                    right: BorderSide(
                      color: colorScheme.outlineVariant.withValues(
                        alpha: isDark ? 0.35 : 0.45,
                      ),
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      10,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Icon(
                              Icons.directions_transit_rounded,
                              color: colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                AppTexts.isHungarian
                                    ? 'Megjelenített járművek'
                                    : 'Visible vehicles',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (!allSelected)
                              TextButton(
                                onPressed: () {
                                  setModalState(() {
                                    current
                                      ..clear()
                                      ..addAll(MapVehicleCategory.values);
                                  });
                                  onChanged(
                                    Set<MapVehicleCategory>.from(current),
                                  );
                                },
                                child: Text(
                                  AppTexts.isHungarian ? 'Összes' : 'All',
                                ),
                              ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, size: 20),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.of(sheetContext).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: MapVehicleCategory.values.map((category) {
                            final selected = current.contains(category);
                            return FilterChip(
                              key: Key('vehicle_filter_${category.name}'),
                              avatar: Icon(
                                MapVehicleDot.iconForMode(
                                  category.representativeMode,
                                ),
                                size: 17,
                                color: selected
                                    ? colorScheme.onPrimaryContainer
                                    : colorScheme.onSurfaceVariant,
                              ),
                              label: Text(category.label),
                              selected: selected,
                              showCheckmark: false,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              selectedColor: colorScheme.primaryContainer
                                  .withValues(alpha: isDark ? 0.85 : 0.92),
                              onSelected: (value) {
                                setModalState(() {
                                  if (value) {
                                    current.add(category);
                                  } else {
                                    current.remove(category);
                                  }
                                });
                                onChanged(
                                  Set<MapVehicleCategory>.from(current),
                                );
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
