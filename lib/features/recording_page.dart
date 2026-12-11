import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/metronome.dart';
import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../core/platform_bridge.dart';
import '../core/recorder.dart';
import '../core/store.dart';
import '../ui/app_language_scope.dart';
import '../ui/top_bar_scaffold.dart';
import 'editor_page.dart';

@visibleForTesting
class TouchRippleLine {
  TouchRippleLine({
    required this.id,
    required this.y,
    required this.originX,
    required this.startTimeSec,
    required this.isOutOfRange,
  });

  final int id;
  final double y;
  final double originX;
  final double startTimeSec;
  final bool isOutOfRange;

  double? releaseTimeSec;
  double? retractOriginX;

  List<({double startX, double endX})> segmentsAt({
    required double nowSec,
    required double width,
    required double extendSpeed,
    required double retractSpeed,
  }) {
    final elapsedExt = math.max(0.0, nowSec - startTimeSec);
    final extDist = elapsedExt * extendSpeed;
    final spanL = (originX - extDist).clamp(0.0, width);
    final spanR = (originX + extDist).clamp(0.0, width);

    if (releaseTimeSec == null) {
      if (spanR <= spanL) return const <({double startX, double endX})>[];
      return <({double startX, double endX})>[(startX: spanL, endX: spanR)];
    }

    final elapsedRet = math.max(0.0, nowSec - releaseTimeSec!);
    final retDist = elapsedRet * retractSpeed;
    final rx = (retractOriginX ?? originX).clamp(0.0, width);
    final gapL = rx - retDist;
    final gapR = rx + retDist;

    final out = <({double startX, double endX})>[];
    if (spanL < gapL && spanR > spanL) {
      final segR = math.min(spanR, gapL);
      if (segR > spanL + 0.25) {
        out.add((startX: spanL, endX: segR));
      }
    }
    if (spanR > gapR && spanR > spanL) {
      final segL = math.max(spanL, gapR);
      if (spanR > segL + 0.25) {
        out.add((startX: segL, endX: spanR));
      }
    }
    return out;
  }

  bool isCompletelyGone({
    required double nowSec,
    required double width,
    required double extendSpeed,
    required double retractSpeed,
  }) {
    if (releaseTimeSec == null) return false;
    final rx = (retractOriginX ?? originX).clamp(0.0, width);
    final elapsedRet = math.max(0.0, nowSec - releaseTimeSec!);
    final retDist = elapsedRet * retractSpeed;
    return rx - retDist <= 0.0 && rx + retDist >= width;
  }
}

class RecordingPage extends StatefulWidget {
  const RecordingPage({
    super.key,
    required this.store,
    required this.bridge,
    required this.title,
    required this.octaves,
    required this.touchMode,
    required this.liveMonitorEnabled,
    this.includeBlackKeys = true,
    this.initialBaseMidi,
    this.touchLineExtendSpeed = 1200.0,
    this.touchLineRetractSpeed = 1200.0,
    this.initialMetronomeBpm = 120,
    this.initialMetronomePattern = MetronomePattern.fourFour,
    this.initialMetronomeVolume = 0.75,
    this.returnTakeOnFinish = false,
    this.continuationInsertUs,
    this.clock,
    this.metronomeClock,
  });

  final SketchStore store;
  final MelodyPlatformBridge bridge;
  final String title;
  final double octaves;
  final TouchMode touchMode;
  final bool liveMonitorEnabled;
  final bool includeBlackKeys;
  final int? initialBaseMidi;
  final double touchLineExtendSpeed;
  final double touchLineRetractSpeed;
  final int initialMetronomeBpm;
  final MetronomePattern initialMetronomePattern;
  final double initialMetronomeVolume;
  final bool returnTakeOnFinish;
  final int? continuationInsertUs;
  final MonotonicClock? clock;
  final MonotonicClock? metronomeClock;

  @override
  State<RecordingPage> createState() => RecordingPageState();
}

