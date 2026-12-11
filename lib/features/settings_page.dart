import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import '../ui/app_theme_scope.dart';
import '../ui/top_bar_scaffold.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.store,
    required this.initialPrefs,
  });

  final SketchStore store;
  final GlobalPreferences initialPrefs;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late GlobalPreferences _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = widget.initialPrefs;
  }

  Future<void> _update(GlobalPreferences next) async {
    setState(() => _prefs = next);
    await widget.store.savePreferences(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppLanguageScope.stringsOf(context);
    return TopBarScaffold(
      title: Text(s.defaultSettingsTitle),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Card.filled(
                color: scheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.info_outline, color: scheme.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(s.settingsInfoNote)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(s.languageSectionTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<AppLanguage>(
                key: const ValueKey<String>('settings_language_btn'),
                segments: <ButtonSegment<AppLanguage>>[
                  ButtonSegment<AppLanguage>(
                    value: AppLanguage.zh,
                    label: Text(AppLanguage.zh.nativeLabel),
                    icon: const Icon(Icons.translate),
                  ),
                  ButtonSegment<AppLanguage>(
                    value: AppLanguage.en,
                    label: Text(AppLanguage.en.nativeLabel),
                    icon: const Icon(Icons.language),
                  ),
                ],
                selected: <AppLanguage>{_prefs.language},
                onSelectionChanged: (sel) {
                  final nextLang = sel.first;
                  AppLanguageScope.setLanguage(context, nextLang);
                  _update(
                    _prefs.copyWith(language: nextLang, languageSelected: true),
                  );
                },
              ),
              const SizedBox(height: 16),
              Text(s.themeSectionTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<AppThemeMode>(
                key: const ValueKey<String>('settings_theme_mode_btn'),
                segments: <ButtonSegment<AppThemeMode>>[
                  ButtonSegment<AppThemeMode>(
                    value: AppThemeMode.system,
                    label: Text(s.themeModeLabel(AppThemeMode.system)),
                    icon: const Icon(Icons.brightness_auto_outlined),
                  ),
                  ButtonSegment<AppThemeMode>(
                    value: AppThemeMode.light,
                    label: Text(s.themeModeLabel(AppThemeMode.light)),
                    icon: const Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment<AppThemeMode>(
                    value: AppThemeMode.dark,
                    label: Text(s.themeModeLabel(AppThemeMode.dark)),
                    icon: const Icon(Icons.dark_mode_outlined),
                  ),
                ],
                selected: <AppThemeMode>{_prefs.themeMode},
                onSelectionChanged: (sel) {
                  final nextMode = sel.first;
                  AppThemeScope.setMode(context, nextMode);
                  _update(_prefs.copyWith(themeMode: nextMode));
                },
              ),
              const SizedBox(height: 16),
              Text(
                s.defaultOctavesSectionTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                s.defaultOctavesDetail(_prefs.defaultOctaves),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.primary,
                ),
              ),
              Slider(
                value: _prefs.defaultOctaves,
                min: 1.0,
                max: 4.0,
                divisions: 6,
                label: s.octavesSliderBadge(_prefs.defaultOctaves),
                onChanged: (v) {
                  final snapped = (v * 2).round() / 2.0;
                  _update(_prefs.copyWith(defaultOctaves: snapped));
                },
              ),
              const SizedBox(height: 12),
              Text(s.defaultTouchModeTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<TouchMode>(
                segments: <ButtonSegment<TouchMode>>[
                  ButtonSegment<TouchMode>(
                    value: TouchMode.fixed,
                    label: Text(s.touchModeLabel(TouchMode.fixed)),
                    icon: const Icon(Icons.music_note),
                  ),
                  ButtonSegment<TouchMode>(
                    value: TouchMode.glide,
                    label: Text(s.touchModeLabel(TouchMode.glide)),
                    icon: const Icon(Icons.show_chart),
                  ),
                ],
                selected: <TouchMode>{_prefs.defaultTouchMode},
                onSelectionChanged: (sel) {
                  _update(_prefs.copyWith(defaultTouchMode: sel.first));
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.defaultLiveMonitorTitle),
                subtitle: Text(s.defaultLiveMonitorSubtitle),
                value: _prefs.defaultLiveMonitor,
                onChanged: (v) {
                  _update(_prefs.copyWith(defaultLiveMonitor: v));
                },
              ),
              SwitchListTile(
                key: const ValueKey<String>(
                  'settings_include_black_keys_switch',
                ),
                contentPadding: EdgeInsets.zero,
                title: Text(s.defaultBlackKeysTitle),
                subtitle: Text(s.defaultBlackKeysSubtitle),
                value: _prefs.defaultIncludeBlackKeys,
                onChanged: (v) {
                  _update(_prefs.copyWith(defaultIncludeBlackKeys: v));
                },
              ),
              const Divider(height: 28),
              Text(s.touchLineAnimTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                s.touchLineAnimRecommend,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                s.touchLineExtendLabel(_prefs.touchLineExtendSpeed.round()),
                style: theme.textTheme.bodyLarge,
              ),
              Slider(
                key: const ValueKey<String>(
                  'settings_line_extend_speed_slider',
                ),
                value: _prefs.touchLineExtendSpeed,
                min: 200.0,
                max: 3000.0,
                divisions: 28,
                label: '${_prefs.touchLineExtendSpeed.round()} dp/s',
                onChanged: (v) {
                  _update(
                    _prefs.copyWith(
                      touchLineExtendSpeed: (v / 100).round() * 100.0,
                    ),
                  );
                },
              ),
              Text(
                s.touchLineRetractLabel(_prefs.touchLineRetractSpeed.round()),
                style: theme.textTheme.bodyLarge,
              ),
              Slider(
                key: const ValueKey<String>(
                  'settings_line_retract_speed_slider',
                ),
                value: _prefs.touchLineRetractSpeed,
                min: 200.0,
                max: 3000.0,
                divisions: 28,
                label: '${_prefs.touchLineRetractSpeed.round()} dp/s',
                onChanged: (v) {
                  _update(
                    _prefs.copyWith(
                      touchLineRetractSpeed: (v / 100).round() * 100.0,
                    ),
                  );
                },
              ),
              if (_prefs.touchLineExtendSpeed < 800.0 ||
                  _prefs.touchLineRetractSpeed < 800.0) ...<Widget>[
                const SizedBox(height: 6),
                Card.filled(
                  key: const ValueKey<String>('settings_slow_line_warning'),
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.warning_amber_rounded,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            s.slowLineWarning,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const Divider(height: 28),
              Text(
                s.editorInteractionTitle,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Text(s.glideAuditionTitle, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 6),
              SegmentedButton<GlideAuditionMode>(
                key: const ValueKey<String>('settings_glide_audition_btn'),
                segments: <ButtonSegment<GlideAuditionMode>>[
                  ButtonSegment<GlideAuditionMode>(
                    value: GlideAuditionMode.full,
                    label: Text(s.glideAuditionLabel(GlideAuditionMode.full)),
                    icon: const Icon(Icons.queue_music),
                  ),
                  ButtonSegment<GlideAuditionMode>(
                    value: GlideAuditionMode.firstNoteOnly,
                    label: Text(
                      s.glideAuditionLabel(GlideAuditionMode.firstNoteOnly),
                    ),
                    icon: const Icon(Icons.looks_one_outlined),
                  ),
                ],
                selected: <GlideAuditionMode>{_prefs.glideAuditionMode},
                onSelectionChanged: (sel) {
                  _update(_prefs.copyWith(glideAuditionMode: sel.first));
                },
              ),
              const SizedBox(height: 14),
              Text(s.pitchSliderDismissTitle, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 6),
              SegmentedButton<PitchSliderDismissMode>(
                key: const ValueKey<String>(
                  'settings_pitch_slider_dismiss_btn',
                ),
                segments: <ButtonSegment<PitchSliderDismissMode>>[
                  ButtonSegment<PitchSliderDismissMode>(
                    value: PitchSliderDismissMode.onRelease,
                    label: Text(
                      s.pitchSliderDismissLabel(
                        PitchSliderDismissMode.onRelease,
                      ),
                    ),
                    icon: const Icon(Icons.touch_app_outlined),
                  ),
                  ButtonSegment<PitchSliderDismissMode>(
                    value: PitchSliderDismissMode.onTapBlank,
                    label: Text(
                      s.pitchSliderDismissLabel(
                        PitchSliderDismissMode.onTapBlank,
                      ),
                    ),
                    icon: const Icon(Icons.ads_click),
                  ),
                ],
                selected: <PitchSliderDismissMode>{
                  _prefs.pitchSliderDismissMode,
                },
                onSelectionChanged: (sel) {
                  _update(_prefs.copyWith(pitchSliderDismissMode: sel.first));
                },
              ),
              const Divider(height: 28),
              Text(s.licensesSectionTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Card.outlined(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(s.licensesCardText),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          showLicensePage(
                            context: context,
                            applicationName: 'Melody Sketch',
                            applicationVersion: kEnableTutorialFeature
                                ? '1.4.0-tutorial'
                                : '1.4.0',
                          );
                        },
                        icon: const Icon(Icons.description_outlined),
                        label: Text(s.viewAllLicenses),
                      ),
                    ],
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
