import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/editor_controller.dart';
import '../core/midi.dart';
import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../core/playback.dart';
import '../core/platform_bridge.dart';
import '../core/recorder.dart';
import '../core/step_pitch.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import '../ui/top_bar_scaffold.dart';
import 'piano_keyboard.dart';
import 'piano_roll.dart';
import 'pitch_slider_overlay.dart';
import 'recording_page.dart';
import 'settings_page.dart';

class EditorPage extends StatefulWidget {
  const EditorPage({
    super.key,
    required this.project,
    required this.store,
    required this.bridge,
    this.initialPreferences,
    this.playbackClock,
    this.continuationClock,
  });

  final SketchProject project;
  final SketchStore store;
  final MelodyPlatformBridge bridge;
  final GlobalPreferences? initialPreferences;
  final MonotonicClock? playbackClock;
  final MonotonicClock? continuationClock;

  @override
  State<EditorPage> createState() => EditorPageState();
}

class EditorPageState extends State<EditorPage> with WidgetsBindingObserver {
  late final EditorController _controller;
  late final MelodyPlaybackController _playback;
  StreamSubscription<void>? _focusSub;
  bool? _forcedLandscape;
  late GlobalPreferences _prefs;
  String? _pitchSliderNoteId;
  bool _isPickingInsertPoint = false;
  int _insertPointUs = 0;

  EditorController get controller => _controller;
  MelodyPlaybackController get playback => _playback;

  void tutorialSelectNote(String noteId, {bool audition = true}) {
    _handleSelectNote(noteId, audition: audition);
  }

  void tutorialPrepareStepNotes(
    List<EditableNote> notes, {
    String? selectedNoteId,
  }) {
    _playback.pause();
    if (_pitchSliderNoteId != null) {
      _playback.stopSliderPreview();
      _pitchSliderNoteId = null;
    }
    _controller.resetForTutorial(notes, selectedNoteId: selectedNoteId);
  }

  void tutorialOpenPitchSlider(String noteId) {
    _openPitchSliderForNote(noteId);
    final n = _findPitchSliderTarget();
    if (n != null) {
      _controller.beginPitchSlide(noteId);
      _playback.startSliderPreview(n.midi);
    }
  }

  void tutorialUpdatePitchSlider(String noteId, int targetMidi) {
    _playback.switchSliderPreview(targetMidi);
    _controller.updatePitchSlide(noteId, targetMidi);
  }

  void tutorialClosePitchSlider() {
    _playback.stopSliderPreview();
    _controller.endPitchSlide();
    if (mounted) {
      setState(() => _pitchSliderNoteId = null);
    }
  }

  void tutorialPlayFromStart() {
    _playFromStart();
  }

  void tutorialPausePlayback() {
    _playback.pause();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs = widget.initialPreferences ?? const GlobalPreferences();
    _controller = EditorController(
      project: widget.project,
      store: widget.store,
    );
    _playback = MelodyPlaybackController(
      bridge: widget.bridge,
      clock: widget.playbackClock,
    );
    _controller.addListener(_onStateChanged);
    _playback.addListener(_onStateChanged);
    _focusSub = widget.bridge.onAudioFocusLost.listen((_) {
      if (mounted) _playback.pause();
    });
    unawaited(_refreshPreferences());
  }

  Future<void> _refreshPreferences() async {
    final loaded = await widget.store.loadPreferences();
    if (!mounted) return;
    setState(() => _prefs = loaded);
  }

