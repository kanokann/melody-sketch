import 'dart:async';

import 'model.dart';
import 'pitch_utils.dart';
import 'platform_bridge.dart';
import 'step_pitch.dart';

abstract class MonotonicClock {
  int nowUs();
}

class StopwatchMonotonicClock implements MonotonicClock {
  StopwatchMonotonicClock() : _sw = Stopwatch()..start();
  final Stopwatch _sw;

  @override
  int nowUs() => _sw.elapsedMicroseconds;
}

class FakeMonotonicClock implements MonotonicClock {
  int _nowUs = 0;

  void advanceUs(int deltaUs) {
    assert(deltaUs >= 0);
    _nowUs += deltaUs;
  }

  void advanceMs(int deltaMs) => advanceUs(deltaMs * 1000);

  @override
  int nowUs() => _nowUs;
}

enum RecorderPhase { standby, recording, paused, finished }

class _ActiveNoteBuilder {
  _ActiveNoteBuilder({
    required this.id,
    required this.rawStartUs,
    required this.rawNormalizedY,
    required this.initialEstimatedMidi,
    required this.tracker,
  }) : pitchCurve = <PitchCurvePoint>[
         PitchCurvePoint(offsetUs: 0, normalizedY: rawNormalizedY),
       ];

  final String id;
  final int rawStartUs;
  final double rawNormalizedY;
  final int initialEstimatedMidi;
  final StepPitchTracker tracker;
  final List<PitchCurvePoint> pitchCurve;
}

class MelodyRecorder {
  MelodyRecorder({
    required this.projectId,
    required this.title,
    required this.createdAtMs,
    required this.centerMidi,
    required this.octaves,
    required this.touchMode,
    required this.liveMonitorEnabled,
    required this.bridge,
    this.initialBaseMidi,
    this.includeBlackKeys = true,
    MonotonicClock? clock,
    this.onCheckpoint,
    this.checkpointInterval = const Duration(seconds: 2),
  }) : _clock = clock ?? StopwatchMonotonicClock();

  final String projectId;
  final String title;
  final int createdAtMs;
  final int centerMidi;
  final double octaves;
  final TouchMode touchMode;
  final bool liveMonitorEnabled;
  final MelodyPlatformBridge bridge;
  final int? initialBaseMidi;
  final bool includeBlackKeys;
  final MonotonicClock _clock;
  final FutureOr<void> Function(SketchProject snapshot)? onCheckpoint;
  final Duration checkpointInterval;

  static const int _previewVoiceId = 0;

  RecorderPhase _phase = RecorderPhase.standby;
  int? _activePointerId;
  _ActiveNoteBuilder? _activeNote;
  int _noteSeq = 0;

  int _accumulatedBeforeSegmentUs = 0;
  int _segmentStartClockUs = 0;
  int? _segmentStartPtrUs;
  int? _lastEventPtrUs;
  bool _hasStarted = false;

  double? _lockedAnchorNormalizedY;
  int? _liveSoundingMidi;
  double? _lastRecordedNormalizedY;
  int _lastRecordedOffsetUs = -1;

  final List<RawRecordedNote> _completedNotes = <RawRecordedNote>[];
  Timer? _checkpointTimer;

  RecorderPhase get phase => _phase;
  bool get hasStarted => _hasStarted;
  bool get hasActivePointer => _activePointerId != null;
  int get noteCount => _completedNotes.length + (_activeNote != null ? 1 : 0);
  int? get currentLiveMidi => _liveSoundingMidi;
  double? get currentNormalizedY => _lastRecordedNormalizedY;
  int get effectiveAnchorMidi {
    final base = initialBaseMidi ?? centerMidi;
    return includeBlackKeys ? base : snapToNearestWhiteMidi(base);
  }

  double get effectiveAnchorNormalizedY => _lockedAnchorNormalizedY ?? 0.5;
  bool get hasLockedBaseLine =>
      initialBaseMidi == null || _lockedAnchorNormalizedY != null;
  List<RawRecordedNote> get completedNotes =>
      List<RawRecordedNote>.unmodifiable(_completedNotes);

