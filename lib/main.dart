import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/model.dart';
import 'core/platform_bridge.dart';
import 'core/store.dart';
import 'features/home_page.dart';
import 'ui/app_language_scope.dart';
import 'ui/app_theme_scope.dart';

bool _licensesRegistered = false;

void registerThirdPartyLicenses() {
  if (_licensesRegistered) return;
  _licensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    String noticeText =
        'Salamander Grand Piano V3 (Yamaha C5) by Alexander Holm - CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/)';
    try {
      noticeText = await rootBundle.loadString('THIRD_PARTY_NOTICES.md');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(const <String>[
      'Salamander Grand Piano V3',
    ], noticeText);
  });
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerThirdPartyLicenses();
  final bridge = MethodChannelPlatformBridge();
  runApp(
    MelodySketchApp(
      openStore: () => SketchStore.open(bridge: bridge),
      bridge: bridge,
    ),
  );
}

class MelodySketchApp extends StatefulWidget {
  const MelodySketchApp({
    super.key,
    required this.openStore,
    required this.bridge,
    this.enableTutorial,
    this.promptLanguageOnFirstLaunch = true,
  });

  final Future<SketchStore> Function() openStore;
  final MelodyPlatformBridge bridge;
  final bool? enableTutorial;
  final bool promptLanguageOnFirstLaunch;

  @override
  State<MelodySketchApp> createState() => _MelodySketchAppState();
}

class _MelodySketchAppState extends State<MelodySketchApp> {
  late final Future<SketchStore> _storeFuture;
  final ValueNotifier<AppThemeMode> _themeNotifier =
      ValueNotifier<AppThemeMode>(AppThemeMode.system);
  final ValueNotifier<AppLanguage> _languageNotifier =
      ValueNotifier<AppLanguage>(AppLanguage.zh);

  @override
  void initState() {
    super.initState();
    _storeFuture = widget.openStore();
    _loadInitialPreferences();
  }

  Future<void> _loadInitialPreferences() async {
    try {
      final store = await _storeFuture;
      final prefs = await store.loadPreferences();
      if (!mounted) return;
      if (_themeNotifier.value != prefs.themeMode) {
        _themeNotifier.value = prefs.themeMode;
      }
      if (_languageNotifier.value != prefs.language) {
        _languageNotifier.value = prefs.language;
      }
    } catch (_) {
      // HomePage handles & displays store load errors directly.
    }
  }

  @override
  void dispose() {
    _themeNotifier.dispose();
    _languageNotifier.dispose();
    super.dispose();
  }

  ThemeMode _toFlutterThemeMode(AppThemeMode mode) {
    switch (mode) {
      case AppThemeMode.system:
        return ThemeMode.system;
      case AppThemeMode.light:
        return ThemeMode.light;
      case AppThemeMode.dark:
        return ThemeMode.dark;
    }
  }

  ThemeData _buildTheme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2D5F6E),
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppLanguageScope(
      notifier: _languageNotifier,
      child: AppThemeScope(
        notifier: _themeNotifier,
        child: ValueListenableBuilder<AppThemeMode>(
          valueListenable: _themeNotifier,
          builder: (context, mode, _) {
            return MaterialApp(
              title: 'Melody Sketch',
              debugShowCheckedModeBanner: false,
              themeMode: _toFlutterThemeMode(mode),
              theme: _buildTheme(Brightness.light),
              darkTheme: _buildTheme(Brightness.dark),
              home: HomePage(
                openStore: () => _storeFuture,
                bridge: widget.bridge,
                enableTutorial: widget.enableTutorial,
                promptLanguageOnFirstLaunch: widget.promptLanguageOnFirstLaunch,
              ),
            );
          },
        ),
      ),
    );
  }
}
