import 'dart:async';
import 'dart:ui';
import 'package:material_ui/material_ui.dart';

import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';
import '../../../utils/stop_details_utils.dart';
import '../../../utils/markup_text_utils.dart' as markup;
import '../../../widgets/forms/autocomplete_search_field.dart';
import '../../../widgets/line_badge.dart';

class UnifiedSearchOverlay extends StatefulWidget {
  final ValueChanged<SuggestionEntry> onSuggestionSelected;
  final double? width;
  final void Function(String currentQuery)? onPlanRouteTap;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChanged;

  const UnifiedSearchOverlay({
    super.key,
    required this.onSuggestionSelected,
    this.width,
    this.onPlanRouteTap,
    this.focusNode,
    this.onFocusChanged,
  });

  @override
  State<UnifiedSearchOverlay> createState() => _UnifiedSearchOverlayState();
}

class _UnifiedSearchOverlayState extends State<UnifiedSearchOverlay> {
  final TextEditingController _searchController = TextEditingController();
  late FocusNode _focusNode;
  bool _ownsFocusNode = false;

  List<SuggestionEntry> _suggestions = const [];
  bool _isLoading = false;

  bool _searchStops = true;
  bool _searchAddresses = true;
  bool _searchLines = true;

  bool _showDropdown = false;
  bool _showFocusActions = false;
  bool _isSettingsMenuOpen = false;
  Timer? _unfocusDelayTimer;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
      _ownsFocusNode = false;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
    _focusNode.addListener(_onFocusChange);
    _showFocusActions = _focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant UnifiedSearchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _focusNode.removeListener(_onFocusChange);
      if (_ownsFocusNode) {
        _focusNode.dispose();
      }
      if (widget.focusNode != null) {
        _focusNode = widget.focusNode!;
        _ownsFocusNode = false;
      } else {
        _focusNode = FocusNode();
        _ownsFocusNode = true;
      }
      _focusNode.addListener(_onFocusChange);
    }
  }

  void _onFocusChange() {
    _unfocusDelayTimer?.cancel();
    widget.onFocusChanged?.call(_focusNode.hasFocus);

    if (_focusNode.hasFocus) {
      setState(() {
        _showFocusActions = true;
        if (_searchController.text.isNotEmpty) {
          _showDropdown = true;
        }
      });
    } else {
      // Small delay so taps on suggestions or action buttons register first.
      _unfocusDelayTimer = Timer(const Duration(milliseconds: 200), () {
        if (mounted && !_focusNode.hasFocus && !_isSettingsMenuOpen) {
          setState(() {
            _showDropdown = false;
            _showFocusActions = false;
          });
        }
      });
    }
  }

  void _triggerSearchRefresh() {
    final currentText = _searchController.text;
    _searchController.text = '';
    Future.microtask(() {
      if (mounted) {
        _searchController.text = currentText;
      }
    });
  }

  void _handlePlanRouteTap() {
    _unfocusDelayTimer?.cancel();
    final query = _searchController.text.trim();
    _focusNode.unfocus();
    setState(() {
      _showDropdown = false;
      _showFocusActions = false;
      _suggestions = const [];
      _searchController.clear();
    });
    widget.onPlanRouteTap?.call(query);
  }

  Future<void> _showSettingsMenu(BuildContext context) async {
    _unfocusDelayTimer?.cancel();
    setState(() {
      _isSettingsMenuOpen = true;
    });

    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;

    final RelativeRect position;
    if (widget.width == null) {
      // Mobile: position menu below the filter button aligned to its right edge.
      position = RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(
            Offset(0, button.size.height + 6),
            ancestor: overlay,
          ),
          button.localToGlobal(
            Offset(button.size.width, button.size.height + 6),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      );
    } else {
      // Desktop: keep menu to the right of the filter button.
      position = RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(
            Offset(button.size.width + 8, 0),
            ancestor: overlay,
          ),
          button.localToGlobal(
            button.size.bottomRight(Offset(button.size.width + 8, 0)),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      );
    }

    try {
      await showMenu<void>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      items: [
        PopupMenuItem(
          enabled: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                AppTexts.isHungarian ? 'Megállók' : 'Stops',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              ),
              const SizedBox(width: AppSpacing.lg),
              StatefulBuilder(
                builder: (context, setStateSB) => Switch(
                  value: _searchStops,
                  onChanged: (value) {
                    setStateSB(() => _searchStops = value);
                    setState(() => _searchStops = value);
                    _triggerSearchRefresh();
                  },
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          enabled: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                AppTexts.isHungarian ? 'Címek' : 'Addresses',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              ),
              const SizedBox(width: AppSpacing.lg),
              StatefulBuilder(
                builder: (context, setStateSB) => Switch(
                  value: _searchAddresses,
                  onChanged: (value) {
                    setStateSB(() => _searchAddresses = value);
                    setState(() => _searchAddresses = value);
                    _triggerSearchRefresh();
                  },
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          enabled: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                AppTexts.isHungarian ? 'Vonalak' : 'Lines',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              ),
              const SizedBox(width: AppSpacing.lg),
              StatefulBuilder(
                builder: (context, setStateSB) => Switch(
                  value: _searchLines,
                  onChanged: (value) {
                    setStateSB(() => _searchLines = value);
                    setState(() => _searchLines = value);
                    _triggerSearchRefresh();
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
    } finally {
      if (mounted) {
        setState(() {
          _isSettingsMenuOpen = false;
          if (!_focusNode.hasFocus) {
            _showFocusActions = false;
            _showDropdown = false;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _unfocusDelayTimer?.cancel();
    _focusNode.removeListener(_onFocusChange);
    _searchController.dispose();
    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final mediaQuery = MediaQuery.of(context);

    final pillColor = isDark
        ? colorScheme.surface.withValues(alpha: 0.72)
        : colorScheme.surface.withValues(alpha: 0.78);
    final pillBorderColor = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.35 : 0.45,
    );
    final dropdownMaxHeight = (mediaQuery.size.height -
            mediaQuery.viewPadding.top -
            mediaQuery.viewInsets.bottom -
            160.0)
        .clamp(140.0, 400.0);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(26),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                  child: Container(
                    height: 52,
                    decoration: BoxDecoration(
                      color: pillColor,
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.black.withValues(
                            alpha: isDark ? 0.22 : 0.08,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                      border: Border.all(color: pillBorderColor),
                    ),
                    child: Center(
                      child: AutocompleteSearchField(
                        controller: _searchController,
                        focusNode: _focusNode,
                        labelText: '',
                        hintText: AppTexts.isHungarian
                            ? 'Keress bármire...'
                            : 'Search for anything...',
                        isFullPage: true,
                        searchStops: _searchStops,
                        searchAddresses: _searchAddresses,
                        searchLines: _searchLines,
                        isCurrentLocationEnabled: false,
                        onSuggestionsChanged: (suggestions, isLoading) {
                          if (mounted) {
                            setState(() {
                              _suggestions = suggestions;
                              _isLoading = isLoading;
                              if (_searchController.text.isNotEmpty) {
                                _showDropdown = true;
                              } else {
                                _showDropdown = false;
                              }
                            });
                          }
                        },
                        onSuggestionSelected: (suggestion) {
                          _unfocusDelayTimer?.cancel();
                          widget.onSuggestionSelected(suggestion);
                          _focusNode.unfocus();
                          setState(() {
                            _showDropdown = false;
                            _showFocusActions = false;
                            _suggestions = const [];
                            _searchController.clear();
                          });
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: AppTexts.isHungarian
                              ? 'Keress bármire...'
                              : 'Search for anything...',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: colorScheme.primary,
                          ),
                          filled: false,
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.clear_rounded,
                                    size: 20,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _suggestions = const [];
                                      _showDropdown = false;
                                    });
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.onPlanRouteTap != null)
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: (_showFocusActions || _isSettingsMenuOpen)
                      ? Padding(
                          key: const ValueKey('plan_route_action'),
                          padding: const EdgeInsets.only(left: AppSpacing.sm),
                          child: Tooltip(
                            message: AppTexts.mainRoutePlanning,
                            child: Material(
                              color: colorScheme.primary,
                              elevation: 4,
                              shadowColor:
                                  colorScheme.primary.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(24),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: const Key('search_plan_route_button'),
                                onTap: _handlePlanRouteTap,
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Icon(
                                    Icons.directions_rounded,
                                    color: colorScheme.onPrimary,
                                    size: 22,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('plan_route_hidden'),
                        ),
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: animation,
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: (_showFocusActions || _isSettingsMenuOpen)
                    ? Padding(
                        key: const ValueKey('filter_action'),
                        padding: const EdgeInsets.only(left: AppSpacing.sm),
                        child: Builder(
                          builder: (menuContext) => ClipOval(
                            child: BackdropFilter(
                              filter: ImageFilter.blur(
                                sigmaX: 12.0,
                                sigmaY: 12.0,
                              ),
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: pillColor,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.black.withValues(
                                        alpha: isDark ? 0.22 : 0.08,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                  border: Border.all(color: pillBorderColor),
                                ),
                                child: IconButton(
                                  key: const Key('search_filter_button'),
                                  icon: Icon(
                                    Icons.tune_rounded,
                                    color: colorScheme.primary,
                                  ),
                                  onPressed: () =>
                                      _showSettingsMenu(menuContext),
                                  tooltip: AppTexts.isHungarian
                                      ? 'Keresési szűrők'
                                      : 'Search filters',
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('filter_action_hidden'),
                      ),
              ),
            ),
          ],
        ),
        if (_showDropdown && _searchController.text.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
              child: Container(
                constraints: BoxConstraints(maxHeight: dropdownMaxHeight),
                decoration: BoxDecoration(
                  color: AppColors.getSurface(context).withValues(
                    alpha: isDark ? 0.88 : 0.90,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.black.withValues(
                        alpha: isDark ? 0.28 : 0.14,
                      ),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                  border: Border.all(color: pillBorderColor),
                ),
                child: Material(
                  color: AppColors.transparent,
                  child: _buildDropdownContent(context, colorScheme),
                ),
              ),
            ),
          ),
        ],
      ],
    );

    if (widget.width != null) {
      return SizedBox(width: widget.width, child: content);
    }
    return content;
  }

  Widget _buildDropdownContent(BuildContext context, ColorScheme colorScheme) {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_suggestions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.xxl,
          horizontal: AppSpacing.lg,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _searchController.text.length < 3
                    ? Icons.search_rounded
                    : Icons.search_off_rounded,
                size: 48,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                _searchController.text.length < 3
                    ? (AppTexts.isHungarian
                        ? 'Írj be legalább 3 karaktert'
                        : 'Type at least 3 characters')
                    : (AppTexts.isHungarian
                        ? 'Nincs találat'
                        : 'No results found'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: _suggestions.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final suggestion = _suggestions[index];

        Widget leading;
        String titleText = markup.plainTextFromHtml(suggestion.name);

        if (suggestion.type == SuggestionType.route &&
            suggestion.rawData != null) {
          final raw = suggestion.rawData!;
          final colorHex = raw['color']?.toString() ?? '0A84FF';
          final textColorHex = raw['textColor']?.toString() ?? 'FFFFFF';
          final shortName = raw['shortName']?.toString() ?? '-';
          final plainShortName = markup.plainTextFromHtml(shortName).trim();

          leading = LineBadge(
            lineLabel: plainShortName,
            routeColor: StopDetailsUtils.hexColor(colorHex),
            routeTextColor: StopDetailsUtils.hexColor(textColorHex),
            useSpanFont: markup.containsSpanMarkup(shortName),
          );

          if (titleText.startsWith('$plainShortName - ')) {
            titleText = titleText.substring(plainShortName.length + 3).trim();
          }
        } else {
          final iconColor = colorScheme.primary;
          if (suggestion.icons.length > 1) {
            leading = Row(
              mainAxisSize: MainAxisSize.min,
              children: suggestion.icons
                  .map((icon) => Icon(icon, color: iconColor, size: 20))
                  .toList(),
            );
          } else if (suggestion.icons.isNotEmpty) {
            leading = Icon(suggestion.icons.first, color: iconColor);
          } else {
            leading = Icon(
              suggestion.type == SuggestionType.stop
                  ? Icons.directions_bus
                  : Icons.place,
              color: iconColor,
            );
          }
        }

        return ListTile(
          leading: leading,
          title: Text(
            titleText,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            suggestion.type == SuggestionType.stop
                ? (AppTexts.isHungarian ? 'Megálló' : 'Stop')
                : suggestion.type == SuggestionType.route
                    ? (AppTexts.isHungarian ? 'Vonal' : 'Line')
                    : (AppTexts.isHungarian ? 'Cím' : 'Address'),
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
          trailing: Icon(
            Icons.chevron_right,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          onTap: () {
            _unfocusDelayTimer?.cancel();
            widget.onSuggestionSelected(suggestion);
            _focusNode.unfocus();
            setState(() {
              _showDropdown = false;
              _showFocusActions = false;
              _suggestions = const [];
              _searchController.clear();
            });
          },
        );
      },
    );
  }
}
