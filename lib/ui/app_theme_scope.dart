import 'package:material_ui/material_ui.dart';

import '../core/model.dart';

class AppThemeScope extends InheritedNotifier<ValueNotifier<AppThemeMode>> {
  const AppThemeScope({
    super.key,
    required ValueNotifier<AppThemeMode> super.notifier,
    required super.child,
  });

  static ValueNotifier<AppThemeMode>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppThemeScope>()
        ?.notifier;
  }

  static void setMode(BuildContext context, AppThemeMode mode) {
    final notifier = context
        .getInheritedWidgetOfExactType<AppThemeScope>()
        ?.notifier;
    if (notifier != null && notifier.value != mode) {
      notifier.value = mode;
    }
  }
}