class RecordingPageState extends State<RecordingPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final MelodyRecorder _recorder;
  late final MetronomeController _metronome;
  StreamSubscription<void>? _focusSub;
  Timer? _uiTimer;
  bool _savingFinish = false;
  bool _resumeMetronomeOnResume = false;

  late final Ticker _lineTicker;
  Duration _lastTickerElapsed = Duration.zero;
  double _animNowSec = 0.0;
  double _lastPadWidth = 360.0;
  int _lineSeq = 0;
  final List<TouchRippleLine> _touchLines = <TouchRippleLine>[];
  TouchRippleLine? _activeLine;

  @visibleForTesting
  List<TouchRippleLine> get debugTouchLines =>
      List<TouchRippleLine>.unmodifiable(_touchLines);

  @visibleForTesting
  double get debugAnimNowSec => _animNowSec;

  @visibleForTesting
  bool get debugShowsTopHint => true;

  @visibleForTesting
  MetronomeController get debugMetronome => _metronome;

  @visibleForTesting
  bool get debugShowsStartPrompt => !_recorder.hasStarted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = 'proj_$nowMs';
    _recorder = MelodyRecorder(
      projectId: id,
      title: widget.title,
      createdAtMs: nowMs,
      centerMidi: kDefaultCenterMidi,
      octaves: widget.octaves,
      touchMode: widget.touchMode,
      liveMonitorEnabled: widget.liveMonitorEnabled,
      includeBlackKeys: widget.includeBlackKeys,
      bridge: widget.bridge,
      initialBaseMidi: widget.initialBaseMidi,
      clock: widget.clock,
      onCheckpoint: widget.returnTakeOnFinish
          ? null
          : (snapshot) => widget.store.saveProject(snapshot),
    );
    _metronome = MetronomeController(
      bridge: widget.bridge,
      initialBpm: widget.initialMetronomeBpm,
      initialPattern: widget.initialMetronomePattern,
      initialVolume: widget.initialMetronomeVolume,
      clock: widget.metronomeClock ?? widget.clock,
    )..addListener(_onMetronomeChanged);
    _lineTicker = createTicker(_onLineTick);
    unawaited(widget.bridge.setKeepScreenOn(true));
    _focusSub = widget.bridge.onAudioFocusLost.listen((_) {
      if (!mounted) return;
      _metronome.stop();
      _resumeMetronomeOnResume = false;
      if (_recorder.phase == RecorderPhase.recording) {
        _pauseRecording();
      }
    });
    _uiTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (mounted && _recorder.phase == RecorderPhase.recording) {
        setState(() {});
      }
    });
  }

  void _onMetronomeChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _toggleMetronome() {
    _resumeMetronomeOnResume = false;
    _metronome.toggle();
  }

  Future<void> _persistMetronomePrefs() async {
    try {
      final loaded = await widget.store.loadPreferences();
      await widget.store.savePreferences(
        loaded.copyWith(
          metronomeBpm: _metronome.bpm,
          metronomePattern: _metronome.pattern,
          metronomeVolume: _metronome.volume,
        ),
      );
    } catch (_) {
      // Ignore best-effort preference persistence failure in transient test dirs.
    }
  }

  void tutorialPointerDown({
    required int pointer,
    required Offset localPos,
    required Size areaSize,
  }) {
    _handlePadPointerDown(
      pointer: pointer,
      localPos: localPos,
      areaW: math.max(1.0, areaSize.width),
      areaH: math.max(1.0, areaSize.height),
    );
  }

  void tutorialPointerUp({required int pointer, required Offset localPos}) {
    _handlePadPointerUp(pointer: pointer, localX: localPos.dx);
  }

  void _handlePadPointerDown({
    required int pointer,
    required Offset localPos,
    required double areaW,
    required double areaH,
    Duration? pointerTimeStamp,
  }) {
    _lastPadWidth = areaW;
    final prevActive = _recorder.hasActivePointer;
    _recorder.onPointerDown(
      pointer: pointer,
      localY: localPos.dy,
      areaHeight: areaH,
      pointerTimeStamp: pointerTimeStamp,
    );
    if (!prevActive &&
        _recorder.hasActivePointer &&
        _recorder.currentLiveMidi != null) {
      final line = TouchRippleLine(
        id: ++_lineSeq,
        y: localPos.dy.clamp(0.0, areaH),
        originX: localPos.dx.clamp(0.0, areaW),
        startTimeSec: _animNowSec,
        isOutOfRange: isOutOfPianoRange(_recorder.currentLiveMidi!),
      );
      _activeLine = line;
      _touchLines.add(line);
      _ensureLineTickerRunning();
    }
    if (mounted) setState(() {});
  }

  void _handlePadPointerUp({
    required int pointer,
    required double localX,
    Duration? pointerTimeStamp,
  }) {
    final wasActive = _recorder.hasActivePointer;
    _recorder.onPointerUp(pointer: pointer, pointerTimeStamp: pointerTimeStamp);
    if (wasActive && !_recorder.hasActivePointer) {
      _releaseActiveLine(retractX: localX);
    }
    if (mounted) setState(() {});
  }

  void _ensureLineTickerRunning() {
    if (!_lineTicker.isActive) {
      _lastTickerElapsed = Duration.zero;
      _lineTicker.start();
    }
  }

  void _onLineTick(Duration elapsed) {
    final dt = _lastTickerElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastTickerElapsed).inMicroseconds / 1000000.0;
    _lastTickerElapsed = elapsed;
    if (dt <= 0) return;

    _animNowSec += dt;
    _touchLines.removeWhere(
      (line) => line.isCompletelyGone(
        nowSec: _animNowSec,
        width: _lastPadWidth,
        extendSpeed: widget.touchLineExtendSpeed,
        retractSpeed: widget.touchLineRetractSpeed,
      ),
    );

    if (_touchLines.isEmpty) {
      _lineTicker.stop();
    }
    if (mounted) {
      setState(() {});
    }
  }

  void _releaseActiveLine({double? retractX}) {
    final line = _activeLine;
    if (line == null) return;
    _activeLine = null;
    if (line.releaseTimeSec != null) return;
    line.releaseTimeSec = _animNowSec;
    line.retractOriginX = (widget.touchMode == TouchMode.fixed)
        ? line.originX
        : (retractX ?? line.originX).clamp(0.0, _lastPadWidth);
    _ensureLineTickerRunning();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(widget.bridge.setKeepScreenOn(false));
      _pauseRecording();
    } else if (state == AppLifecycleState.resumed &&
        _recorder.phase != RecorderPhase.paused &&
        _recorder.phase != RecorderPhase.finished) {
      unawaited(widget.bridge.setKeepScreenOn(true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lineTicker.dispose();
    _uiTimer?.cancel();
    _focusSub?.cancel();
    _metronome.removeListener(_onMetronomeChanged);
    _metronome.stop();
    _metronome.dispose();
    unawaited(widget.bridge.setKeepScreenOn(false));
    _recorder.dispose();
    super.dispose();
  }

  void _pauseRecording() {
    _resumeMetronomeOnResume = _metronome.isRunning;
    _metronome.stop();
    _recorder.pause();
    _releaseActiveLine();
    unawaited(widget.bridge.setKeepScreenOn(false));
    if (mounted) setState(() {});
  }

  void _resumeRecording() {
    _recorder.resume();
    if (_resumeMetronomeOnResume) {
      _resumeMetronomeOnResume = false;
      _metronome.start();
    }
    unawaited(widget.bridge.setKeepScreenOn(true));
    if (mounted) setState(() {});
  }

  Future<void> _finishRecording() async {
    if (_savingFinish) return;
    _savingFinish = true;
    _resumeMetronomeOnResume = false;
    _metronome.stop();
    _releaseActiveLine();
    final project = _recorder.finish();
    await widget.bridge.setKeepScreenOn(false);
    if (widget.returnTakeOnFinish) {
      if (!mounted) return;
      Navigator.of(context).pop<OriginalTake>(project.originalTake);
      return;
    }
    await widget.store.saveProject(project);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => EditorPage(
          project: project,
          store: widget.store,
          bridge: widget.bridge,
        ),
      ),
    );
  }

  Future<bool> _confirmDiscardIfStarted() async {
    if (_recorder.noteCount == 0 && _recorder.phase == RecorderPhase.standby) {
      _metronome.stop();
      return true;
    }
    _pauseRecording();
    final s = AppLanguageScope.stringsOf(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.returnTakeOnFinish ? s.discardContTitle : s.exitRecordingTitle,
        ),
        content: Text(
          widget.returnTakeOnFinish
              ? s.discardContContent
              : s.exitRecordingContent,
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.continueRecordingBtn),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.exitBtn),
          ),
        ],
      ),
    );
    if (confirm == true) {
      _metronome.stop();
    }
    return confirm == true;
  }

  Future<void> _openMetronomeSheet() async {
    final s = AppLanguageScope.stringsOf(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: _metronome,
          builder: (ctx, _) {
            final scheme = Theme.of(ctx).colorScheme;
            final theme = Theme.of(ctx);
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              s.metronomeSheetTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Switch(
                            key: const ValueKey<String>(
                              'metronome_sheet_switch',
                            ),
                            value: _metronome.isRunning,
                            onChanged: (on) {
                              _resumeMetronomeOnResume = false;
                              if (on) {
                                _metronome.start();
                              } else {
                                _metronome.stop();
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: List<Widget>.generate(
                          _metronome.pattern.beatsPerBar,
                          (i) {
                            final active =
                                _metronome.isRunning &&
                                _metronome.currentBeatIndex == i;
                            final isStrong = i == 0;
                            return Expanded(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 80),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                height: 34,
                                decoration: BoxDecoration(
                                  color: active
                                      ? (isStrong
                                            ? scheme.primary
                                            : scheme.secondary)
                                      : (isStrong
                                            ? scheme.primaryContainer
                                                  .withValues(alpha: 0.45)
                                            : scheme.surfaceContainerHighest),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isStrong
                                        ? scheme.primary
                                        : scheme.outlineVariant,
                                    width: isStrong ? 1.5 : 1.0,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  isStrong
                                      ? s.metronomeAccentLabel
                                      : '${i + 1}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: isStrong
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: active
                                        ? (isStrong
                                              ? scheme.onPrimary
                                              : scheme.onSecondary)
                                        : (isStrong
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(s.tempoBpmTitle, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          IconButton(
                            key: const ValueKey<String>(
                              'metronome_bpm_minus5_btn',
                            ),
                            tooltip: '-5 BPM',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _metronome.bpm > MetronomeController.minBpm
                                ? () {
                                    _metronome.setBpm(_metronome.bpm - 5);
                                    unawaited(_persistMetronomePrefs());
                                  }
                                : null,
                            icon: const Icon(Icons.fast_rewind),
                          ),
                          IconButton(
                            key: const ValueKey<String>(
                              'metronome_bpm_minus1_btn',
                            ),
                            tooltip: '-1 BPM',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _metronome.bpm > MetronomeController.minBpm
                                ? () {
                                    _metronome.setBpm(_metronome.bpm - 1);
                                    unawaited(_persistMetronomePrefs());
                                  }
                                : null,
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                '${_metronome.bpm} BPM',
                                key: const ValueKey<String>(
                                  'metronome_bpm_value_text',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey<String>(
                              'metronome_bpm_plus1_btn',
                            ),
                            tooltip: '+1 BPM',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _metronome.bpm < MetronomeController.maxBpm
                                ? () {
                                    _metronome.setBpm(_metronome.bpm + 1);
                                    unawaited(_persistMetronomePrefs());
                                  }
                                : null,
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                          IconButton(
                            key: const ValueKey<String>(
                              'metronome_bpm_plus5_btn',
                            ),
                            tooltip: '+5 BPM',
                            visualDensity: VisualDensity.compact,
                            onPressed:
                                _metronome.bpm < MetronomeController.maxBpm
                                ? () {
                                    _metronome.setBpm(_metronome.bpm + 5);
                                    unawaited(_persistMetronomePrefs());
                                  }
                                : null,
                            icon: const Icon(Icons.fast_forward),
                          ),
                        ],
                      ),
                      Slider(
                        key: const ValueKey<String>('metronome_bpm_slider'),
                        value: _metronome.bpm.toDouble(),
                        min: MetronomeController.minBpm.toDouble(),
                        max: MetronomeController.maxBpm.toDouble(),
                        divisions:
                            MetronomeController.maxBpm -
                            MetronomeController.minBpm,
                        label: '${_metronome.bpm} BPM',
                        onChanged: (v) {
                          _metronome.setBpm(v.round());
                          unawaited(_persistMetronomePrefs());
                        },
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final preset in const <int>[
                            60,
                            80,
                            100,
                            120,
                            140,
                            160,
                          ])
                            ActionChip(
                              label: Text('$preset'),
                              onPressed: () {
                                _metronome.setBpm(preset);
                                unawaited(_persistMetronomePrefs());
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: <Widget>[
                          Icon(
                            _metronome.volume <= 0.001
                                ? Icons.volume_off_outlined
                                : (_metronome.volume < 0.5
                                      ? Icons.volume_down_outlined
                                      : Icons.volume_up_outlined),
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              s.metronomeVolumeTitle,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            '${(_metronome.volume * 100).round()}%',
                            key: const ValueKey<String>(
                              'metronome_volume_value_text',
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        key: const ValueKey<String>('metronome_volume_slider'),
                        value: _metronome.volume,
                        min: 0.0,
                        max: 1.0,
                        divisions: 20,
                        label: '${(_metronome.volume * 100).round()}%',
                        onChanged: (v) {
                          final snapped = (v * 20).round() / 20.0;
                          _metronome.setVolume(snapped);
                          unawaited(_persistMetronomePrefs());
                        },
                      ),
                      const SizedBox(height: 12),
                      Text(
                        s.timeSignatureTitle,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final p in MetronomePattern.values)
                            ChoiceChip(
                              key: ValueKey<String>(
                                'metronome_pattern_${p.wire}',
                              ),
                              label: Text(p.label),
                              selected: _metronome.pattern == p,
                              onSelected: (_) {
                                _metronome.setPattern(p);
                                unawaited(_persistMetronomePrefs());
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        s.metronomeHelpNote,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatClock(int us) {
    final totalTenths = (us / 100000).floor();
    final tenths = totalTenths % 10;
    final totalSeconds = totalTenths ~/ 10;
    final secs = totalSeconds % 60;
    final mins = totalSeconds ~/ 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.$tenths';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final s = AppLanguageScope.stringsOf(context);
    final phase = _recorder.phase;
    final elapsedUs = _recorder.currentElapsedUs();

    final statusLabel = switch (phase) {
      RecorderPhase.standby => s.standbyLabel(
        isContinuation: widget.returnTakeOnFinish,
        continuationInsertUs: widget.continuationInsertUs ?? 0,
      ),
      RecorderPhase.recording => s.statusRecording,
      RecorderPhase.paused => s.statusPaused,
      RecorderPhase.finished => s.statusFinished,
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscardIfStarted() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: TopBarScaffold(
        title: Text(widget.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () async {
            if (await _confirmDiscardIfStarted() && context.mounted) {
              Navigator.of(context).pop();
            }
          },
        ),
        body: Column(
          children: <Widget>[
            Padding(
              key: const ValueKey<String>('recording_top_status_row'),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Container(
                            key: const ValueKey<String>('recording_phase_chip'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: phase == RecorderPhase.recording
                                  ? scheme.primaryContainer
                                  : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: phase == RecorderPhase.recording
                                    ? scheme.primary.withValues(alpha: 0.45)
                                    : scheme.outlineVariant,
                              ),
                            ),
                            child: Text(
                              statusLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: phase == RecorderPhase.recording
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatClock(elapsedUs),
                          key: const ValueKey<String>('recording_timer_text'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontSize: 17,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.noteCountBadge(_recorder.noteCount),
                    key: const ValueKey<String>('recording_note_count'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_recorder.currentLiveMidi != null) ...<Widget>[
                    const SizedBox(width: 6),
                    Container(
                      key: const ValueKey<String>('recording_live_pitch_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isOutOfPianoRange(_recorder.currentLiveMidi!)
                            ? scheme.errorContainer
                            : scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        isOutOfPianoRange(_recorder.currentLiveMidi!)
                            ? s.outOfRangeBadge
                            : midiToName(_recorder.currentLiveMidi!),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: isOutOfPianoRange(_recorder.currentLiveMidi!)
                              ? scheme.onErrorContainer
                              : scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              key: const ValueKey<String>('recording_metronome_bar'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: <Widget>[
                  FilterChip(
                    key: const ValueKey<String>('recording_metronome_toggle'),
                    showCheckmark: false,
                    visualDensity: const VisualDensity(
                      horizontal: -2,
                      vertical: -2,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    labelPadding: const EdgeInsets.only(left: 2, right: 4),
                    selected: _metronome.isRunning,
                    selectedColor: scheme.primary,
                    side: BorderSide(
                      color: _metronome.isRunning
                          ? scheme.primary
                          : scheme.outline,
                    ),
                    avatar: Icon(
                      _metronome.isRunning ? Icons.volume_up : Icons.av_timer,
                      size: 16,
                      color: _metronome.isRunning
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                    label: Text(
                      s.metronomeChipLabel,
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w600,
                        color: _metronome.isRunning
                            ? scheme.onPrimary
                            : scheme.onSurface,
                      ),
                    ),
                    onSelected: (_) => _toggleMetronome(),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ActionChip(
                        key: const ValueKey<String>(
                          'recording_metronome_config_btn',
                        ),
                        visualDensity: const VisualDensity(
                          horizontal: -2,
                          vertical: -2,
                        ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 4,
                        ),
                        labelPadding: const EdgeInsets.only(left: 2, right: 4),
                        avatar: const Icon(Icons.tune, size: 15),
                        label: Text(
                          '${_metronome.bpm} BPM · ${_metronome.pattern.label}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.0),
                        ),
                        onPressed: _openMetronomeSheet,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Row(
                    key: const ValueKey<String>('recording_metronome_beats'),
                    mainAxisSize: MainAxisSize.min,
                    children: List<Widget>.generate(
                      _metronome.pattern.beatsPerBar,
                      (i) {
                        final active =
                            _metronome.isRunning &&
                            _metronome.currentBeatIndex == i;
                        final isStrong = i == 0;
                        final double size = active
                            ? (isStrong ? 11.5 : 9.5)
                            : (isStrong ? 9.0 : 7.0);
                        final Color dotColor = active
                            ? (isStrong ? scheme.primary : scheme.secondary)
                            : (isStrong
                                  ? scheme.primary.withValues(alpha: 0.35)
                                  : scheme.outlineVariant);
                        return SizedBox(
                          width: 12,
                          height: 14,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 60),
                              width: size,
                              height: size,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dotColor,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                // Horizontal safety margin reduces accidental Android edge-back gesture triggers.
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final areaH = math.max(1.0, constraints.maxHeight);
                    final areaW = math.max(1.0, constraints.maxWidth);
                    _lastPadWidth = areaW;
                    return Listener(
                      key: const ValueKey<String>('recording_touch_pad'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        _handlePadPointerDown(
                          pointer: e.pointer,
                          localPos: e.localPosition,
                          areaW: areaW,
                          areaH: areaH,
                          pointerTimeStamp: e.timeStamp,
                        );
                      },
                      onPointerMove: (e) {
                        final prevMidi = _recorder.currentLiveMidi;
                        _recorder.onPointerMove(
                          pointer: e.pointer,
                          localY: e.localPosition.dy,
                          areaHeight: areaH,
                          pointerTimeStamp: e.timeStamp,
                        );
                        final nextMidi = _recorder.currentLiveMidi;
                        if (widget.touchMode == TouchMode.glide &&
                            _recorder.hasActivePointer &&
                            nextMidi != null &&
                            nextMidi != prevMidi) {
                          final curX = e.localPosition.dx.clamp(0.0, areaW);
                          final curY = e.localPosition.dy.clamp(0.0, areaH);
                          if (_activeLine != null &&
                              _activeLine!.releaseTimeSec == null) {
                            _activeLine!.releaseTimeSec = _animNowSec;
                            _activeLine!.retractOriginX = curX;
                          }
                          final nextLine = TouchRippleLine(
                            id: ++_lineSeq,
                            y: curY,
                            originX: curX,
                            startTimeSec: _animNowSec,
                            isOutOfRange: isOutOfPianoRange(nextMidi),
                          );
                          _activeLine = nextLine;
                          _touchLines.add(nextLine);
                          _ensureLineTickerRunning();
                        }
                        setState(() {});
                      },
                      onPointerUp: (e) {
                        _handlePadPointerUp(
                          pointer: e.pointer,
                          localX: e.localPosition.dx,
                          pointerTimeStamp: e.timeStamp,
                        );
                      },
                      onPointerCancel: (e) {
                        final wasActive = _recorder.hasActivePointer;
                        _recorder.onPointerCancel(
                          pointer: e.pointer,
                          pointerTimeStamp: e.timeStamp,
                        );
                        if (wasActive && !_recorder.hasActivePointer) {
                          _releaseActiveLine(retractX: e.localPosition.dx);
                        }
                        setState(() {});
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: CustomPaint(
                          size: Size(areaW, areaH),
                          painter: _TouchPadPainter(
                            scheme: scheme,
                            strings: s,
                            octaves: widget.octaves,
                            touchMode: widget.touchMode,
                            anchorMidi: _recorder.effectiveAnchorMidi,
                            anchorNormalizedY:
                                _recorder.effectiveAnchorNormalizedY,
                            hasCustomBase: widget.initialBaseMidi != null,
                            hasLockedBaseLine: _recorder.hasLockedBaseLine,
                            hasStarted: _recorder.hasStarted,
                            isPaused: phase == RecorderPhase.paused,
                            touchLines: _touchLines,
                            animNowSec: _animNowSec,
                            extendSpeed: widget.touchLineExtendSpeed,
                            retractSpeed: widget.touchLineRetractSpeed,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('recording_pause_resume_btn'),
                      onPressed: phase == RecorderPhase.paused
                          ? _resumeRecording
                          : (phase == RecorderPhase.recording
                                ? _pauseRecording
                                : null),
                      icon: Icon(
                        phase == RecorderPhase.paused
                            ? Icons.play_arrow
                            : Icons.pause,
                      ),
                      label: Text(
                        phase == RecorderPhase.paused
                            ? s.continueRecordingBtn
                            : s.pauseRecordingBtn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey<String>('recording_finish_btn'),
                      onPressed:
                          _recorder.noteCount > 0 ||
                              phase == RecorderPhase.recording ||
                              phase == RecorderPhase.paused
                          ? _finishRecording
                          : null,
                      icon: const Icon(Icons.check),
                      label: Text(
                        widget.returnTakeOnFinish
                            ? s.doneAndInsertBtn
                            : s.doneAndEditBtn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TouchPadPainter extends CustomPainter {
  _TouchPadPainter({
    required this.scheme,
    required this.strings,
    required this.octaves,
    required this.touchMode,
    required this.anchorMidi,
    required this.anchorNormalizedY,
    required this.hasCustomBase,
    required this.hasLockedBaseLine,
    required this.hasStarted,
    required this.isPaused,
    required this.touchLines,
    required this.animNowSec,
    required this.extendSpeed,
    required this.retractSpeed,
  });

  final ColorScheme scheme;
  final AppStrings strings;
  final double octaves;
  final TouchMode touchMode;
  final int anchorMidi;
  final double anchorNormalizedY;
  final bool hasCustomBase;
  final bool hasLockedBaseLine;
  final bool hasStarted;
  final bool isPaused;
  final List<TouchRippleLine> touchLines;
  final double animNowSec;
  final double extendSpeed;
  final double retractSpeed;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = scheme.surfaceContainerLow,
    );

    final rangeSemis = (octaves * 12).round();
    final guidePaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.45)
      ..strokeWidth = 1.0;
    final centerPaint = Paint()
      ..color = scheme.primary.withValues(alpha: 0.65)
      ..strokeWidth = 1.8;

    if (hasLockedBaseLine) {
      // Shade out-of-piano-range regions (>108.5 or <20.5) when visible on pad.
      final highStartCont = kPianoMaxMidi + 0.5;
      final highStartU =
          anchorNormalizedY + (highStartCont - anchorMidi) / rangeSemis;
      if (highStartU < 1.0) {
        final topRectH = ((1.0 - highStartU.clamp(0.0, 1.0)) * size.height);
        if (topRectH > 1.0) {
          canvas.drawRect(
            Rect.fromLTWH(0, 0, size.width, topRectH),
            Paint()..color = scheme.errorContainer.withValues(alpha: 0.28),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: strings.padAboveRangeLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.error,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, const Offset(12, 6));
        }
      }

      final lowEndCont = kPianoMinMidi - 0.5;
      final lowEndU =
          anchorNormalizedY + (lowEndCont - anchorMidi) / rangeSemis;
      if (lowEndU > 0.0) {
        final botTopY = (1.0 - lowEndU.clamp(0.0, 1.0)) * size.height;
        final botRectH = size.height - botTopY;
        if (botRectH > 1.0) {
          canvas.drawRect(
            Rect.fromLTWH(0, botTopY, size.width, botRectH),
            Paint()..color = scheme.errorContainer.withValues(alpha: 0.28),
          );
          final tp = TextPainter(
            text: TextSpan(
              text: strings.padBelowRangeLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.error,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            Offset(12, math.max(4.0, size.height - tp.height - 6)),
          );
        }
      }

      // Draw pitch guide lines around the locked anchor line.
      final step = rangeSemis >= 36 ? 6 : 3;
      for (var s = -rangeSemis; s <= rangeSemis; s += step) {
        final midi = anchorMidi + s;
        final rawU = anchorNormalizedY + s / rangeSemis;
        if (rawU < -0.02 || rawU > 1.02) continue;
        final y = (1.0 - rawU.clamp(0.0, 1.0)) * size.height;
        final isBaseLine = midi == anchorMidi;
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y),
          isBaseLine ? centerPaint : guidePaint,
        );
        if (isBaseLine || (!isOutOfPianoRange(midi) && midi % 12 == 0)) {
          final labelText = isBaseLine
              ? strings.refLineLabel(midi)
              : midiToName(midi);
          final tp = TextPainter(
            text: TextSpan(
              text: labelText,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isBaseLine ? FontWeight.w700 : FontWeight.w500,
                color: isBaseLine
                    ? scheme.primary
                    : scheme.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(
            canvas,
            Offset(12, (y - tp.height - 2).clamp(4, size.height - 20)),
          );
        }
      }
    }

    // Persistent top instruction line ("高音在上 · 低音在下" / "Higher Pitch Up · Lower Pitch Down").
    // Shift slightly above the base line when their Y coordinates would collide.
    final baseLineY = (1.0 - anchorNormalizedY.clamp(0.0, 1.0)) * size.height;
    var topHintY = size.height * 0.42;
    if (hasLockedBaseLine && (topHintY - (baseLineY - 18.0)).abs() < 28.0) {
      topHintY = math.max(24.0, baseLineY - 48.0);
    }

    final topHintPainter = TextPainter(
      text: TextSpan(
        text: strings.padDirectionHint,
        style: TextStyle(
          fontSize: 14.5,
          height: 1.4,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 40);
    topHintPainter.paint(
      canvas,
      Offset((size.width - topHintPainter.width) * 0.5, topHintY),
    );

    // Secondary prompt only shown before the first touch, or when paused
    if (!hasStarted || isPaused) {
      final subText = isPaused
          ? strings.padPausedHint
          : strings.padStartHint(
              hasCustomBase: hasCustomBase,
              hasLockedBaseLine: hasLockedBaseLine,
              anchorMidi: anchorMidi,
              touchMode: touchMode,
            );
      final subPainter = TextPainter(
        text: TextSpan(
          text: subText,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.45,
            color: scheme.onSurfaceVariant,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 40);
      final subY = math.max(
        topHintY + topHintPainter.height + 10,
        hasLockedBaseLine ? baseLineY + 8.0 : 0.0,
      );
      subPainter.paint(
        canvas,
        Offset((size.width - subPainter.width) * 0.5, subY),
      );
    }

    // Draw all active expanding/retracting horizontal lines (no center dot)
    for (final line in touchLines) {
      final segs = line.segmentsAt(
        nowSec: animNowSec,
        width: size.width,
        extendSpeed: extendSpeed,
        retractSpeed: retractSpeed,
      );
      if (segs.isEmpty) continue;
      final linePaint = Paint()
        ..color = line.isOutOfRange ? scheme.error : scheme.primary
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      for (final seg in segs) {
        canvas.drawLine(
          Offset(seg.startX, line.y),
          Offset(seg.endX, line.y),
          linePaint,
        );
      }
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = scheme.outlineVariant
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _TouchPadPainter oldDelegate) => true;
}
