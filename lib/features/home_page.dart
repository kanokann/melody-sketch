import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/model.dart';
import '../core/platform_bridge.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import '../ui/app_theme_scope.dart';
import '../ui/top_bar_scaffold.dart';
import 'editor_page.dart';
import 'settings_page.dart';
import 'setup_page.dart';
import 'tutorial_flow_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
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
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  SketchStore? _store;
  GlobalPreferences _prefs = const GlobalPreferences();
  List<SketchProject> _projects = const <SketchProject>[];
  List<CorruptedSketchFile> _corrupted = const <CorruptedSketchFile>[];
  bool _loading = true;
  Object? _loadError;
  bool _onboardingChecked = false;

  bool get _isTutorialEnabled =>
      widget.enableTutorial ?? kEnableTutorialFeature;

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    try {
      final store = _store ?? await widget.openStore();
      final prefs = await store.loadPreferences();
      final res = await store.listProjects();
      if (!mounted) return;
      AppThemeScope.setMode(context, prefs.themeMode);
      AppLanguageScope.setLanguage(context, prefs.language);
      setState(() {
        _store = store;
        _prefs = prefs;
        _projects = res.projects;
        _corrupted = res.corruptedFiles;
        _loading = false;
        _loadError = null;
      });
      if (!_onboardingChecked) {
        _onboardingChecked = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_runFirstLaunchOnboarding(store, prefs));
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e;
      });
    }
  }

  Future<void> _runFirstLaunchOnboarding(
    SketchStore store,
    GlobalPreferences initialPrefs,
  ) async {
    var currentPrefs = initialPrefs;
    if (widget.promptLanguageOnFirstLaunch && !currentPrefs.languageSelected) {
      final chosen = await showDialog<AppLanguage>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _FirstLaunchLanguageDialog(initialLanguage: currentPrefs.language),
      );
      if (!mounted) return;
      final selectedLang = chosen ?? currentPrefs.language;
      AppLanguageScope.setLanguage(context, selectedLang);
      currentPrefs = currentPrefs.copyWith(
        language: selectedLang,
        languageSelected: true,
      );
      setState(() => _prefs = currentPrefs);
      await store.savePreferences(currentPrefs);
      if (!mounted) return;
    }

    if (_isTutorialEnabled &&
        (!currentPrefs.tutorialCompleted ||
            currentPrefs.tutorialRevision < kCurrentTutorialRevision)) {
      await _openTutorial();
    }
  }

  Future<void> _openTutorial() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TutorialFlowPage(
          realStore: store,
          bridge: widget.bridge,
          preferences: _prefs,
        ),
      ),
    );
    await _initAndLoad();
  }

  Future<void> _openSettings() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(store: store, initialPrefs: _prefs),
      ),
    );
    await _initAndLoad();
  }

  Future<void> _startNewProject() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            SetupPage(store: store, bridge: widget.bridge, preferences: _prefs),
      ),
    );
    await _initAndLoad();
  }

  Future<void> _openProject(SketchProject project) async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EditorPage(
          project: project,
          store: store,
          bridge: widget.bridge,
          initialPreferences: _prefs,
        ),
      ),
    );
    await _initAndLoad();
  }

  Future<void> _toggleQuickTheme(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nextMode = isDark ? AppThemeMode.light : AppThemeMode.dark;
    AppThemeScope.setMode(context, nextMode);
    final nextPrefs = _prefs.copyWith(themeMode: nextMode);
    if (mounted) {
      setState(() => _prefs = nextPrefs);
    }
    final store = _store;
    if (store != null) {
      await store.savePreferences(nextPrefs);
    }
  }

  Future<void> _promptRenameProject(SketchProject project) async {
    final store = _store;
    if (store == null) return;
    final s = AppLanguageScope.stringsOf(context);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (_) =>
          _RenameProjectDialog(initialTitle: project.title, strings: s),
    );
    if (newTitle == null || newTitle == project.title) return;
    final updated = project.copyWith(
      title: newTitle,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await store.saveProject(updated);
    await _initAndLoad();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.renamedSnack(newTitle))));
  }

  Future<void> _confirmDeleteProject(SketchProject project) async {
    final store = _store;
    if (store == null) return;
    final s = AppLanguageScope.stringsOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteDialogTitle),
        content: Text(s.deleteDialogMessage(project.title)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await store.deleteProject(project.id);
      await _initAndLoad();
    }
  }

  Future<void> _showCorruptedDialog() async {
    final store = _store;
    if (store == null) return;
    final s = AppLanguageScope.stringsOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.corruptedDialogTitle),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(s.corruptedDialogDesc),
                const SizedBox(height: 12),
                for (final file in _corrupted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          file.fileName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          file.reason,
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () async {
                              await store.deleteCorruptedFile(file.path);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              await _initAndLoad();
                            },
                            child: Text(s.removeCorruptedFile),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.keepAndClose),
          ),
        ],
      ),
    );
  }

  String _formatUpdated(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final s = AppLanguageScope.stringsOf(context);
    final isDark = theme.brightness == Brightness.dark;
    const cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    return TopBarScaffold(
      title: const Text('Melody Sketch'),
      actions: <Widget>[
        if (_isTutorialEnabled)
          IconButton(
            key: const ValueKey<String>('home_replay_tutorial_btn'),
            tooltip: s.tutorialTooltip,
            icon: const Icon(Icons.help_outline),
            onPressed: _openTutorial,
          ),
        IconButton(
          key: const ValueKey<String>('home_theme_toggle_btn'),
          tooltip: s.switchToLightTooltip(isDark),
          icon: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
          ),
          onPressed: () => unawaited(_toggleQuickTheme(context)),
        ),
        IconButton(
          key: const ValueKey<String>('home_settings_btn'),
          tooltip: s.defaultSettingsTitle,
          icon: const Icon(Icons.settings_outlined),
          onPressed: _openSettings,
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(s.loadDirFailed(_loadError!)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _initAndLoad, child: Text(s.retry)),
                  ],
                ),
              ),
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  key: const ValueKey<String>('home_project_list'),
                  padding: const EdgeInsets.all(16),
                  children: <Widget>[
                    Card.filled(
                      color: scheme.primaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              s.homeHeroTitle,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.homeHeroSubtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.icon(
                              key: const ValueKey<String>(
                                'home_new_project_btn',
                              ),
                              onPressed: _startNewProject,
                              icon: const Icon(Icons.add),
                              label: Text(s.newProjectBtn),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_corrupted.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      Card.outlined(
                        shape: cardShape,
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: const ValueKey<String>('home_corrupted_banner'),
                          shape: cardShape,
                          leading: Icon(
                            Icons.warning_amber_rounded,
                            color: scheme.error,
                          ),
                          title: Text(
                            s.corruptedBannerTitle(_corrupted.length),
                          ),
                          subtitle: Text(s.corruptedBannerSubtitle),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _showCorruptedDialog,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            s.recentProjects,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (_projects.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              s.longPressToRenameHint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_projects.isEmpty)
                      Card.outlined(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: Text(
                              s.emptyProjectsHint,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      for (final project in _projects)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card.outlined(
                            shape: cardShape,
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              key: ValueKey<String>(
                                'project_tile_${project.id}',
                              ),
                              shape: cardShape,
                              title: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      project.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (project.isRecordingIncomplete)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.tertiaryContainer,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        s.recoverableBadge,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: scheme.onTertiaryContainer,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  s.projectSummary(
                                    project.notes.length,
                                    project.originalTake.octaves,
                                    project.originalTake.touchMode,
                                    _formatUpdated(project.updatedAtMs),
                                  ),
                                ),
                              ),
                              isThreeLine: true,
                              onTap: () => _openProject(project),
                              onLongPress: () => _promptRenameProject(project),
                              trailing: IconButton(
                                key: ValueKey<String>(
                                  'delete_project_${project.id}',
                                ),
                                tooltip: s.deleteProjectTooltip,
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: scheme.error,
                                ),
                                onPressed: () => _confirmDeleteProject(project),
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _FirstLaunchLanguageDialog extends StatefulWidget {
  const _FirstLaunchLanguageDialog({required this.initialLanguage});

  final AppLanguage initialLanguage;

  @override
  State<_FirstLaunchLanguageDialog> createState() =>
      _FirstLaunchLanguageDialogState();
}

class _FirstLaunchLanguageDialogState
    extends State<_FirstLaunchLanguageDialog> {
  late AppLanguage _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialLanguage;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final previewStrings = AppStrings(_selected);

    Widget buildLangCard({
      required AppLanguage lang,
      required String keyName,
      required String subtitle,
    }) {
      final isSelected = _selected == lang;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: InkWell(
          key: ValueKey<String>(keyName),
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _selected = lang),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: isSelected
                  ? scheme.primaryContainer
                  : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? scheme.primary : scheme.outlineVariant,
                width: isSelected ? 2.0 : 1.0,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  isSelected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        lang.nativeLabel,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isSelected
                              ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey<String>('first_launch_language_dialog'),
        icon: Icon(Icons.translate, color: scheme.primary, size: 30),
        title: Text(previewStrings.firstLangTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  previewStrings.firstLangSubtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                buildLangCard(
                  lang: AppLanguage.zh,
                  keyName: 'first_lang_option_zh',
                  subtitle: '中文界面与中文新手教程',
                ),
                buildLangCard(
                  lang: AppLanguage.en,
                  keyName: 'first_lang_option_en',
                  subtitle: 'English interface & interactive tutorial',
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          FilledButton(
            key: const ValueKey<String>('first_lang_confirm_btn'),
            onPressed: () => Navigator.of(context).pop(_selected),
            child: Text(
              _selected.isEn
                  ? previewStrings.firstLangConfirmEn
                  : previewStrings.firstLangConfirmZh,
            ),
          ),
        ],
      ),
    );
  }
}

class _RenameProjectDialog extends StatefulWidget {
  const _RenameProjectDialog({
    required this.initialTitle,
    required this.strings,
  });

  final String initialTitle;
  final AppStrings strings;

  @override
  State<_RenameProjectDialog> createState() => _RenameProjectDialogState();
}

class _RenameProjectDialogState extends State<_RenameProjectDialog> {
  late final TextEditingController _ctrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = widget.strings.projectTitleEmptyError);
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      title: Text(s.renameDialogTitle),
      content: TextField(
        key: const ValueKey<String>('rename_project_field'),
        controller: _ctrl,
        autofocus: true,
        maxLines: 1,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: s.projectTitleLabel,
          border: const OutlineInputBorder(),
          errorText: _errorText,
        ),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          key: const ValueKey<String>('rename_project_save_btn'),
          onPressed: _submit,
          child: Text(s.save),
        ),
      ],
    );
  }
}
