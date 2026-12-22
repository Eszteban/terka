import 'package:material_ui/material_ui.dart';

/// Provides the enclosing [DraggableScrollableSheet]'s [ScrollController] to
/// mobile detail sheets rendered inside [MainMobileMapLayout] so they share
/// the single persistent [MapView] and glass sheet without nesting another
/// map or sheet.
class MobileSheetScope extends InheritedWidget {
  final ScrollController scrollController;

  const MobileSheetScope({
    super.key,
    required this.scrollController,
    required super.child,
  });

  static MobileSheetScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MobileSheetScope>();
  }

  @override
  bool updateShouldNotify(covariant MobileSheetScope oldWidget) {
    return scrollController != oldWidget.scrollController;
  }
}
