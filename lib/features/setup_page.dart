import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../core/platform_bridge.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import '../ui/top_bar_scaffold.dart';
import 'piano_keyboard.dart';
import 'recording_page.dart';

class SetupPage extends StatefulWidget {
  const SetupPage({
    super.key,
    required this.store,
    required this.bridge,
    required this.preferences,
  });

  final SketchStore store;
  final MelodyPlatformBridge bridge;
  final GlobalPreferences preferences;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  static const int _previewVoiceId = 502;

  late final TextEditingController _titleController;
  late double _octaves;
  late TouchMode _touchMode;
  late bool _liveMonitor;
  late bool _includeBlackKeys;
  bool _useCustomBase = false;
  int _baseMidi = kDefaultCenterMidi;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
    _titleController = TextEditingController(
      text: AppStrings(widget.preferences.language).defaultDraftTitle(stamp),
    );
    _octaves = widget.preferences.defaultOctaves;
    _touchMode = widget.preferences.defaultTouchMode;
    _liveMonitor = widget.preferences.defaultLiveMonitor;
    _includeBlackKeys = widget.preferences.defaultIncludeBlackKeys;
  }

  @override
  void dispose() {
    unawaited(widget.bridge.hardStop());
    _titleController.dispose();
    super.dispose();
  }

  void _startRecording() {
    unawaited(widget.bridge.hardStop());
    final s = AppLanguageScope.stringsOf(
      context,
      fallback: widget.preferences.language,
    );
    final title = _titleController.text.trim().isEmpty
        ? s.untitledSketch
        : _titleController.text.trim();
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => RecordingPage(
          store: widget.store,
          bridge: widget.bridge,
          title: title,
          octaves: _octaves,
          touchMode: _touchMode,
          liveMonitorEnabled: _liveMonitor,
          includeBlackKeys: _includeBlackKeys,
          initialBaseMidi: _useCustomBase ? _baseMidi : null,
          touchLineExtendSpeed: widget.preferences.touchLineExtendSpeed,
          touchLineRetractSpeed: widget.preferences.touchLineRetractSpeed,
          initialMetronomeBpm: widget.preferences.metronomeBpm,
          initialMetronomePattern: widget.preferences.metronomePattern,
          initialMetronomeVolume: widget.preferences.metronomeVolume,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppLanguageScope.stringsOf(
      context,
      fallback: widget.preferences.language,
    );
    final rangeSemis = (_octaves * 12).round();
    final halfSemis = (_octaves * 6).round();
    final anchorMidi = _useCustomBase ? _baseMidi : kDefaultCenterMidi;
    final lowDefaultMidi = (kDefaultCenterMidi - halfSemis).clamp(0, 127);
    final highDefaultMidi = (kDefaultCenterMidi + halfSemis).clamp(0, 127);
    final mayExceedPianoRange =
        _useCustomBase &&
        (_baseMidi - rangeSemis < kPianoMinMidi ||
            _baseMidi + rangeSemis > kPianoMaxMidi);
    final customLowDesc = _baseMidi - rangeSemis < kPianoMinMidi
        ? s.outOfLowRangeBound(kPianoMinMidi)
        : midiToName(_baseMidi - rangeSemis);
    final customHighDesc = _baseMidi + rangeSemis > kPianoMaxMidi
        ? s.outOfHighRangeBound(kPianoMaxMidi)
        : midiToName(_baseMidi + rangeSemis);

    return TopBarScaffold(
      title: Text(s.setupTitle),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              TextField(
                key: const ValueKey<String>('setup_title_field'),
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: s.projectTitleLabel,
                  border: const OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.done,
              ),
              const SizedBox(height: 20),
              Text(s.referencePitchTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                key: const ValueKey<String>('setup_base_mode_btn'),
                segments: <ButtonSegment<bool>>[
                  ButtonSegment<bool>(
                    value: false,
                    label: Text(
                      s.baseModeDefaultLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: const Icon(Icons.center_focus_strong),
                  ),
                  ButtonSegment<bool>(
                    value: true,
                    label: Text(
                      s.baseModeCustomLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: const Icon(Icons.piano),
                  ),
                ],
                selected: <bool>{_useCustomBase},
                onSelectionChanged: (sel) {
                  setState(() => _useCustomBase = sel.first);
                },
              ),
              if (_useCustomBase) ...<Widget>[
                const SizedBox(height: 10),
                Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              s.currentBaseLabel(_baseMidi),
                              key: const ValueKey<String>(
                                'setup_base_midi_label',
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              s.customBaseFirstTouchHint,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: PianoKeyboard(
                            selectedMidi: _baseMidi,
                            height: 104,
                            whiteKeyWidth: 38,
                            compact: true,
                            onKeyDown: (midi) {
                              widget.bridge.noteOn(_previewVoiceId, midi);
                            },
                            onKeyUp: () {
                              widget.bridge.noteOff(_previewVoiceId);
                            },
                            onKeyTap: (midi) {
                              final nextBase = _includeBlackKeys
                                  ? midi
                                  : snapToNearestWhiteMidi(midi)
                                        .clamp(kPianoMinMidi, kPianoMaxMidi);
                              setState(() => _baseMidi = nextBase);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  s.defaultBaseDesc,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text(s.setupOctavesTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                s.setupOctavesSummary(
                  octaves: _octaves,
                  useCustomBase: _useCustomBase,
                  anchorMidi: anchorMidi,
                  lowDefaultMidi: lowDefaultMidi,
                  highDefaultMidi: highDefaultMidi,
                  customLowDesc: customLowDesc,
                  customHighDesc: customHighDesc,
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.primary,
                ),
              ),
              Slider(
                key: const ValueKey<String>('setup_octaves_slider'),
                value: _octaves,
                min: 1.0,
                max: 4.0,
                divisions: 6,
                label: s.octavesSliderBadge(_octaves),
                onChanged: (v) {
                  setState(() => _octaves = (v * 2).round() / 2.0);
                },
              ),
              const SizedBox(height: 14),
              Text(s.setupTouchModeTitle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<TouchMode>(
                key: const ValueKey<String>('setup_touch_mode_btn'),
                segments: <ButtonSegment<TouchMode>>[
                  ButtonSegment<TouchMode>(
                    value: TouchMode.fixed,
                    label: Text(
                      s.touchModeLabel(TouchMode.fixed),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: const Icon(Icons.music_note),
                  ),
                  ButtonSegment<TouchMode>(
                    value: TouchMode.glide,
                    label: Text(
                      s.touchModeLabel(TouchMode.glide),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    icon: const Icon(Icons.show_chart),
                  ),
                ],
                selected: <TouchMode>{_touchMode},
                onSelectionChanged: (sel) {
                  setState(() => _touchMode = sel.first);
                },
              ),
              const SizedBox(height: 6),
              Text(
                s.setupTouchModeDesc(_touchMode),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                key: const ValueKey<String>('setup_live_monitor_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(s.setupLiveMonitorTitle),
                subtitle: Text(s.setupLiveMonitorSubtitle),
                value: _liveMonitor,
                onChanged: (v) => setState(() => _liveMonitor = v),
              ),
              SwitchListTile(
                key: const ValueKey<String>('setup_include_black_keys_switch'),
                contentPadding: EdgeInsets.zero,
                title: Text(s.setupIncludeBlackKeysTitle),
                subtitle: Text(s.setupIncludeBlackKeysSubtitle),
                value: _includeBlackKeys,
                onChanged: (v) {
                  setState(() {
                    _includeBlackKeys = v;
                    if (!v && isBlackKeyMidi(_baseMidi)) {
                      _baseMidi = snapToNearestWhiteMidi(_baseMidi)
                          .clamp(kPianoMinMidi, kPianoMaxMidi);
                    }
                  });
                },
              ),
              if (mayExceedPianoRange) ...<Widget>[
                const SizedBox(height: 12),
                Card.filled(
                  key: const ValueKey<String>('setup_out_of_range_warning'),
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
                            s.setupOutOfRangeWarning(_baseMidi, _octaves),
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
              const SizedBox(height: 24),
              FilledButton.icon(
                key: const ValueKey<String>('setup_start_recording_btn'),
                onPressed: _startRecording,
                icon: const Icon(Icons.fiber_manual_record),
                label: Text(s.enterRecordingPadBtn),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