  int get rangeSemitones => (octaves * 12).round();

  int currentElapsedUs([Duration? pointerTimeStamp]) {
    switch (_phase) {
      case RecorderPhase.standby:
        return 0;
      case RecorderPhase.paused:
      case RecorderPhase.finished:
        return _accumulatedBeforeSegmentUs;
      case RecorderPhase.recording:
        final ptrUs = pointerTimeStamp?.inMicroseconds;
        if (ptrUs != null &&
            _segmentStartPtrUs != null &&
            _lastEventPtrUs != null &&
            ptrUs > _lastEventPtrUs!) {
          final delta = ptrUs - _segmentStartPtrUs!;
          if (delta >= 0) {
            return _accumulatedBeforeSegmentUs + delta;
          }
        }
        return _accumulatedBeforeSegmentUs +
            (_clock.nowUs() - _segmentStartClockUs);
    }
  }

  void onPointerDown({
    required int pointer,
    required double localY,
    required double areaHeight,
    Duration? pointerTimeStamp,
  }) {
    if (_phase == RecorderPhase.paused || _phase == RecorderPhase.finished) {
      return;
    }
    if (_activePointerId != null) {
      // Ignore extra fingers while primary finger is active.
      return;
    }

    final ptrUs = pointerTimeStamp?.inMicroseconds;
    final clockNow = _clock.nowUs();
    final bool isFirstTouch = _phase == RecorderPhase.standby;
    if (isFirstTouch) {
      _phase = RecorderPhase.recording;
      _hasStarted = true;
      _accumulatedBeforeSegmentUs = 0;
      _segmentStartClockUs = clockNow;
      _segmentStartPtrUs = ptrUs;
      _lastEventPtrUs = ptrUs;
    } else if (_segmentStartPtrUs == null && ptrUs != null) {
      _segmentStartPtrUs = ptrUs;
      _lastEventPtrUs = ptrUs;
    }

    final startUs = isFirstTouch ? 0 : currentElapsedUs(pointerTimeStamp);
    if (ptrUs != null) _lastEventPtrUs = ptrUs;

    final u = normalizedHeight(localY, areaHeight);
    if (initialBaseMidi != null && _lockedAnchorNormalizedY == null) {
      _lockedAnchorNormalizedY = u;
    }
    final tracker = StepPitchTracker(
      centerMidi: effectiveAnchorMidi,
      rangeSemitones: rangeSemitones,
      initialNormalizedY: u,
      anchorNormalizedY: effectiveAnchorNormalizedY,
      includeBlackKeys: includeBlackKeys,
    );
    final initialMidi = tracker.currentMidi;
    final id = (++_noteSeq).toString();

    _activePointerId = pointer;
    _activeNote = _ActiveNoteBuilder(
      id: id,
      rawStartUs: startUs,
      rawNormalizedY: u,
      initialEstimatedMidi: initialMidi,
      tracker: tracker,
    );
    _lastRecordedNormalizedY = u;
    _lastRecordedOffsetUs = 0;
    _liveSoundingMidi = initialMidi;

    if (liveMonitorEnabled) {
      if (isOutOfPianoRange(initialMidi)) {
        bridge.beepOn(_previewVoiceId);
      } else {
        bridge.noteOn(_previewVoiceId, initialMidi);
      }
    }
    _startCheckpointTimer();
  }

  void onPointerMove({
    required int pointer,
    required double localY,
    required double areaHeight,
    Duration? pointerTimeStamp,
    List<({double localY, Duration timeStamp})>? historicalSamples,
  }) {
    if (_phase != RecorderPhase.recording ||
        _activePointerId == null ||
        pointer != _activePointerId) {
      return;
    }
    final builder = _activeNote;
    if (builder == null) return;

    if (historicalSamples != null && historicalSamples.isNotEmpty) {
      for (final sample in historicalSamples) {
        _processMoveSample(
          builder: builder,
          localY: sample.localY,
          areaHeight: areaHeight,
          pointerTimeStamp: sample.timeStamp,
        );
      }
    }
    _processMoveSample(
      builder: builder,
      localY: localY,
      areaHeight: areaHeight,
      pointerTimeStamp: pointerTimeStamp,
    );
  }

