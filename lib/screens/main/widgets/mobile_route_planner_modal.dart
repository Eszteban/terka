import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

import '../../../controllers/route_planner_cubit.dart';
import '../../../widgets/forms/route_plan_form.dart';
import 'main_plan_loading_view.dart';

Future<bool> showMobileRoutePlannerModal({
  required BuildContext context,
  String? initialFrom,
  String? initialTo,
  String? initialFromCoords,
  String? initialToCoords,
  String? initialToText,
  String? initialDate,
  String? initialTransfers,
  String? initialMaxWalk,
  String? initialModes,
  String? initialTicketWatch,
  required void Function(
    PlanSearchResult result,
    Map<String, String> queryParams,
  ) onPlanCompleted,
}) async {
  final routePlannerCubit = context.read<RoutePlannerCubit>();
  var completed = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.transparent,
    barrierColor: AppColors.black.withValues(alpha: 0.35),
    builder: (modalContext) {
      return BlocProvider<RoutePlannerCubit>.value(
        value: routePlannerCubit,
        child: _MobileRoutePlannerModalBody(
          initialFrom: initialFrom,
          initialTo: initialTo,
          initialFromCoords: initialFromCoords,
          initialToCoords: initialToCoords,
          initialToText: initialToText,
          initialDate: initialDate,
          initialTransfers: initialTransfers,
          initialMaxWalk: initialMaxWalk,
          initialModes: initialModes,
          initialTicketWatch: initialTicketWatch,
          onPlanCompleted: (result, queryParams) {
            completed = true;
            onPlanCompleted(result, queryParams);
          },
        ),
      );
    },
  );

  return completed;
}

class _MobileRoutePlannerModalBody extends StatefulWidget {
  final String? initialFrom;
  final String? initialTo;
  final String? initialFromCoords;
  final String? initialToCoords;
  final String? initialToText;
  final String? initialDate;
  final String? initialTransfers;
  final String? initialMaxWalk;
  final String? initialModes;
  final String? initialTicketWatch;
  final void Function(
    PlanSearchResult result,
    Map<String, String> queryParams,
  ) onPlanCompleted;

  const _MobileRoutePlannerModalBody({
    this.initialFrom,
    this.initialTo,
    this.initialFromCoords,
    this.initialToCoords,
    this.initialToText,
    this.initialDate,
    this.initialTransfers,
    this.initialMaxWalk,
    this.initialModes,
    this.initialTicketWatch,
    required this.onPlanCompleted,
  });

  @override
  State<_MobileRoutePlannerModalBody> createState() =>
      _MobileRoutePlannerModalBodyState();
}