  Future<void> _openSettings() async {
    _playback.pause();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(store: widget.store, initialPrefs: _prefs),
      ),
    );
    await _refreshPreferences();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _playback.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusSub?.cancel();
    _controller.removeListener(_onStateChanged);
    _playback.removeListener(_onStateChanged);
    _playback.dispose();
    _controller.dispose();
    unawaited(SystemChrome.setPreferredOrientations(<DeviceOrientation>[]));
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    final msg = _controller.lastNoticeMessage;
    final kind = _controller.lastNoticeErrorKind;
    if (msg != null) {
      final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
      final text = kind != null ? s.controllerNotice(kind) : msg;
      _controller.clearNotice();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
    setState(() {});
  }

  void _toggleOrientation(bool toLandscape) {
    _playback.pause();
    setState(() {
      _forcedLandscape = toLandscape;
      _controller.setLandscapeMode(toLandscape);
    });
    if (toLandscape) {
      unawaited(
        SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    } else {
      unawaited(
        SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.portraitUp,
        ]),
      );
    }
  }

  void _togglePlayPause() {
    if (_playback.isPlaying) {
      _playback.pause();
    } else {
      _playback.play(
        _controller.displayedNotes,
        _controller.project.originalTake,
      );
    }
  }

  void _playFromStart() {
    _playback.playFromStart(
      _controller.displayedNotes,
      _controller.project.originalTake,
    );
  }

  void _handleSelectNote(
    String noteId, {
    int? stepIndex,
    required bool audition,
  }) {
    if (_pitchSliderNoteId != null && _pitchSliderNoteId != noteId) {
      _pitchSliderNoteId = null;
    }
    _controller.selectNote(noteId, stepIndex: stepIndex);
    if (audition) {
      final note = _controller.selectedNote;
      if (note != null) {
        _playback.auditionNote(
          note,
          _controller.project.originalTake,
          stepIndex: stepIndex,
          glideMode: _prefs.glideAuditionMode,
        );
      }
    }
  }

  void _handleClearSelection() {
    if (_pitchSliderNoteId != null) {
      _pitchSliderNoteId = null;
    }
    _controller.clearSelection();
  }

  void _openPitchSliderForNote(String noteId) {
    _controller.selectNote(noteId, stepIndex: null);
    setState(() => _pitchSliderNoteId = noteId);
  }

  void _handleKeyboardTap(int midi) {
    final sel = _controller.selectedNote;
    if (sel == null) return;
    _controller.applyPitchChange(sel.id, midi);
  }

  int _defaultInsertPointUs() {
    final grid = _controller.gridUs;
    if (_playback.positionUs > 0) {
      return snapToGridUs(_playback.positionUs, grid, minUs: 0);
    }
    final notes = _controller.displayedNotes;
    if (notes.isNotEmpty) {
      final maxEnd = notes.map((n) => n.endUs).reduce(math.max);
      return snapToGridUs(maxEnd + kContinuationGapUs, grid, minUs: 0);
    }
    return kLeadingSilenceUs;
  }

  void _enterInsertPointPickMode() {
    _playback.pause();
    _controller.clearSelection();
    if (_controller.isBigKeyboardOpen) {
      _controller.closeBigKeyboard();
    }
    _controller.setFloatingToolsOpen(false);
    setState(() {
      _pitchSliderNoteId = null;
      _insertPointUs = _defaultInsertPointUs();
      _isPickingInsertPoint = true;
    });
  }

  void _cancelInsertPointPickMode() {
    if (!_isPickingInsertPoint) return;
    setState(() => _isPickingInsertPoint = false);
  }

  Future<void> _launchContinuationRecording() async {
    _playback.pause();
    final insertUs = _insertPointUs;
    final wasForcedLandscape = _forcedLandscape == true;
    if (wasForcedLandscape) {
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.portraitUp,
      ]);
    }
    if (!mounted) return;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final take = _controller.project.originalTake;
    final recordedTake = await Navigator.of(context).push<OriginalTake>(
      MaterialPageRoute<OriginalTake>(
        builder: (_) => RecordingPage(
          store: widget.store,
          bridge: widget.bridge,
          title: s.continuationTitleSuffix(_controller.project.title),
          octaves: take.octaves,
          touchMode: take.touchMode,
          liveMonitorEnabled: take.liveMonitorEnabled,
          includeBlackKeys: take.includeBlackKeys,
          initialBaseMidi: take.initialBaseMidi,
          touchLineExtendSpeed: _prefs.touchLineExtendSpeed,
          touchLineRetractSpeed: _prefs.touchLineRetractSpeed,
          initialMetronomeBpm: _prefs.metronomeBpm,
          initialMetronomePattern: _prefs.metronomePattern,
          initialMetronomeVolume: _prefs.metronomeVolume,
          returnTakeOnFinish: true,
          continuationInsertUs: insertUs,
          clock: widget.continuationClock,
        ),
      ),
    );

    if (wasForcedLandscape) {
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    await _refreshPreferences();
    if (!mounted) return;

    if (recordedTake == null || recordedTake.notes.isEmpty) {
      setState(() => _isPickingInsertPoint = false);
      return;
    }

    final result = _controller.insertRecordedTake(
      insertPointUs: insertUs,
      recordedTake: recordedTake,
    );
    _playback.seekTo(insertUs);
    setState(() => _isPickingInsertPoint = false);

    final startLabel = formatTimeForGrid(insertUs, _controller.gridUs);
    final postStrings = AppLanguageScope.stringsOf(
      context,
      fallback: _prefs.language,
    );
    final msg = postStrings.continuationSnack(
      startLabel: startLabel,
      insertedCount: result.insertedCount,
      tailShiftedCount: result.tailShiftedCount,
    );
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _buildInsertPointBanner(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final grid = _controller.gridUs;
    final notes = _controller.displayedNotes;
    final maxEnd = notes.isEmpty
        ? kLeadingSilenceUs
        : notes.map((n) => n.endUs).reduce(math.max);
    final hasMidSplit = notes.any((n) => n.endUs > _insertPointUs);

    return Material(
      key: const ValueKey<String>('editor_insert_point_banner'),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.playlist_add,
                  size: 18,
                  color: scheme.onTertiaryContainer,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    s.insertBannerPointLabel(
                      formatTimeForGrid(_insertPointUs, grid),
                    ),
                    key: const ValueKey<String>('editor_insert_point_label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onTertiaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('editor_insert_step_back_btn'),
                  tooltip: s.insertStepBackTooltip,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  onPressed: _insertPointUs > 0
                      ? () {
                          setState(() {
                            _insertPointUs = snapToGridUs(
                              _insertPointUs - grid,
                              grid,
                              minUs: 0,
                            );
                          });
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  key: const ValueKey<String>('editor_insert_step_forward_btn'),
                  tooltip: s.insertStepForwardTooltip,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  onPressed: () {
                    setState(() {
                      _insertPointUs = snapToGridUs(
                        _insertPointUs + grid,
                        grid,
                        minUs: 0,
                      );
                    });
                  },
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton(
                  key: const ValueKey<String>('editor_insert_jump_end_btn'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    setState(() {
                      _insertPointUs = snapToGridUs(
                        notes.isEmpty ? kLeadingSilenceUs : maxEnd,
                        grid,
                        minUs: 0,
                      );
                    });
                  },
                  child: Text(s.insertJumpEndBtn),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    s.insertBannerHint(hasMidSplit),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: scheme.onTertiaryContainer.withValues(alpha: 0.85),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  key: const ValueKey<String>('editor_cancel_insert_btn'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _cancelInsertPointPickMode,
                  child: Text(s.cancel),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  key: const ValueKey<String>('editor_confirm_insert_btn'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _launchContinuationRecording,
                  icon: const Icon(Icons.fiber_manual_record, size: 15),
                  label: Text(s.insertStartRecBtn),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportMidi() async {
    _playback.pause();
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    try {
      final bytes = MidiEncoder.encodeProject(_controller.project);
      MidiVerifier.parseAndVerify(bytes);
      final res = await widget.bridge.exportMidi(
        suggestedName: _controller.project.title,
        bytes: bytes,
      );
      if (!mounted) return;
      if (res.status == MidiExportStatus.saved) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.midiExportSuccess)));
      }
      // Cancelled SAF picker silently finishes without error or false success.
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.midiExportFailed(e))));
    }
  }

  Future<void> _openGridDialog() async {
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final customCtrl = TextEditingController(
      text: (_controller.gridUs / 1000000.0).toStringAsFixed(2),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.gridDialogTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(s.gridDialogDesc),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final preset in kGridPresets)
                  ChoiceChip(
                    label: Text(preset.label),
                    selected: _controller.gridUs == preset.us,
                    onSelected: (_) {
                      _controller.setGridUs(preset.us);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: customCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: s.customGridStepLabel,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              final sec = double.tryParse(customCtrl.text.trim());
              if (sec != null && sec >= 0.01 && sec <= 2.0) {
                _controller.setGridUs((sec * 1000000).round());
              }
              Navigator.of(ctx).pop();
            },
            child: Text(s.apply),
          ),
        ],
      ),
    );
    customCtrl.dispose();
  }

  Future<void> _openTimeEditDialog() async {
    final note = _controller.selectedNote;
    if (note == null) return;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final grid = _controller.gridUs;
    final decimals = decimalsForGridUs(grid);
    final steps = resolveNotePitchSteps(note, _controller.project.originalTake);
    final stepIdx =
        (_controller.selectedStepIndex != null &&
            steps.length > 1 &&
            _controller.selectedStepIndex! >= 0 &&
            _controller.selectedStepIndex! < steps.length)
        ? _controller.selectedStepIndex!
        : null;
    var startUs = note.startUs;
    var durationUs = stepIdx != null
        ? steps[stepIdx].durationUs
        : note.durationUs;
    final startCtrl = TextEditingController(
      text: (startUs / 1000000.0).toStringAsFixed(decimals),
    );
    final durCtrl = TextEditingController(
      text: (durationUs / 1000000.0).toStringAsFixed(decimals),
    );

    final dialogTitle = s.exactTimeDialogTitle(
      midi: stepIdx != null ? steps[stepIdx].midi : note.midi,
      stepIdx: stepIdx,
      totalSteps: steps.length,
    );
    final durLabel = s.exactTimeDurLabel(stepIdx != null);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void stepStart(int dir) {
            startUs = snapToGridUs(startUs + dir * grid, grid, minUs: 0);
            startCtrl.text = (startUs / 1000000.0).toStringAsFixed(decimals);
            setDialogState(() {});
          }

          void stepDur(int dir) {
            durationUs = snapToGridUs(
              durationUs + dir * grid,
              grid,
              minUs: grid,
            );
            durCtrl.text = (durationUs / 1000000.0).toStringAsFixed(decimals);
            setDialogState(() {});
          }

          return AlertDialog(
            title: Text(dialogTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  s.exactTimeGridLabel(
                    (grid / 1000000.0).toStringAsFixed(decimals),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: () => stepStart(-1),
                      icon: const Icon(Icons.remove),
                    ),
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: s.startTimeSecLabel,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => stepStart(1),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: () => stepDur(-1),
                      icon: const Icon(Icons.remove),
                    ),
                    Expanded(
                      child: TextField(
                        controller: durCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: durLabel,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => stepDur(1),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: () {
                  final sSec = double.tryParse(startCtrl.text.trim());
                  final dSec = double.tryParse(durCtrl.text.trim());
                  final sUs = sSec != null ? (sSec * 1000000).round() : startUs;
                  final dUs = dSec != null
                      ? (dSec * 1000000).round()
                      : durationUs;
                  _controller.commitExactTimeEdit(
                    note.id,
                    sUs,
                    dUs,
                    stepIndex: stepIdx,
                  );
                  Navigator.of(ctx).pop();
                },
                child: Text(s.save),
              ),
            ],
          );
        },
      ),
    );
    startCtrl.dispose();
    durCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final isLandscape = _forcedLandscape ?? mediaLandscape;
    _controller.setLandscapeMode(isLandscape);

    if (isLandscape) {
      return _buildLandscapeDesk(context);
    }
    return _buildPortraitEditor(context);
  }

  Widget _buildNoteStatusLine(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final sel = _controller.selectedNote;
    if (sel == null) {
      return Text(
        s.editorUnselectedHint,
        key: const ValueKey<String>('editor_note_status_text'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      );
    }
    final isRef = sel.id == _controller.referenceNoteId;
    final steps = resolveNotePitchSteps(sel, _controller.project.originalTake);
    final stepIdx = _controller.selectedStepIndex;
    final startStr = formatTimeForGrid(sel.startUs, _controller.gridUs);
    final durStr = formatTimeForGrid(sel.durationUs, _controller.gridUs);

    final String summary;
    if (steps.length > 1 &&
        stepIdx != null &&
        stepIdx >= 0 &&
        stepIdx < steps.length) {
      final seg = steps[stepIdx];
      final segDurStr = formatTimeForGrid(seg.durationUs, _controller.gridUs);
      summary = s.editorStepStatus(
        stepIdx: stepIdx,
        totalSteps: steps.length,
        midi: seg.midi,
        isRef: isRef,
        segDurStr: segDurStr,
        hasPendingDraft: _controller.hasPendingDraft,
      );
    } else if (steps.length > 1) {
      summary = s.editorGlideStatus(
        stepCount: steps.length,
        firstMidi: steps.first.midi,
        lastMidi: steps.last.midi,
        isRef: isRef,
        startStr: startStr,
        durStr: durStr,
        hasPendingDraft: _controller.hasPendingDraft,
      );
    } else {
      summary = s.editorSingleStatus(
        midi: sel.midi,
        isRef: isRef,
        startStr: startStr,
        durStr: durStr,
        hasPendingDraft: _controller.hasPendingDraft,
      );
    }

    return Text(
      summary,
      key: const ValueKey<String>('editor_note_status_text'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: _controller.hasPendingDraft ? scheme.tertiary : scheme.primary,
      ),
    );
  }

  EditableNote? _findPitchSliderTarget() {
    final targetId = _pitchSliderNoteId;
    if (targetId == null) return null;
    for (final n in _controller.displayedNotes) {
      if (n.id == targetId) return n;
    }
    return null;
  }

  Widget _buildPitchSliderWidget(Axis orientation) {
    final target = _findPitchSliderTarget()!;
    return PitchSliderOverlay(
      orientation: orientation,
      currentMidi: target.midi,
      isReferenceNote: target.id == _controller.referenceNoteId,
      isGlideNote: isMultiStepGlideNote(
        target,
        _controller.project.originalTake,
      ),
      dismissMode: _prefs.pitchSliderDismissMode,
      onSlideStart: (midi) {
        _controller.beginPitchSlide(target.id);
        _playback.startSliderPreview(midi);
      },
      onPitchChanged: (midi) {
        _playback.switchSliderPreview(midi);
        _controller.updatePitchSlide(target.id, midi);
      },
      onSlideEnd: () {
        _playback.stopSliderPreview();
        _controller.endPitchSlide();
      },
      onDismissRequest: () {
        _playback.stopSliderPreview();
        _controller.endPitchSlide();
        if (mounted) {
          setState(() => _pitchSliderNoteId = null);
        }
      },
    );
  }

  int? _selectedKeyboardMidi() {
    final step = _controller.selectedStep;
    if (step != null) {
      return isOutOfPianoRange(step.midi) ? null : step.midi;
    }
    final sel = _controller.selectedNote;
    if (sel == null || isOutOfPianoRange(sel.midi)) return null;
    return sel.midi;
  }

  Widget _buildPortraitEditor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final sel = _controller.selectedNote;
    final isRef = sel != null && sel.id == _controller.referenceNoteId;
    final gridLabel = formatTimeForGrid(_controller.gridUs, _controller.gridUs);
    final activeSliderTarget = _findPitchSliderTarget();

    return TopBarScaffold(
      title: Text(
        _controller.project.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: <Widget>[
        IconButton(
          key: const ValueKey<String>('editor_settings_btn'),
          tooltip: s.editorSettingsTooltip,
          icon: const Icon(Icons.settings_outlined),
          onPressed: _openSettings,
        ),
        IconButton(
          key: const ValueKey<String>('editor_to_landscape_btn'),
          tooltip: s.editorLandscapeTooltip,
          icon: const Icon(Icons.screen_rotation),
          onPressed: () => _toggleOrientation(true),
        ),
        IconButton(
          key: const ValueKey<String>('editor_export_midi_btn'),
          tooltip: s.editorExportTooltip,
          icon: const Icon(Icons.ios_share),
          onPressed: _exportMidi,
        ),
      ],
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              Container(
                key: const ValueKey<String>('editor_top_playback_bar'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                color: scheme.surface,
                child: Row(
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey<String>('editor_play_pause_btn'),
                      tooltip: _playback.isPlaying
                          ? s.pauseTooltip
                          : s.playTooltip,
                      icon: Icon(
                        _playback.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      onPressed: _togglePlayPause,
                    ),
                    IconButton(
                      key: const ValueKey<String>('editor_restart_btn'),
                      tooltip: s.restartTooltip,
                      icon: const Icon(Icons.replay),
                      onPressed: _playFromStart,
                    ),
                    ActionChip(
                      key: const ValueKey<String>('editor_grid_btn'),
                      label: Text(s.gridChipLabel(gridLabel)),
                      onPressed: _openGridDialog,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: _buildNoteStatusLine(context)),
                  ],
                ),
              ),
              if (_isPickingInsertPoint) _buildInsertPointBanner(context),
              Expanded(
                child: PianoRollView(
                  notes: _controller.displayedNotes,
                  originalTake: _controller.project.originalTake,
                  selectedNoteId: _controller.selectedNoteId,
                  selectedStepIndex: _controller.selectedStepIndex,
                  referenceNoteId: _controller.referenceNoteId,
                  gridUs: _controller.gridUs,
                  trackTotalDurationUs: _controller.trackTotalDurationUs,
                  playbackPositionUs: _playback.positionUs,
                  isPlaying: _playback.isPlaying,
                  onSelectNote: _handleSelectNote,
                  onClearSelection: _handleClearSelection,
                  onMoveNote: _controller.commitOrPreviewMove,
                  onMoveNoteWithPitch: _controller.commitOrPreviewMoveWithPitch,
                  onResizeNote: _controller.commitOrPreviewResize,
                  onResizeNoteStep: _controller.commitOrPreviewResizeStep,
                  onDoubleTapNote: _openPitchSliderForNote,
                  onSeekTimeUs: _playback.seekTo,
                  insertPointUs: _isPickingInsertPoint ? _insertPointUs : null,
                  onPickInsertPointUs: (us) =>
                      setState(() => _insertPointUs = us),
                ),
              ),
              Container(
                key: const ValueKey<String>('editor_bottom_action_bar'),
                color: scheme.surfaceContainerLow,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>(
                          'editor_continue_record_btn',
                        ),
                        onPressed: _isPickingInsertPoint
                            ? _cancelInsertPointPickMode
                            : _enterInsertPointPickMode,
                        icon: Icon(
                          _isPickingInsertPoint
                              ? Icons.close
                              : Icons.fiber_manual_record_outlined,
                          size: 18,
                        ),
                        label: Text(
                          _isPickingInsertPoint ? s.exitPickBtn : s.continueBtn,
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        key: const ValueKey<String>('editor_ref_btn'),
                        label: Text(isRef ? s.clearRefBtn : s.setRefBtn),
                        selected: isRef,
                        onSelected: sel == null
                            ? null
                            : (_) => _controller.toggleReferenceNote(sel.id),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: sel == null ? null : _openTimeEditDialog,
                        icon: const Icon(Icons.schedule, size: 18),
                        label: Text(s.timeBtn),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: sel == null
                            ? null
                            : () => _controller.duplicateNote(sel.id),
                        icon: const Icon(Icons.copy, size: 18),
                        label: Text(s.copyBtn),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        onPressed: sel == null
                            ? null
                            : () => _controller.deleteNote(sel.id),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(s.deleteBtn),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: s.undoTooltip,
                        icon: const Icon(Icons.undo),
                        onPressed: _controller.canUndo
                            ? _controller.undo
                            : null,
                      ),
                      IconButton(
                        tooltip: s.redoTooltip,
                        icon: const Icon(Icons.redo),
                        onPressed: _controller.canRedo
                            ? _controller.redo
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              PianoKeyboard(
                key: const ValueKey<String>('editor_piano_keyboard'),
                selectedMidi: _selectedKeyboardMidi(),
                onKeyDown: _playback.startKeyboardPreview,
                onKeyUp: _playback.stopKeyboardPreview,
                onKeyTap: _handleKeyboardTap,
                height: 118,
              ),
            ],
          ),
          if (activeSliderTarget != null)
            _buildPitchSliderWidget(Axis.vertical),
        ],
      ),
    );
  }

  Widget _buildLandscapeDesk(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final sel = _controller.selectedNote;

    return Scaffold(
      key: const ValueKey<String>('landscape_desk_root'),
      backgroundColor: scheme.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalH = constraints.maxHeight;
            // Big keyboard takes 44% (<50%) leaving upper 56% for Piano Roll.
            final bigKeyH = (totalH * 0.44).clamp(112.0, totalH * 0.46);
            const rightRailW = 48.0;

            return Stack(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        children: <Widget>[
                          Container(
                            height: 28,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: scheme.surface,
                              border: Border(
                                bottom: BorderSide(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                            ),
                            child: _buildNoteStatusLine(context),
                          ),
                          if (_isPickingInsertPoint)
                            _buildInsertPointBanner(context),
                          Expanded(
                            child: Stack(
                              children: <Widget>[
                                PianoRollView(
                                  notes: _controller.displayedNotes,
                                  originalTake:
                                      _controller.project.originalTake,
                                  selectedNoteId: _controller.selectedNoteId,
                                  selectedStepIndex:
                                      _controller.selectedStepIndex,
                                  referenceNoteId: _controller.referenceNoteId,
                                  gridUs: _controller.gridUs,
                                  trackTotalDurationUs:
                                      _controller.trackTotalDurationUs,
                                  playbackPositionUs: _playback.positionUs,
                                  isPlaying: _playback.isPlaying,
                                  onSelectNote: _handleSelectNote,
                                  onClearSelection: _handleClearSelection,
                                  onMoveNote: _controller.commitOrPreviewMove,
                                  onMoveNoteWithPitch:
                                      _controller.commitOrPreviewMoveWithPitch,
                                  onResizeNote:
                                      _controller.commitOrPreviewResize,
                                  onResizeNoteStep:
                                      _controller.commitOrPreviewResizeStep,
                                  onDoubleTapNote: _openPitchSliderForNote,
                                  onSeekTimeUs: _playback.seekTo,
                                  insertPointUs: _isPickingInsertPoint
                                      ? _insertPointUs
                                      : null,
                                  onPickInsertPointUs: (us) =>
                                      setState(() => _insertPointUs = us),
                                ),
                                if (_findPitchSliderTarget() != null)
                                  _buildPitchSliderWidget(Axis.horizontal),
                              ],
                            ),
                          ),
                          if (_controller.isBigKeyboardOpen)
                            SizedBox(
                              key: const ValueKey<String>(
                                'landscape_big_keyboard',
                              ),
                              height: bigKeyH,
                              child: PianoKeyboard(
                                selectedMidi: _selectedKeyboardMidi(),
                                onKeyDown: _playback.startKeyboardPreview,
                                onKeyUp: _playback.stopKeyboardPreview,
                                onKeyTap: _handleKeyboardTap,
                                height: bigKeyH,
                                whiteKeyWidth: 50,
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Permanent narrow right control rail (never covered by big keyboard).
                    Container(
                      key: const ValueKey<String>('landscape_control_rail'),
                      width: rightRailW,
                      height: totalH,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        border: Border(
                          left: BorderSide(color: scheme.outlineVariant),
                        ),
                      ),
                      child: Column(
                        children: <Widget>[
                          if (_controller.isBigKeyboardOpen) ...<Widget>[
                            const SizedBox(height: 4),
                            IconButton(
                              key: const ValueKey<String>(
                                'landscape_confirm_draft_btn',
                              ),
                              tooltip: s.confirmDraftTooltip,
                              style: IconButton.styleFrom(
                                backgroundColor: _controller.hasPendingDraft
                                    ? scheme.primary
                                    : scheme.secondaryContainer,
                                foregroundColor: _controller.hasPendingDraft
                                    ? scheme.onPrimary
                                    : scheme.onSecondaryContainer,
                              ),
                              icon: const Icon(Icons.check),
                              onPressed: () {
                                final saved = _controller.confirmPendingDraft();
                                if (!saved && sel != null) {
                                  // Also confirms current sounding pitch even if untouched.
                                  _controller.applyPitchChange(
                                    sel.id,
                                    sel.midi,
                                  );
                                  _controller.confirmPendingDraft();
                                }
                              },
                            ),
                            IconButton(
                              key: const ValueKey<String>(
                                'landscape_close_big_keyboard_btn',
                              ),
                              tooltip: s.closeBigKeyboardTooltip,
                              icon: const Icon(Icons.keyboard_hide),
                              onPressed: _controller.closeBigKeyboard,
                            ),
                          ],
                          const Spacer(),
                          IconButton(
                            key: const ValueKey<String>(
                              'landscape_toggle_tools_btn',
                            ),
                            tooltip: _controller.isFloatingToolsOpen
                                ? s.hideToolsTooltip
                                : s.showToolsTooltip,
                            icon: Icon(
                              _controller.isFloatingToolsOpen
                                  ? Icons.close
                                  : Icons.tune,
                            ),
                            onPressed: () {
                              _controller.setFloatingToolsOpen(
                                !_controller.isFloatingToolsOpen,
                              );
                            },
                          ),
                          IconButton(
                            tooltip: _playback.isPlaying
                                ? s.pauseTooltip
                                : s.playTooltip,
                            icon: Icon(
                              _playback.isPlaying
                                  ? Icons.pause
                                  : Icons.play_arrow,
                            ),
                            onPressed: _togglePlayPause,
                          ),
                          const SizedBox(height: 6),
                        ],
                      ),
                    ),
                  ],
                ),
                // Non-modal floating tool panel layered strictly ABOVE track AND big keyboard.
                if (_controller.isFloatingToolsOpen)
                  Positioned(
                    right: rightRailW + 8,
                    top: 8,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: math.min(
                          340.0,
                          constraints.maxWidth - rightRailW - 16,
                        ),
                        maxHeight: math.max(120.0, totalH - 16),
                      ),
                      child: _buildFloatingToolsCard(context),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFloatingToolsCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = AppLanguageScope.stringsOf(context, fallback: _prefs.language);
    final sel = _controller.selectedNote;
    final isRef = sel != null && sel.id == _controller.referenceNoteId;
    final gridLabel = formatTimeForGrid(_controller.gridUs, _controller.gridUs);

    return Material(
      key: const ValueKey<String>('landscape_floating_tools'),
      elevation: 6,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  s.landscapeToolsTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                IconButton(
                  tooltip: s.backToListTooltip,
                  icon: const Icon(Icons.arrow_back, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                IconButton(
                  key: const ValueKey<String>('landscape_to_portrait_btn'),
                  tooltip: s.backToPortraitTooltip,
                  icon: const Icon(Icons.screen_lock_portrait, size: 20),
                  onPressed: () => _toggleOrientation(false),
                ),
              ],
            ),
            const Divider(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                FilledButton.tonalIcon(
                  key: const ValueKey<String>('landscape_continue_record_btn'),
                  onPressed: _enterInsertPointPickMode,
                  icon: const Icon(
                    Icons.fiber_manual_record_outlined,
                    size: 18,
                  ),
                  label: Text(s.continueBtn),
                ),
                FilledButton.tonalIcon(
                  onPressed: _togglePlayPause,
                  icon: Icon(
                    _playback.isPlaying ? Icons.pause : Icons.play_arrow,
                    size: 18,
                  ),
                  label: Text(_playback.isPlaying ? s.pauseShort : s.playShort),
                ),
                OutlinedButton.icon(
                  onPressed: _playFromStart,
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(s.fromStartShort),
                ),
                ActionChip(
                  label: Text(s.gridChipLabel(gridLabel)),
                  onPressed: _openGridDialog,
                ),
                FilterChip(
                  label: Text(isRef ? s.clearRefShortBtn : s.setRefBtn),
                  selected: isRef,
                  onSelected: sel == null
                      ? null
                      : (_) => _controller.toggleReferenceNote(sel.id),
                ),
                OutlinedButton.icon(
                  onPressed: sel == null ? null : _openTimeEditDialog,
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text(s.timeBtn),
                ),
                OutlinedButton.icon(
                  onPressed: sel == null
                      ? null
                      : () => _controller.duplicateNote(sel.id),
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(s.copyBtn),
                ),
                OutlinedButton.icon(
                  onPressed: sel == null
                      ? null
                      : () => _controller.deleteNote(sel.id),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(s.deleteBtn),
                ),
                IconButton(
                  tooltip: s.undoTooltip,
                  icon: const Icon(Icons.undo),
                  onPressed: _controller.canUndo ? _controller.undo : null,
                ),
                IconButton(
                  tooltip: s.redoTooltip,
                  icon: const Icon(Icons.redo),
                  onPressed: _controller.canRedo ? _controller.redo : null,
                ),
                OutlinedButton.icon(
                  onPressed: _exportMidi,
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text(s.exportMidiBtn),
                ),
                OutlinedButton.icon(
                  onPressed: _openSettings,
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: Text(s.settings),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey<String>('open_big_keyboard_btn'),
              onPressed: _controller.isBigKeyboardOpen
                  ? () => _controller.setFloatingToolsOpen(false)
                  : _controller.openBigKeyboard,
              icon: const Icon(Icons.piano),
              label: Text(
                _controller.isBigKeyboardOpen
                    ? s.backToBigKeyboardBtn
                    : s.openBigKeyboardBtn,
              ),
            ),
            if (!_controller.isBigKeyboardOpen) ...<Widget>[
              const SizedBox(height: 8),
              SizedBox(
                height: 84,
                child: PianoKeyboard(
                  selectedMidi: _selectedKeyboardMidi(),
                  onKeyDown: _playback.startKeyboardPreview,
                  onKeyUp: _playback.stopKeyboardPreview,
                  onKeyTap: _handleKeyboardTap,
                  height: 84,
                  whiteKeyWidth: 36,
                  compact: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