  void _processMoveSample({
    required _ActiveNoteBuilder builder,
    required double localY,
    required double areaHeight,
    Duration? pointerTimeStamp,
  }) {
    final nowUs = currentElapsedUs(pointerTimeStamp);
    final ptrUs = pointerTimeStamp?.inMicroseconds;
    if (ptrUs != null) _lastEventPtrUs = ptrUs;

    final u = normalizedHeight(localY, areaHeight);
    _lastRecordedNormalizedY = u;
    if (touchMode != TouchMode.glide) {
      return;
    }

    final offsetUs = (nowUs - builder.rawStartUs).clamp(0, 1 << 50);
    // Preserve turning points & meaningful movement without flooding identical points.
    final prevY = builder.pitchCurve.last.normalizedY;
    if ((u - prevY).abs() >= 0.0015 ||
        offsetUs - _lastRecordedOffsetUs >= 12000) {
      if (offsetUs == builder.pitchCurve.last.offsetUs) {
        builder.pitchCurve[builder.pitchCurve.length - 1] = PitchCurvePoint(
          offsetUs: offsetUs,
          normalizedY: u,
        );
      } else {
        builder.pitchCurve.add(
          PitchCurvePoint(offsetUs: offsetUs, normalizedY: u),
        );
      }
      _lastRecordedOffsetUs = offsetUs;
    }

    final nextMidi = builder.tracker.update(u);
    if (nextMidi != null) {
      final prevMidi = _liveSoundingMidi;
      _liveSoundingMidi = nextMidi;
      if (liveMonitorEnabled) {
        if (isOutOfPianoRange(nextMidi)) {
          if (prevMidi == null || !isOutOfPianoRange(prevMidi)) {
            bridge.beepOn(_previewVoiceId);
          }
        } else {
          bridge.switchVoice(_previewVoiceId, nextMidi);
        }
      }
    }
  }

  void onPointerUp({required int pointer, Duration? pointerTimeStamp}) {
    if (_activePointerId == null || pointer != _activePointerId) {
      return;
    }
    final endUs = currentElapsedUs(pointerTimeStamp);
    final ptrUs = pointerTimeStamp?.inMicroseconds;
    if (ptrUs != null) _lastEventPtrUs = ptrUs;
    _closeActiveNote(endUs: endUs, hardAudioStop: false);
    _emitCheckpoint(incomplete: true);
  }

  void onPointerCancel({required int pointer, Duration? pointerTimeStamp}) {
    if (_activePointerId == null || pointer != _activePointerId) {
      return;
    }
    final endUs = currentElapsedUs(pointerTimeStamp);
    _closeActiveNote(endUs: endUs, hardAudioStop: true);
    _emitCheckpoint(incomplete: true);
  }

  void pause() {
    if (_phase == RecorderPhase.paused || _phase == RecorderPhase.finished) {
      return;
    }
    if (_phase == RecorderPhase.standby && !_hasStarted) {
      _phase = RecorderPhase.paused;
      bridge.hardStop();
      return;
    }
    final nowUs = currentElapsedUs();
    _closeActiveNote(endUs: nowUs, hardAudioStop: true);
    _accumulatedBeforeSegmentUs = nowUs;
    _phase = RecorderPhase.paused;
    _stopCheckpointTimer();
    _emitCheckpoint(incomplete: true);
  }

  void resume() {
    if (_phase != RecorderPhase.paused) return;
    if (!_hasStarted) {
      _phase = RecorderPhase.standby;
      return;
    }
    _phase = RecorderPhase.recording;
    _segmentStartClockUs = _clock.nowUs();
    _segmentStartPtrUs = null;
    _lastEventPtrUs = null;
  }