class _MobileRoutePlannerModalBodyState
    extends State<_MobileRoutePlannerModalBody> {
  static const Set<String> _defaultModes = {
    'Helyi busz',
    'Helyközi busz',
    'Vonat',
    'Metró',
    'Troli',
    'Villamos',
    'Hajó',
  };

  final TextEditingController _fromController = TextEditingController();
  final TextEditingController _toController = TextEditingController();

  DateTime? _selectedDate;
  String? _preSelectedFromToken;
  String? _preSelectedToToken;
  List<double>? _preSelectedFromCoords;
  List<double>? _preSelectedToCoords;

  double _currentTransfers = 5;
  double _currentMaxWalk = 1000;
  final Set<String> _selectedTransportModes = {};
  bool _ticketWatch = false;

  @override
  void initState() {
    super.initState();
    _initFromProps();
  }

  void _initFromProps() {
    _preSelectedFromToken = widget.initialFrom;
    _preSelectedToToken = widget.initialTo;

    if (widget.initialFromCoords != null &&
        widget.initialFromCoords!.isNotEmpty) {
      final parts = widget.initialFromCoords!.split(',');
      if (parts.length == 2) {
        _preSelectedFromCoords = [
          double.tryParse(parts[0]) ?? 0.0,
          double.tryParse(parts[1]) ?? 0.0,
        ];
      }
    }

    if (widget.initialToCoords != null && widget.initialToCoords!.isNotEmpty) {
      final parts = widget.initialToCoords!.split(',');
      if (parts.length == 2) {
        _preSelectedToCoords = [
          double.tryParse(parts[0]) ?? 0.0,
          double.tryParse(parts[1]) ?? 0.0,
        ];
      }
    }

    if (widget.initialDate != null && widget.initialDate!.isNotEmpty) {
      _selectedDate = DateTime.tryParse(widget.initialDate!);
    }

    if (widget.initialTransfers != null &&
        widget.initialTransfers!.isNotEmpty) {
      _currentTransfers = double.tryParse(widget.initialTransfers!) ?? 5;
    }

    if (widget.initialMaxWalk != null && widget.initialMaxWalk!.isNotEmpty) {
      _currentMaxWalk = double.tryParse(widget.initialMaxWalk!) ?? 1000;
    }

    if (widget.initialModes != null && widget.initialModes!.isNotEmpty) {
      _selectedTransportModes.addAll(
        widget.initialModes!.split(',').where((e) => e.isNotEmpty),
      );
    } else {
      _selectedTransportModes.addAll(_defaultModes);
    }

    if (widget.initialTicketWatch != null &&
        widget.initialTicketWatch!.isNotEmpty) {
      _ticketWatch = widget.initialTicketWatch == 'true';
    }
  }

  void _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted) return;
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  void _toggleTransportMode(String label) {
    setState(() {
      if (_selectedTransportModes.contains(label)) {
        _selectedTransportModes.remove(label);
      } else {
        _selectedTransportModes.add(label);
      }
    });
  }

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxModalHeight = MediaQuery.sizeOf(context).height * 0.90;

    final surfaceColor = isDark
        ? colorScheme.surface.withValues(alpha: 0.88)
        : colorScheme.surface.withValues(alpha: 0.90);
    final borderColor = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.35 : 0.45,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxModalHeight),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
            child: Container(
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border(
                  top: BorderSide(color: borderColor),
                  left: BorderSide(color: borderColor),
                  right: BorderSide(color: borderColor),
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.black.withValues(
                      alpha: isDark ? 0.35 : 0.16,
                    ),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Material(
                color: AppColors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 4),
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.xs,
                        AppSpacing.sm,
                        AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.directions_rounded,
                            color: colorScheme.primary,
                            size: 22,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              AppTexts.mainRoutePlanning,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            tooltip: AppTexts.back,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg,
                          AppSpacing.xs,
                          AppSpacing.lg,
                          AppSpacing.xl,
                        ),
                        child: BlocBuilder<RoutePlannerCubit,
                            RoutePlannerState>(
                          builder: (context, plannerState) {
                            if (plannerState.isPlanLoading) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: AppSpacing.xl,
                                ),
                                child: MainPlanLoadingView(),
                              );
                            }

                            return RoutePlanForm(
                              fromController: _fromController,
                              toController: _toController,
                              selectedDate: _selectedDate,
                              transfers: _currentTransfers,
                              maxWalk: _currentMaxWalk,
                              selectedTransportModes: _selectedTransportModes,
                              ticketWatch: _ticketWatch,
                              useIconSubmitButton: true,
                              initialFromPlaceToken: _preSelectedFromToken,
                              initialToPlaceToken: _preSelectedToToken,
                              initialFromCoordinates: _preSelectedFromCoords,
                              initialToCoordinates: _preSelectedToCoords,
                              initialToText: widget.initialToText,
                              autofocusFrom: _preSelectedFromToken == null &&
                                  _preSelectedToToken != null,
                              onPickDate: _pickDate,
                              onTransfersChanged: (value) {
                                setState(() => _currentTransfers = value);
                              },
                              onMaxWalkChanged: (value) {
                                setState(() => _currentMaxWalk = value);
                              },
                              onTransportModeToggle: _toggleTransportMode,
                              onTicketWatchChanged: (value) {
                                setState(() => _ticketWatch = value);
                              },
                              onFromPlaceChanged: (token, coords) {
                                setState(() {
                                  _preSelectedFromToken = token;
                                  _preSelectedFromCoords = coords;
                                });
                              },
                              onToPlaceChanged: (token, coords) {
                                setState(() {
                                  _preSelectedToToken = token;
                                  _preSelectedToCoords = coords;
                                });
                              },
                              onLoadingChanged: (isLoading) {
                                context
                                    .read<RoutePlannerCubit>()
                                    .setLoading(isLoading);
                              },
                              onSearch: (result) {
                                final queryParams = <String, String>{};
                                if (result.fromPlaceToken != null) {
                                  queryParams['from'] = result.fromPlaceToken!;
                                }
                                if (result.toPlaceToken != null) {
                                  queryParams['to'] = result.toPlaceToken!;
                                }
                                if (result.fromCoordinates != null) {
                                  queryParams['fromCoords'] =
                                      result.fromCoordinates!.join(',');
                                }
                                if (result.toCoordinates != null) {
                                  queryParams['toCoords'] =
                                      result.toCoordinates!.join(',');
                                }
                                if (_selectedDate != null) {
                                  queryParams['date'] =
                                      _selectedDate!.toIso8601String();
                                }
                                queryParams['transfers'] =
                                    _currentTransfers.toString();
                                queryParams['maxWalk'] =
                                    _currentMaxWalk.toString();
                                if (_selectedTransportModes.isNotEmpty) {
                                  queryParams['modes'] =
                                      _selectedTransportModes.join(',');
                                }
                                queryParams['ticketWatch'] =
                                    _ticketWatch.toString();

                                context
                                    .read<RoutePlannerCubit>()
                                    .setPlanResult(result);
                                if (mounted) {
                                  Navigator.of(context).pop();
                                }
                                widget.onPlanCompleted(result, queryParams);
                              },
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
