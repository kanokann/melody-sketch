import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/model.dart';

class AppLanguageScope extends InheritedNotifier<ValueNotifier<AppLanguage>> {
  const AppLanguageScope({
    super.key,
    required ValueNotifier<AppLanguage> super.notifier,
    required super.child,
  });

  static AppLanguage of(
    BuildContext context, {
    AppLanguage fallback = AppLanguage.zh,
  }) {
    return context
            .dependOnInheritedWidgetOfExactType<AppLanguageScope>()
            ?.notifier
            ?.value ??
        fallback;
  }

  static AppStrings stringsOf(
    BuildContext context, {
    AppLanguage fallback = AppLanguage.zh,
  }) {
    return AppStrings(of(context, fallback: fallback));
  }

  static void setLanguage(BuildContext context, AppLanguage language) {
    final notifier = context
        .getInheritedWidgetOfExactType<AppLanguageScope>()
        ?.notifier;
    if (notifier != null && notifier.value != language) {
      notifier.value = language;
    }
  }
}
