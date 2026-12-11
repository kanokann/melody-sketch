import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../core/platform_bridge.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import 'editor_page.dart';
import 'piano_roll.dart';
import 'recording_page.dart';
import 'setup_page.dart';

enum _TutorialStageKind { welcome, setup, recording, editor }

enum _CardPlacement { auto, top, bottom }

class _TutorialStepSpec {
  const _TutorialStepSpec({
    required this.stage,
    required this.title,
    required this.body,
    required this.targetKeys,
    this.scrollTargetKey,
    this.scrollAlignment = 0.15,
    this.cardPlacement = _CardPlacement.auto,
    this.hasAnimatedDemo = false,
  });

  final _TutorialStageKind stage;
  final String title;
  final String body;
  final List<String> targetKeys;
  final String? scrollTargetKey;
  final double scrollAlignment;
  final _CardPlacement cardPlacement;
  final bool hasAnimatedDemo;
}

class TutorialFlowPage extends StatefulWidget {
  const TutorialFlowPage({
    super.key,
    required this.realStore,
    required this.bridge,
    required this.preferences,
  });

  final SketchStore realStore;
  final MelodyPlatformBridge bridge;
  final GlobalPreferences preferences;

  @override
  State<TutorialFlowPage> createState() => _TutorialFlowPageState();
}

