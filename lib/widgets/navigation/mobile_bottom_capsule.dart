import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

class MobileBottomCapsule extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelectTab;

  const MobileBottomCapsule({
    super.key,
    required this.selectedIndex,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final tabs = <({String label, IconData icon, IconData selectedIcon})>[
      (
        label: AppTexts.mainMap,
        icon: Icons.map_outlined,
        selectedIcon: Icons.map_rounded,
      ),
      (
        label: AppTexts.mainNews,
        icon: Icons.newspaper_outlined,
        selectedIcon: Icons.newspaper_rounded,
      ),
      (
        label: AppTexts.mainProfile,
        icon: Icons.person_outline_rounded,
        selectedIcon: Icons.person_rounded,
      ),
    ];

    final capsuleColor = isDark
        ? colorScheme.surface.withValues(alpha: 0.72)
        : colorScheme.surface.withValues(alpha: 0.78);
    final borderColor = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.35 : 0.45,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Center(
          heightFactor: 1.0,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                decoration: BoxDecoration(
                  color: capsuleColor,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: borderColor),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.black.withValues(
                        alpha: isDark ? 0.30 : 0.12,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List<Widget>.generate(tabs.length, (index) {
                    final tab = tabs[index];
                    final isSelected = selectedIndex == index;
                    final fgColor = isSelected
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant;

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Material(
                        color: AppColors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(26),
                          onTap: () => onSelectTab(index),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOutCubic,
                            constraints: const BoxConstraints(
                              minWidth: 84,
                              minHeight: 46,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colorScheme.primaryContainer.withValues(
                                      alpha: isDark ? 0.85 : 0.92,
                                    )
                                  : AppColors.transparent,
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  isSelected ? tab.selectedIcon : tab.icon,
                                  size: 20,
                                  color: fgColor,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tab.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: fgColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