  SketchProject finish() {
    _stopCheckpointTimer();
    final endUs = currentElapsedUs();
    _closeActiveNote(endUs: endUs, hardAudioStop: true);
    if (_phase == RecorderPhase.recording) {
      _accumulatedBeforeSegmentUs = endUs;
    }
    _phase = RecorderPhase.finished;
    return buildSnapshot(isRecordingIncomplete: false);
  }

  SketchProject buildSnapshot({required bool isRecordingIncomplete}) {
    final nowUs = currentElapsedUs();
    final snapshotNotes = List<RawRecordedNote>.from(_completedNotes);
    final active = _activeNote;
    if (active != null) {
      final dur = (nowUs - active.rawStartUs).clamp(1000, 1 << 50);
      snapshotNotes.add(
        RawRecordedNote(
          id: active.id,
          rawStartUs: active.rawStartUs,
          rawDurationUs: dur,
          rawNormalizedY: active.rawNormalizedY,
          initialEstimatedMidi: active.initialEstimatedMidi,
          pitchCurve: active.pitchCurve,
        ),
      );
    }
    final take = OriginalTake(
      centerMidi: centerMidi,
      octaves: octaves,
      touchMode: touchMode,
      liveMonitorEnabled: liveMonitorEnabled,
      totalRecordedDurationUs: nowUs,
      initialBaseMidi: initialBaseMidi != null ? effectiveAnchorMidi : null,
      anchorNormalizedY: effectiveAnchorNormalizedY,
      includeBlackKeys: includeBlackKeys,
      notes: snapshotNotes,
    );
    return SketchProject.fromTake(
      id: projectId,
      title: title,
      createdAtMs: createdAtMs,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      take: take,
      isRecordingIncomplete: isRecordingIncomplete,
    );
  }

  void _closeActiveNote({required int endUs, required bool hardAudioStop}) {
    _stopCheckpointTimer();
    final builder = _activeNote;
    _activeNote = null;
    _activePointerId = null;
    _liveSoundingMidi = null;
    if (builder != null) {
      final dur = (endUs - builder.rawStartUs).clamp(1000, 1 << 50);
      final curve = List<PitchCurvePoint>.from(builder.pitchCurve);
      if (touchMode == TouchMode.glide &&
          _lastRecordedNormalizedY != null &&
          dur > curve.last.offsetUs) {
        curve.add(
          PitchCurvePoint(
            offsetUs: dur,
            normalizedY: _lastRecordedNormalizedY!,
          ),
        );
      }
      _completedNotes.add(
        RawRecordedNote(
          id: builder.id,
          rawStartUs: builder.rawStartUs,
          rawDurationUs: dur,
          rawNormalizedY: builder.rawNormalizedY,
          initialEstimatedMidi: builder.initialEstimatedMidi,
          pitchCurve: curve,
        ),
      );
    }
    if (hardAudioStop) {
      bridge.hardStop();
    } else if (liveMonitorEnabled) {
      bridge.noteOff(_previewVoiceId);
    }
  }

  void _startCheckpointTimer() {
    _checkpointTimer?.cancel();
    if (onCheckpoint == null) return;
    _checkpointTimer = Timer.periodic(checkpointInterval, (_) {
      if (_phase == RecorderPhase.recording && _activeNote != null) {
        _emitCheckpoint(incomplete: true);
      }
    });
  }

  void _stopCheckpointTimer() {
    _checkpointTimer?.cancel();
    _checkpointTimer = null;
  }

  void _emitCheckpoint({required bool incomplete}) {
    if (onCheckpoint == null || !_hasStarted) return;
    onCheckpoint!(buildSnapshot(isRecordingIncomplete: incomplete));
  }

  void dispose() {
    _stopCheckpointTimer();
    bridge.hardStop();
  }
}