class _TutorialFlowPageState extends State<TutorialFlowPage>
    with TickerProviderStateMixin {
  static List<_TutorialStepSpec> _stepsFor(AppStrings s) {
    final texts = s.tutorialSteps;
    return <_TutorialStepSpec>[
      _TutorialStepSpec(
        stage: _TutorialStageKind.welcome,
        title: texts[0].title,
        body: texts[0].body,
        targetKeys: const <String>[],
        cardPlacement: _CardPlacement.bottom,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.setup,
        title: texts[1].title,
        body: texts[1].body,
        targetKeys: const <String>['setup_title_field', 'setup_base_mode_btn'],
        scrollTargetKey: 'setup_title_field',
        scrollAlignment: 0.0,
        cardPlacement: _CardPlacement.bottom,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.setup,
        title: texts[2].title,
        body: texts[2].body,
        targetKeys: const <String>[
          'setup_octaves_slider',
          'setup_touch_mode_btn',
        ],
        scrollTargetKey: 'setup_octaves_slider',
        scrollAlignment: 0.05,
        cardPlacement: _CardPlacement.bottom,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.setup,
        title: texts[3].title,
        body: texts[3].body,
        targetKeys: const <String>[
          'setup_live_monitor_switch',
          'setup_include_black_keys_switch',
          'setup_start_recording_btn',
        ],
        scrollTargetKey: 'setup_start_recording_btn',
        scrollAlignment: 0.92,
        cardPlacement: _CardPlacement.top,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.recording,
        title: texts[4].title,
        body: texts[4].body,
        targetKeys: const <String>[
          'recording_top_status_row',
          'recording_metronome_bar',
        ],
        cardPlacement: _CardPlacement.bottom,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.recording,
        title: texts[5].title,
        body: texts[5].body,
        targetKeys: const <String>['recording_touch_pad'],
        cardPlacement: _CardPlacement.bottom,
        hasAnimatedDemo: true,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[6].title,
        body: texts[6].body,
        targetKeys: const <String>['piano_roll_canvas'],
        cardPlacement: _CardPlacement.top,
        hasAnimatedDemo: true,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[7].title,
        body: texts[7].body,
        targetKeys: const <String>['piano_roll_canvas'],
        cardPlacement: _CardPlacement.top,
        hasAnimatedDemo: true,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[8].title,
        body: texts[8].body,
        targetKeys: const <String>[
          'piano_roll_canvas',
          'editor_piano_keyboard',
        ],
        cardPlacement: _CardPlacement.top,
        hasAnimatedDemo: true,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[9].title,
        body: texts[9].body,
        targetKeys: const <String>['editor_bottom_action_bar'],
        cardPlacement: _CardPlacement.top,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[10].title,
        body: texts[10].body,
        targetKeys: const <String>[
          'editor_top_playback_bar',
          'editor_to_landscape_btn',
          'editor_export_midi_btn',
        ],
        cardPlacement: _CardPlacement.bottom,
        hasAnimatedDemo: true,
      ),
      _TutorialStepSpec(
        stage: _TutorialStageKind.editor,
        title: texts[11].title,
        body: texts[11].body,
        targetKeys: const <String>[],
        cardPlacement: _CardPlacement.bottom,
      ),
    ];
  }

  static const int _totalSteps = 12;

  late AppStrings _strings;
  List<_TutorialStepSpec> get _steps => _stepsFor(_strings);

  static const EditableNote _rawN1 = EditableNote(
    id: 'tut_n1',
    startUs: 1000000,
    durationUs: 400000,
    midi: 60,
  );
  static const EditableNote _rawN2 = EditableNote(
    id: 'tut_n2',
    startUs: 1500000,
    durationUs: 400000,
    midi: 60,
  );
  static const EditableNote _rawN3F4 = EditableNote(
    id: 'tut_n3',
    startUs: 2000000,
    durationUs: 400000,
    midi: 65,
  );
  static const EditableNote _calN3G4 = EditableNote(
    id: 'tut_n3',
    startUs: 2000000,
    durationUs: 400000,
    midi: 67,
  );
  static const EditableNote _rawN4A4 = EditableNote(
    id: 'tut_n4',
    startUs: 2650000,
    durationUs: 200000,
    midi: 69,
  );
  static const EditableNote _calN4G4 = EditableNote(
    id: 'tut_n4',
    startUs: 2500000,
    durationUs: 500000,
    midi: 67,
  );

  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _stageKey = GlobalKey();

  Directory? _tempDir;
  SketchStore? _tempStore;
  late final SketchProject _twinkleProject;

  int _stepIndex = 0;
  int _recordingResetSeq = 0;
  int _runGen = 0;
  bool _exiting = false;
  bool _cardCollapsed = false;
  Timer? _demoTimer;
  Completer<bool>? _demoCompleter;

  List<Rect> _spotlightRects = const <Rect>[];
  List<Rect> _prevSpotlightRects = const <Rect>[];
  late final AnimationController _spotlightAnimCtrl;

  Offset? _cursorPos;
  bool _cursorPressing = false;
  String? _cursorBadge;
  Duration _cursorMoveDuration = const Duration(milliseconds: 440);

  @override
  void initState() {
    super.initState();
    _strings = AppStrings(widget.preferences.language);
    _spotlightAnimCtrl =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 280),
        )..addListener(() {
          if (mounted) setState(() {});
        });
    _twinkleProject = _buildTwinkleProject();
    unawaited(_initTempStore());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _strings = AppLanguageScope.stringsOf(
      context,
      fallback: widget.preferences.language,
    );
  }

  Future<void> _initTempStore() async {
    final dir = await Directory.systemTemp.createTemp('melody_tutorial_');
    final store = await SketchStore.open(directory: dir);
    if (!mounted) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
      return;
    }
    setState(() {
      _tempDir = dir;
      _tempStore = store;
    });
  }

  SketchProject _buildTwinkleProject() {
    double uForMidi(double midi) => 0.5 + (midi - 60.0) / 24.0;
    final take = OriginalTake(
      centerMidi: 60,
      octaves: 2.0,
      touchMode: TouchMode.fixed,
      liveMonitorEnabled: true,
      totalRecordedDurationUs: 2000000,
      notes: <RawRecordedNote>[
        RawRecordedNote(
          id: 't1',
          rawStartUs: 0,
          rawDurationUs: 400000,
          rawNormalizedY: uForMidi(60),
          initialEstimatedMidi: 60,
        ),
        RawRecordedNote(
          id: 't2',
          rawStartUs: 500000,
          rawDurationUs: 400000,
          rawNormalizedY: uForMidi(60),
          initialEstimatedMidi: 60,
        ),
        RawRecordedNote(
          id: 't3',
          rawStartUs: 1000000,
          rawDurationUs: 400000,
          rawNormalizedY: uForMidi(65),
          initialEstimatedMidi: 65,
        ),
        RawRecordedNote(
          id: 't4',
          rawStartUs: 1650000,
          rawDurationUs: 200000,
          rawNormalizedY: uForMidi(69),
          initialEstimatedMidi: 69,
        ),
      ],
    );
    return SketchProject(
      id: 'tutorial_twinkle',
      title: _strings.tutorialDemoTitle,
      createdAtMs: 1,
      updatedAtMs: 1,
      originalTake: take,
      notes: const <EditableNote>[_rawN1, _rawN2, _rawN3F4, _rawN4A4],
      gridUs: 100000,
    );
  }

  @override
  void dispose() {
    _runGen++;
    _cancelPendingPause();
    _spotlightAnimCtrl.dispose();
    unawaited(widget.bridge.hardStop());
    final dir = _tempDir;
    _tempDir = null;
    if (dir != null) {
      try {
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
    super.dispose();
  }

  void _cancelPendingPause() {
    _demoTimer?.cancel();
    _demoTimer = null;
    final c = _demoCompleter;
    _demoCompleter = null;
    if (c != null && !c.isCompleted) {
      c.complete(false);
    }
  }

  RecordingPageState? get _currentRecordingState =>
      _stageElementOfType<RecordingPageState>(
        preferredKey: ValueKey<String>('tut_stage_rec_$_recordingResetSeq'),
      );

  EditorPageState? get _currentEditorState =>
      _stageElementOfType<EditorPageState>(
        preferredKey: const ValueKey<String>('tut_stage_editor'),
      );

  Future<void> _skipOrComplete() async {
    if (_exiting) return;
    _exiting = true;
    _runGen++;
    _cancelPendingPause();
    _currentEditorState?.tutorialPausePlayback();
    unawaited(widget.bridge.hardStop());
    try {
      final latest = await widget.realStore.loadPreferences();
      await widget.realStore.savePreferences(
        latest.copyWith(
          tutorialCompleted: true,
          tutorialRevision: kCurrentTutorialRevision,
        ),
      );
    } catch (_) {
      // Best-effort completion flag save; never trap user inside tutorial.
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _goToStep(int index) async {
    final target = index.clamp(0, _steps.length - 1);
    if (_tempStore == null && target > 0) {
      await _initTempStore();
      if (!mounted) return;
    }

    _runGen++;
    _cancelPendingPause();
    final gen = _runGen;
    _currentEditorState?.tutorialPausePlayback();
    unawaited(widget.bridge.hardStop());

    setState(() {
      if (target == 5 && _stepIndex != 4) {
        _recordingResetSeq++;
      }
      _stepIndex = target;
      _cardCollapsed = false;
      _cursorPos = null;
      _cursorPressing = false;
      _cursorBadge = null;
      _cursorMoveDuration = const Duration(milliseconds: 440);
    });

    await _runStepEntry(target, gen);
  }

  Future<void> _replayCurrentDemo() async {
    _runGen++;
    _cancelPendingPause();
    final gen = _runGen;
    _currentEditorState?.tutorialPausePlayback();
    unawaited(widget.bridge.hardStop());
    setState(() {
      if (_stepIndex == 5) {
        _recordingResetSeq++;
      }
      _cursorPos = null;
      _cursorPressing = false;
      _cursorBadge = null;
      _cursorMoveDuration = const Duration(milliseconds: 440);
    });
    await _runStepEntry(_stepIndex, gen);
  }

  Future<bool> _pauseMs(int ms, int gen) {
    _cancelPendingPause();
    if (!mounted || gen != _runGen || _exiting) {
      return Future<bool>.value(false);
    }
    final completer = Completer<bool>();
    _demoCompleter = completer;
    _demoTimer = Timer(Duration(milliseconds: ms), () {
      _demoTimer = null;
      if (_demoCompleter == completer) {
        _demoCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.complete(mounted && gen == _runGen && !_exiting);
      }
    });
    return completer.future;
  }

  Future<void> _runStepEntry(int step, int gen) async {
    // Allow AnimatedSwitcher & stage layout to settle at least one frame.
    if (!await _pauseMs(80, gen)) return;

    final spec = _steps[step];
    if (spec.stage == _TutorialStageKind.editor) {
      _applyDeterministicEditorState(step);
      if (!await _pauseMs(60, gen)) return;
      if (step >= 6 && step <= 9) {
        _stageElementOfType<PianoRollViewState>()?.tutorialEnsureTopClearance(
          highestNoteMidi: 69,
          minClearanceRows: 4.5,
        );
        if (!await _pauseMs(40, gen)) return;
      }
    }

    if (spec.scrollTargetKey != null) {
      final scrollEl = _findStageElementByKey(spec.scrollTargetKey!);
      if (scrollEl != null) {
        unawaited(
          Scrollable.ensureVisible(
            scrollEl,
            alignment: spec.scrollAlignment,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          ),
        );
        if (!await _pauseMs(240, gen)) return;
      }
    }

    _refreshSpotlight(spec.targetKeys);

    switch (step) {
      case 5:
        await _animateRecordingTwinkle(gen);
      case 6:
        await _animateEditorSelectF4(gen);
      case 7:
        await _animateEditorDoubleTapSlider(gen);
      case 8:
        await _animateEditorKeyboardMoveResize(gen);
      case 10:
        await _animateEditorPlayback(gen);
      default:
        break;
    }
  }

  void _applyDeterministicEditorState(int step) {
    final ed = _currentEditorState;
    if (ed == null) return;
    switch (step) {
      case 6:
        ed.tutorialPrepareStepNotes(const <EditableNote>[
          _rawN1,
          _rawN2,
          _rawN3F4,
          _rawN4A4,
        ]);
      case 7:
        ed.tutorialPrepareStepNotes(const <EditableNote>[
          _rawN1,
          _rawN2,
          _rawN3F4,
          _rawN4A4,
        ], selectedNoteId: 'tut_n3');
      case 8:
        ed.tutorialPrepareStepNotes(const <EditableNote>[
          _rawN1,
          _rawN2,
          _calN3G4,
          _rawN4A4,
        ]);
      case 9:
        ed.tutorialPrepareStepNotes(const <EditableNote>[
          _rawN1,
          _rawN2,
          _calN3G4,
          _calN4G4,
        ], selectedNoteId: 'tut_n1');
      case 10:
      case 11:
        ed.tutorialPrepareStepNotes(const <EditableNote>[
          _rawN1,
          _rawN2,
          _calN3G4,
          _calN4G4,
        ]);
    }
  }

  void _refreshSpotlight(List<String> keys) {
    final rects = <Rect>[];
    for (final k in keys) {
      final r = _rectInRootForKey(k);
      if (r == null) continue;
      final mergeIdx = rects.indexWhere(
        (existing) => existing.inflate(16).overlaps(r.inflate(16)),
      );
      if (mergeIdx >= 0) {
        rects[mergeIdx] = rects[mergeIdx].expandToInclude(r);
      } else {
        rects.add(r);
      }
    }
    if (!mounted) return;
    setState(() {
      _prevSpotlightRects = _spotlightRects.isEmpty ? rects : _spotlightRects;
      _spotlightRects = List<Rect>.unmodifiable(rects);
    });
    _spotlightAnimCtrl
      ..reset()
      ..forward();
  }

  Element? _findStageElementByKey(String keyValue) {
    final rootCtx = _stageKey.currentContext;
    if (rootCtx == null) return null;
    Element? found;
    final target = ValueKey<String>(keyValue);
    void visit(Element el) {
      if (found != null) return;
      if (el.widget.key == target) {
        found = el;
        return;
      }
      el.visitChildren(visit);
    }

    rootCtx.visitChildElements(visit);
    return found;
  }

  Rect? _rectInRootForKey(String keyValue) {
    final el = _findStageElementByKey(keyValue);
    final rootBox = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    final ro = el?.findRenderObject();
    if (rootBox == null || ro is! RenderBox || !ro.hasSize) return null;
    final topLeft = ro.localToGlobal(Offset.zero, ancestor: rootBox);
    return topLeft & ro.size;
  }

  Offset? _noteOffsetInRoot(EditableNote note, {bool tail = false}) {
    final rollEl = _findStageElementByKey('piano_roll_listener');
    final rollState = _stageElementOfType<PianoRollViewState>();
    final rootBox = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    final rollBox = rollEl?.findRenderObject() as RenderBox?;
    if (rollState == null ||
        rootBox == null ||
        rollBox == null ||
        !rollBox.hasSize) {
      return null;
    }
    final local = tail
        ? rollState.noteTailInRoll(note)
        : rollState.noteCenterInRoll(note);
    return rollBox.localToGlobal(local, ancestor: rootBox);
  }

  T? _stageElementOfType<T extends State<StatefulWidget>>({Key? preferredKey}) {
    final rootCtx = _stageKey.currentContext;
    if (rootCtx == null) return null;
    T? fallback;
    T? exact;
    void visit(Element el) {
      if (exact != null) return;
      if (el is StatefulElement && el.state is T) {
        final state = el.state as T;
        if (preferredKey == null || el.widget.key == preferredKey) {
          exact = state;
          return;
        }
        fallback = state;
      }
      el.visitChildren(visit);
    }

    rootCtx.visitChildElements(visit);
    return exact ?? fallback;
  }

  Future<void> _animateRecordingTwinkle(int gen) async {
    final padRect = _rectInRootForKey('recording_touch_pad');
    final recState = _currentRecordingState;
    if (padRect == null || recState == null) return;

    if (!await _pauseMs(320, gen)) return;

    final s = _strings;
    final demoNotes = <({int midi, int holdMs, int gapMs, String badge})>[
      (midi: 60, holdMs: 420, gapMs: 300, badge: s.tutorialRecBadge(1, 'C4')),
      (midi: 60, holdMs: 420, gapMs: 300, badge: s.tutorialRecBadge(2, 'C4')),
      (midi: 65, holdMs: 420, gapMs: 320, badge: s.tutorialRecBadge(3, 'F4')),
      (midi: 69, holdMs: 240, gapMs: 260, badge: s.tutorialRecBadge(4, 'A4')),
    ];

    for (var i = 0; i < demoNotes.length; i++) {
      final item = demoNotes[i];
      final u = (0.5 + (item.midi - 60.0) / 24.0).clamp(0.08, 0.92);
      final localX = padRect.width * (0.24 + i * 0.17);
      final localY = padRect.height * (1.0 - u);
      final rootPos = Offset(padRect.left + localX, padRect.top + localY);

      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 420);
        _cursorPos = rootPos;
        _cursorPressing = false;
        _cursorBadge = item.badge;
      });
      if (!await _pauseMs(440, gen)) return;

      setState(() => _cursorPressing = true);
      recState.tutorialPointerDown(
        pointer: 100 + i,
        localPos: Offset(localX, localY),
        areaSize: padRect.size,
      );
      if (!await _pauseMs(item.holdMs, gen)) return;

      recState.tutorialPointerUp(
        pointer: 100 + i,
        localPos: Offset(localX, localY),
      );
      setState(() => _cursorPressing = false);
      if (!await _pauseMs(item.gapMs, gen)) return;
    }

    if (mounted && gen == _runGen) {
      setState(() {
        _cursorBadge = s.tutorialRecDoneBadge;
      });
    }
  }

  Future<void> _animateEditorSelectF4(int gen) async {
    final ed = _currentEditorState;
    if (ed == null) return;
    final pos = _noteOffsetInRoot(_rawN3F4);
    if (pos == null) return;

    if (!await _pauseMs(320, gen)) return;
    final s = _strings;

    setState(() {
      _cursorMoveDuration = const Duration(milliseconds: 360);
      _cursorPos = pos + const Offset(34, 34);
      _cursorPressing = false;
      _cursorBadge = s.tutorialPrepSelectF4;
    });
    if (!await _pauseMs(420, gen)) return;

    setState(() {
      _cursorMoveDuration = const Duration(milliseconds: 450);
      _cursorPos = pos;
      _cursorBadge = s.tutorialTapSelectAudition;
    });
    if (!await _pauseMs(460, gen)) return;

    setState(() => _cursorPressing = true);
    ed.tutorialSelectNote('tut_n3', audition: true);
    if (!await _pauseMs(360, gen)) return;
    setState(() {
      _cursorPressing = false;
      _cursorBadge = s.tutorialSelectedF4;
    });
  }

  Future<void> _animateEditorDoubleTapSlider(int gen) async {
    final ed = _currentEditorState;
    if (ed == null) return;
    if (!await _pauseMs(320, gen)) return;
    final s = _strings;

    final notePos = _noteOffsetInRoot(_rawN3F4);
    if (notePos != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 420);
        _cursorPos = notePos;
        _cursorPressing = false;
        _cursorBadge = s.tutorialPrepDoubleTapF4;
      });
      if (!await _pauseMs(440, gen)) return;

      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialDoubleTapStep(1);
      });
      if (!await _pauseMs(180, gen)) return;
      setState(() => _cursorPressing = false);
      if (!await _pauseMs(150, gen)) return;
      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialDoubleTapStep(2);
      });
      if (!await _pauseMs(180, gen)) return;
      setState(() => _cursorPressing = false);
      if (!await _pauseMs(140, gen)) return;
    }

    ed.tutorialOpenPitchSlider('tut_n3');
    if (!await _pauseMs(220, gen)) return;

    final trackRect = _rectInRootForKey('pitch_slider_vertical_track');
    if (trackRect != null) {
      _refreshSpotlight(const <String>[
        'piano_roll_canvas',
        'pitch_slider_vertical_track',
      ]);
      setState(() {
        _cursorBadge = s.tutorialSliderOpened;
      });
      if (!await _pauseMs(650, gen)) return;

      final slideX = trackRect.right - 29.0;
      const startYRatio =
          1.0 - (65 - kPianoMinMidi) / (kPianoMaxMidi - kPianoMinMidi);
      const midYRatio =
          1.0 - (66 - kPianoMinMidi) / (kPianoMaxMidi - kPianoMinMidi);
      const endYRatio =
          1.0 - (67 - kPianoMinMidi) / (kPianoMaxMidi - kPianoMinMidi);

      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 560);
        _cursorPos = Offset(
          slideX,
          trackRect.top + 18 + (trackRect.height - 36) * startYRatio,
        );
        _cursorPressing = false;
        _cursorBadge = s.tutorialMoveToSliderF4;
      });
      if (!await _pauseMs(600, gen)) return;

      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialHoldSliderF4;
      });
      if (!await _pauseMs(520, gen)) return;

      ed.tutorialUpdatePitchSlider('tut_n3', 66);
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 520);
        _cursorPos = Offset(
          slideX,
          trackRect.top + 18 + (trackRect.height - 36) * midYRatio,
        );
        _cursorBadge = s.tutorialGlideToFs4;
      });
      if (!await _pauseMs(700, gen)) return;

      ed.tutorialUpdatePitchSlider('tut_n3', 67);
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 520);
        _cursorPos = Offset(
          slideX,
          trackRect.top + 18 + (trackRect.height - 36) * endYRatio,
        );
        _cursorBadge = s.tutorialGlideToG4;
      });
      if (!await _pauseMs(900, gen)) return;

      setState(() {
        _cursorPressing = false;
        _cursorBadge = s.tutorialReleaseSlider;
      });
      if (!await _pauseMs(380, gen)) return;
    } else {
      ed.tutorialUpdatePitchSlider('tut_n3', 67);
      if (!await _pauseMs(320, gen)) return;
    }

    ed.tutorialClosePitchSlider();
    setState(() {
      _cursorPressing = false;
      _cursorBadge = s.tutorialCalibratedG4;
    });
    _refreshSpotlight(const <String>['piano_roll_canvas']);
  }

  Future<void> _animateEditorKeyboardMoveResize(int gen) async {
    final ed = _currentEditorState;
    if (ed == null) return;
    if (!await _pauseMs(320, gen)) return;
    final s = _strings;

    final posN4 = _noteOffsetInRoot(_rawN4A4);
    if (posN4 != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 440);
        _cursorPos = posN4;
        _cursorPressing = false;
        _cursorBadge = s.tutorialSelectN4;
      });
      if (!await _pauseMs(460, gen)) return;
      setState(() => _cursorPressing = true);
      ed.tutorialSelectNote('tut_n4', audition: true);
      if (!await _pauseMs(360, gen)) return;
      setState(() => _cursorPressing = false);
      if (!await _pauseMs(420, gen)) return;
    } else {
      ed.tutorialSelectNote('tut_n4', audition: true);
      if (!await _pauseMs(320, gen)) return;
    }

    // Step 1: Move down smoothly to G4 on bottom keyboard and tap
    final keyG4Rect = _rectInRootForKey('piano_key_67');
    if (keyG4Rect != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 580);
        _cursorPos = keyG4Rect.center;
        _cursorPressing = false;
        _cursorBadge = s.tutorialMoveToKeyG4;
      });
      if (!await _pauseMs(620, gen)) return;
      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialTapKeyG4;
      });
    }
    widget.bridge.noteOn(502, 67);
    ed.controller.applyPitchChange('tut_n4', 67);
    if (!await _pauseMs(560, gen)) return;
    widget.bridge.noteOff(502);
    setState(() => _cursorPressing = false);
    if (!await _pauseMs(420, gen)) return;

    // Step 2: Smooth multi-step horizontal drag from 2.65s -> 2.50s
    const startNote = EditableNote(
      id: 'tut_n4',
      startUs: 2650000,
      durationUs: 200000,
      midi: 67,
    );
    final beforeDrag = _noteOffsetInRoot(startNote);
    if (beforeDrag != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 520);
        _cursorPos = beforeDrag;
        _cursorPressing = false;
        _cursorBadge = s.tutorialBackToNoteMove;
      });
      if (!await _pauseMs(540, gen)) return;
      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialDragTo25s;
      });
      if (!await _pauseMs(340, gen)) return;
    }
    for (final nextStartUs in const <int>[2600000, 2550000, 2500000]) {
      ed.controller.commitOrPreviewMove('tut_n4', nextStartUs);
      final pos = _noteOffsetInRoot(
        EditableNote(
          id: 'tut_n4',
          startUs: nextStartUs,
          durationUs: 200000,
          midi: 67,
        ),
      );
      if (pos != null) {
        setState(() {
          _cursorMoveDuration = const Duration(milliseconds: 280);
          _cursorPos = pos;
        });
      }
      if (!await _pauseMs(300, gen)) return;
    }
    setState(() => _cursorPressing = false);
    if (!await _pauseMs(420, gen)) return;

    // Step 3: Smooth multi-step tail handle resize from 0.20s -> 0.50s
    const movedG4 = EditableNote(
      id: 'tut_n4',
      startUs: 2500000,
      durationUs: 200000,
      midi: 67,
    );
    final tailBefore = _noteOffsetInRoot(movedG4, tail: true);
    if (tailBefore != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 380);
        _cursorPos = tailBefore;
        _cursorPressing = false;
        _cursorBadge = s.tutorialMoveToTail;
      });
      if (!await _pauseMs(420, gen)) return;
      setState(() {
        _cursorPressing = true;
        _cursorBadge = s.tutorialDragTailTo05s;
      });
      if (!await _pauseMs(340, gen)) return;
    }
    for (final nextDurUs in const <int>[300000, 400000, 500000]) {
      ed.controller.commitOrPreviewResize('tut_n4', nextDurUs);
      final tailPos = _noteOffsetInRoot(
        EditableNote(
          id: 'tut_n4',
          startUs: 2500000,
          durationUs: nextDurUs,
          midi: 67,
        ),
        tail: true,
      );
      if (tailPos != null) {
        setState(() {
          _cursorMoveDuration = const Duration(milliseconds: 280);
          _cursorPos = tailPos;
        });
      }
      if (!await _pauseMs(300, gen)) return;
    }
    if (!await _pauseMs(360, gen)) return;
    setState(() {
      _cursorPressing = false;
      _cursorBadge = s.tutorialAllCalibrated;
    });
  }

  Future<void> _animateEditorPlayback(int gen) async {
    final ed = _currentEditorState;
    if (ed == null) return;
    if (!await _pauseMs(320, gen)) return;
    final s = _strings;
    final playRect = _rectInRootForKey('editor_restart_btn');
    if (playRect != null) {
      setState(() {
        _cursorMoveDuration = const Duration(milliseconds: 460);
        _cursorPos = playRect.center;
        _cursorPressing = false;
        _cursorBadge = s.tutorialTapRestartPlay;
      });
      if (!await _pauseMs(480, gen)) return;
      setState(() => _cursorPressing = true);
      if (!await _pauseMs(320, gen)) return;
      setState(() {
        _cursorPressing = false;
        _cursorBadge = s.tutorialPlayingResult;
      });
    }
    ed.tutorialPlayFromStart();
  }

  Widget _buildStageBody(BuildContext context, _TutorialStageKind stage) {
    final store = _tempStore;
    if (stage != _TutorialStageKind.welcome && store == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final stagePrefs = GlobalPreferences(
      language: _strings.language,
      languageSelected: true,
    );
    switch (stage) {
      case _TutorialStageKind.welcome:
        return _TutorialWelcomeStage(
          key: const ValueKey<String>('tut_stage_welcome'),
          strings: _strings,
        );
      case _TutorialStageKind.setup:
        return SetupPage(
          key: const ValueKey<String>('tut_stage_setup'),
          store: store!,
          bridge: widget.bridge,
          preferences: stagePrefs,
        );
      case _TutorialStageKind.recording:
        return RecordingPage(
          key: ValueKey<String>('tut_stage_rec_$_recordingResetSeq'),
          store: store!,
          bridge: widget.bridge,
          title: _strings.tutorialDemoTitle,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
        );
      case _TutorialStageKind.editor:
        return EditorPage(
          key: const ValueKey<String>('tut_stage_editor'),
          project: _twinkleProject,
          store: store!,
          bridge: widget.bridge,
          initialPreferences: stagePrefs,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = _steps[_stepIndex];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Widget stageWidget = _buildStageBody(context, spec.stage);

    final size = MediaQuery.sizeOf(context);
    final t = Curves.easeOutCubic.transform(_spotlightAnimCtrl.value);
    final interpRects = <Rect>[];
    for (var i = 0; i < _spotlightRects.length; i++) {
      final targetRect = _spotlightRects[i];
      final fromRect = _prevSpotlightRects.isEmpty
          ? targetRect
          : _prevSpotlightRects[math.min(i, _prevSpotlightRects.length - 1)];
      final lerped = Rect.lerp(fromRect, targetRect, t);
      if (lerped != null) {
        interpRects.add(lerped);
      }
    }

    final bool placeCardAtTop;
    switch (spec.cardPlacement) {
      case _CardPlacement.top:
        placeCardAtTop = true;
      case _CardPlacement.bottom:
        placeCardAtTop = false;
      case _CardPlacement.auto:
        placeCardAtTop =
            interpRects.isNotEmpty &&
            interpRects.first.center.dy > size.height * 0.50;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_skipOrComplete());
        }
      },
      child: Scaffold(
        body: Stack(
          key: _rootKey,
          children: <Widget>[
            Positioned.fill(
              child: IgnorePointer(
                ignoring: true,
                child: KeyedSubtree(
                  key: _stageKey,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: stageWidget,
                  ),
                ),
              ),
            ),
            if (spec.stage != _TutorialStageKind.welcome)
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: true,
                  child: CustomPaint(
                    painter: _SpotlightMaskPainter(
                      highlightRects: interpRects,
                      borderColor: scheme.primaryContainer,
                      pulse: _spotlightAnimCtrl.value,
                    ),
                  ),
                ),
              ),
            if (_cursorPos != null)
              AnimatedPositioned(
                duration: _cursorMoveDuration,
                curve: Curves.easeInOutCubic,
                left: _cursorPos!.dx - 110,
                top: _cursorPos!.dy - 20,
                width: 220,
                height: 40,
                child: IgnorePointer(
                  child: _VirtualFingerCursor(
                    pressing: _cursorPressing,
                    badge: _cursorBadge,
                    cursorPos: _cursorPos!,
                    screenSize: size,
                  ),
                ),
              ),
            SafeArea(
              child: Align(
                alignment: placeCardAtTop
                    ? Alignment.topCenter
                    : Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 440,
                      maxHeight: math.max(176.0, size.height * 0.42),
                    ),
                    child: _buildCoachCard(context, spec, theme, scheme),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoachCard(
    BuildContext context,
    _TutorialStepSpec spec,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final s = _strings;
    final isFirst = _stepIndex == 0;
    final isLast = _stepIndex == _totalSteps - 1;

    return Card(
      key: const ValueKey<String>('tutorial_coach_card'),
      elevation: 10,
      color: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_stepIndex + 1} / $_totalSteps',
                    key: const ValueKey<String>('tutorial_step_indicator'),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    spec.title,
                    key: const ValueKey<String>('tutorial_step_title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('tutorial_collapse_card_btn'),
                  tooltip: _cardCollapsed
                      ? s.tutorialExpandTooltip
                      : s.tutorialCollapseTooltip,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  iconSize: 20,
                  icon: Icon(
                    _cardCollapsed ? Icons.expand_more : Icons.expand_less,
                  ),
                  onPressed: () =>
                      setState(() => _cardCollapsed = !_cardCollapsed),
                ),
                if (!isLast)
                  TextButton(
                    key: const ValueKey<String>('tutorial_skip_btn'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 30),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _skipOrComplete,
                    child: Text(s.tutorialSkipBtn),
                  ),
              ],
            ),
            if (!_cardCollapsed) ...<Widget>[
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    spec.body,
                    key: const ValueKey<String>('tutorial_step_body'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13.5,
                      height: 1.38,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                if (spec.hasAnimatedDemo)
                  TextButton.icon(
                    key: const ValueKey<String>('tutorial_replay_demo_btn'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_replayCurrentDemo()),
                    icon: const Icon(Icons.replay, size: 16),
                    label: Text(s.tutorialReplayBtn),
                  ),
                const Spacer(),
                if (!isFirst && !isLast) ...<Widget>[
                  OutlinedButton(
                    key: const ValueKey<String>('tutorial_prev_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_goToStep(_stepIndex - 1)),
                    child: Text(s.tutorialPrevBtn),
                  ),
                  const SizedBox(width: 6),
                ],
                if (isLast) ...<Widget>[
                  OutlinedButton.icon(
                    key: const ValueKey<String>('tutorial_replay_btn'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_goToStep(0)),
                    icon: const Icon(Icons.restart_alt, size: 16),
                    label: Text(s.tutorialWatchAgainBtn),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    key: const ValueKey<String>('tutorial_finish_btn'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _skipOrComplete,
                    icon: const Icon(Icons.check, size: 16),
                    label: Text(s.tutorialFinishBtn),
                  ),
                ] else
                  FilledButton(
                    key: const ValueKey<String>('tutorial_next_btn'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => unawaited(_goToStep(_stepIndex + 1)),
                    child: Text(
                      isFirst ? s.tutorialStartBtn : s.tutorialNextBtn,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TutorialWelcomeStage extends StatelessWidget {
  const _TutorialWelcomeStage({super.key, required this.strings});

  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cards = strings.tutorialWelcomeCards;
    final items = <({IconData icon, String title, String desc})>[
      (
        icon: Icons.touch_app_outlined,
        title: cards[0].title,
        desc: cards[0].desc,
      ),
      (icon: Icons.tune, title: cards[1].title, desc: cards[1].desc),
      (icon: Icons.ios_share, title: cards[2].title, desc: cards[2].desc),
    ];

    return Container(
      color: scheme.surface,
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 220),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(
                        Icons.music_note,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            strings.tutorialWelcomeHeader,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            strings.tutorialWelcomeSubheader,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card.filled(
                      color: scheme.surfaceContainerLow,
                      child: ListTile(
                        leading: Icon(item.icon, color: scheme.primary),
                        title: Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(item.desc),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SpotlightMaskPainter extends CustomPainter {
  const _SpotlightMaskPainter({
    required this.highlightRects,
    required this.borderColor,
    required this.pulse,
  });

  final List<Rect> highlightRects;
  final Color borderColor;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    var mask = Path()..addRect(Offset.zero & size);
    if (highlightRects.isEmpty) {
      canvas.drawPath(mask, Paint()..color = const Color(0x99000000));
      return;
    }

    final holeRRects = <RRect>[];
    for (final rect in highlightRects) {
      final inflated = rect.inflate(5);
      final holeRRect = RRect.fromRectAndRadius(
        inflated,
        const Radius.circular(14),
      );
      holeRRects.add(holeRRect);
      mask = Path.combine(
        PathOperation.difference,
        mask,
        Path()..addRRect(holeRRect),
      );
    }
    canvas.drawPath(mask, Paint()..color = const Color(0xAD000000));

    final glowAlpha = (0.35 + 0.45 * math.sin(pulse * math.pi)).clamp(0.0, 1.0);
    for (final holeRRect in holeRRects) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          holeRRect.outerRect.inflate(3),
          const Radius.circular(17),
        ),
        Paint()
          ..color = borderColor.withValues(alpha: glowAlpha * 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0,
      );
      canvas.drawRRect(
        holeRRect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightMaskPainter oldDelegate) {
    if (oldDelegate.borderColor != borderColor ||
        oldDelegate.pulse != pulse ||
        oldDelegate.highlightRects.length != highlightRects.length) {
      return true;
    }
    for (var i = 0; i < highlightRects.length; i++) {
      if (oldDelegate.highlightRects[i] != highlightRects[i]) return true;
    }
    return false;
  }
}

class _VirtualFingerCursor extends StatelessWidget {
  const _VirtualFingerCursor({
    required this.pressing,
    this.badge,
    required this.cursorPos,
    required this.screenSize,
  });

  final bool pressing;
  final String? badge;
  final Offset cursorPos;
  final Size screenSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final double rightSpace = screenSize.width - cursorPos.dx;
    final double leftSpace = cursorPos.dx;
    final bool nearRight = rightSpace < 118.0;
    final bool nearLeft = !nearRight && leftSpace < 118.0;
    final bool nearBottom = cursorPos.dy > screenSize.height - 84.0;

    final Alignment badgeAlign;
    final EdgeInsets badgeMargin;
    if (nearRight) {
      badgeAlign = Alignment.centerRight;
      badgeMargin = EdgeInsets.only(right: math.max(0.0, 118.0 - rightSpace));
    } else if (nearLeft) {
      badgeAlign = Alignment.centerLeft;
      badgeMargin = EdgeInsets.only(left: math.max(0.0, 118.0 - leftSpace));
    } else {
      badgeAlign = Alignment.center;
      badgeMargin = EdgeInsets.zero;
    }

    Widget? badgeWidget;
    if (badge != null) {
      badgeWidget = Align(
        alignment: badgeAlign,
        child: Padding(
          padding: badgeMargin,
          child: Material(
            elevation: 4,
            color: scheme.inverseSurface,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Text(
                badge!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: scheme.onInverseSurface,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 220,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: pressing
                    ? scheme.primary.withValues(alpha: 0.36)
                    : scheme.primary.withValues(alpha: 0.18),
                border: Border.all(
                  color: pressing ? scheme.onPrimary : scheme.primary,
                  width: pressing ? 2.5 : 1.8,
                ),
              ),
              child: Center(
                child: Container(
                  width: pressing ? 14 : 18,
                  height: pressing ? 14 : 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
          ),
          if (badgeWidget != null)
            Positioned(
              left: 0,
              right: 0,
              top: nearBottom ? null : 44,
              bottom: nearBottom ? 44 : null,
              child: badgeWidget,
            ),
        ],
      ),
    );
  }
}
