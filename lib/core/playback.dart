import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'pitch_utils.dart';
import 'platform_bridge.dart';
import 'recorder.dart';
import 'step_pitch.dart';

enum PlaybackEventKind { noteOn, switchVoice, noteOff }

class ScheduledAudioEvent {
  const ScheduledAudioEvent({
    required this.timeUs,
    required this.kind,
    required this.voiceId,
    this.midi,
  });

  final int timeUs;
  final PlaybackEventKind kind;
  final int voiceId;
  final int? midi;
}

class MelodyPlaybackController extends ChangeNotifier {
  MelodyPlaybackController({required this.bridge, MonotonicClock? clock})
    : _clock = clock ?? StopwatchMonotonicClock();

  final MelodyPlatformBridge bridge;
  final MonotonicClock _clock;

  bool _isPlaying = false;
  int _positionUs = 0;
  int _totalDurationUs = 0;
  int _startTrackUs = 0;
  int _playStartClockUs = 0;
  int _nextEventIndex = 0;
  int _sessionGen = 0;
  int? _activePreviewVoiceId;
  Timer? _tickTimer;
  Timer? _auditionTimer;
  final List<Timer> _auditionStepTimers = <Timer>[];

  List<ScheduledAudioEvent> _events = const <ScheduledAudioEvent>[];
  final Set<int> _soundingVoices = <int>{};

  bool get isPlaying => _isPlaying;
  int get positionUs => _positionUs;
  int get totalDurationUs => _totalDurationUs;

  static List<ScheduledAudioEvent> buildSchedule(
    List<EditableNote> notes,
    OriginalTake? take, {
    int startFromUs = 0,
  }) {
    final events = <ScheduledAudioEvent>[];
    for (var i = 0; i < notes.length; i++) {
      final note = notes[i];
      if (note.endUs <= startFromUs) continue;
      final voiceId = 1000 + i;
      final steps = resolveNotePitchSteps(note, take);
      var started = false;
      for (final seg in steps) {
        final segStart = note.startUs + seg.startOffsetUs;
        final segEnd = note.startUs + seg.endOffsetUs;
        if (segEnd <= startFromUs) continue;
        final triggerUs = segStart < startFromUs ? startFromUs : segStart;
        if (isOutOfPianoRange(seg.midi)) {
          if (started) {
            events.add(
              ScheduledAudioEvent(
                timeUs: triggerUs,
                kind: PlaybackEventKind.noteOff,
                voiceId: voiceId,
              ),
            );
            started = false;
          }
          continue;
        }
        if (!started) {
          events.add(
            ScheduledAudioEvent(
              timeUs: triggerUs,
              kind: PlaybackEventKind.noteOn,
              voiceId: voiceId,
              midi: seg.midi,
            ),
          );
          started = true;
        } else {
          events.add(
            ScheduledAudioEvent(
              timeUs: triggerUs,
              kind: PlaybackEventKind.switchVoice,
              voiceId: voiceId,
              midi: seg.midi,
            ),
          );
        }
      }
      if (started) {
        events.add(
          ScheduledAudioEvent(
            timeUs: note.endUs,
            kind: PlaybackEventKind.noteOff,
            voiceId: voiceId,
          ),
        );
      }
    }

    events.sort((a, b) {
      final t = a.timeUs.compareTo(b.timeUs);
      if (t != 0) return t;
      // Same-timestamp order: noteOff -> switchVoice -> noteOn
      final k = _kindOrder(b.kind).compareTo(_kindOrder(a.kind));
      if (k != 0) return k;
      return a.voiceId.compareTo(b.voiceId);
    });
    return events;
  }

  static int _kindOrder(PlaybackEventKind kind) {
    switch (kind) {
      case PlaybackEventKind.noteOff:
        return 2;
      case PlaybackEventKind.switchVoice:
        return 1;
      case PlaybackEventKind.noteOn:
        return 0;
    }
  }

  void play(List<EditableNote> notes, OriginalTake? take, {int? fromUs}) {
    final resumeFrom = fromUs ?? _positionUs;
    _cancelTimers();
    bridge.hardStop();
    _soundingVoices.clear();

    var maxEnd = 0;
    for (final n in notes) {
      if (n.endUs > maxEnd) maxEnd = n.endUs;
    }
    if (notes.isEmpty || maxEnd <= 0) {
      _isPlaying = false;
      _positionUs = 0;
      _totalDurationUs = 0;
      notifyListeners();
      return;
    }

    final safeStart = resumeFrom >= maxEnd ? 0 : resumeFrom.clamp(0, maxEnd);
    _events = buildSchedule(notes, take, startFromUs: safeStart);
    _totalDurationUs = maxEnd;
    _startTrackUs = safeStart;
    _positionUs = safeStart;
    _playStartClockUs = _clock.nowUs();
    _nextEventIndex = 0;
    _isPlaying = true;
    _sessionGen++;

    _dispatchDueEvents();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 8), (_) => tick());
    notifyListeners();
  }

  void playFromStart(List<EditableNote> notes, OriginalTake? take) {
    _positionUs = 0;
    play(notes, take, fromUs: 0);
  }

  void seekTo(int positionUs) {
    if (_isPlaying) {
      pause();
    }
    _positionUs = positionUs < 0 ? 0 : positionUs;
    notifyListeners();
  }

  void pause() {
    if (!_isPlaying) {
      bridge.hardStop();
      return;
    }
    _positionUs = _currentClockTrackUs().clamp(0, _totalDurationUs);
    _isPlaying = false;
    _cancelTimers();
    _soundingVoices.clear();
    _sessionGen++;
    bridge.hardStop();
    notifyListeners();
  }

  void stop({bool resetPosition = true}) {
    _isPlaying = false;
    _cancelTimers();
    _soundingVoices.clear();
    _sessionGen++;
    if (resetPosition) _positionUs = 0;
    bridge.hardStop();
    notifyListeners();
  }

  void hardStop() {
    pause();
  }

  void tick() {
    if (!_isPlaying) return;
    final nowTrack = _currentClockTrackUs();
    _positionUs = nowTrack.clamp(0, _totalDurationUs);
    _dispatchDueEvents();
    if (_nextEventIndex >= _events.length && nowTrack >= _totalDurationUs) {
      _isPlaying = false;
      _positionUs = _totalDurationUs;
      _cancelTimers();
      // Keep damper release tails ringing naturally on last note; do not hardStop!
      _soundingVoices.clear();
    }
    notifyListeners();
  }

  int _currentClockTrackUs() {
    return _startTrackUs + (_clock.nowUs() - _playStartClockUs);
  }

  void _dispatchDueEvents() {
    final nowTrack = _currentClockTrackUs();
    while (_nextEventIndex < _events.length &&
        _events[_nextEventIndex].timeUs <= nowTrack) {
      final ev = _events[_nextEventIndex++];
      switch (ev.kind) {
        case PlaybackEventKind.noteOn:
          _soundingVoices.add(ev.voiceId);
          bridge.noteOn(ev.voiceId, ev.midi!);
        case PlaybackEventKind.switchVoice:
          bridge.switchVoice(ev.voiceId, ev.midi!);
        case PlaybackEventKind.noteOff:
          _soundingVoices.remove(ev.voiceId);
          bridge.noteOff(ev.voiceId);
      }
    }
  }

  void auditionNote(
    EditableNote note,
    OriginalTake? take, {
    int? stepIndex,
    GlideAuditionMode glideMode = GlideAuditionMode.full,
  }) {
    _cancelAuditionTimers();
    if (_activePreviewVoiceId != null) {
      bridge.noteOff(_activePreviewVoiceId!);
    }
    const previewVoiceId = 500;
    _activePreviewVoiceId = previewVoiceId;
    final steps = resolveNotePitchSteps(note, take);
    final gen = ++_sessionGen;

    void triggerPitchOrBeep(int midi, {required bool isFirst}) {
      if (isOutOfPianoRange(midi)) {
        bridge.beepOn(previewVoiceId);
      } else if (isFirst) {
        bridge.noteOn(previewVoiceId, midi);
      } else {
        bridge.switchVoice(previewVoiceId, midi);
      }
    }

    if (stepIndex != null && stepIndex >= 0 && stepIndex < steps.length) {
      final seg = steps[stepIndex];
      final durMs = isOutOfPianoRange(seg.midi)
          ? 120
          : (seg.durationUs / 1000.0).round().clamp(120, 650);
      triggerPitchOrBeep(seg.midi, isFirst: true);
      _auditionTimer = Timer(Duration(milliseconds: durMs), () {
        if (gen == _sessionGen && _activePreviewVoiceId == previewVoiceId) {
          bridge.noteOff(previewVoiceId);
          _activePreviewVoiceId = null;
        }
      });
      return;
    }

    if (steps.length > 1 && glideMode == GlideAuditionMode.firstNoteOnly) {
      final first = steps.first;
      final durMs = isOutOfPianoRange(first.midi)
          ? 120
          : (first.durationUs / 1000.0).round().clamp(120, 650);
      triggerPitchOrBeep(first.midi, isFirst: true);
      _auditionTimer = Timer(Duration(milliseconds: durMs), () {
        if (gen == _sessionGen && _activePreviewVoiceId == previewVoiceId) {
          bridge.noteOff(previewVoiceId);
          _activePreviewVoiceId = null;
        }
      });
      return;
    }

    if (steps.length > 1) {
      final totalMs = math.max(120, (note.durationUs / 1000.0).round());
      triggerPitchOrBeep(steps.first.midi, isFirst: true);
      var prevOut = isOutOfPianoRange(steps.first.midi);

      for (var i = 1; i < steps.length; i++) {
        final step = steps[i];
        final delayMs = (step.startOffsetUs / 1000.0).round();
        final curOut = isOutOfPianoRange(step.midi);
        final shouldSkipRepeatedBeep = prevOut && curOut;
        prevOut = curOut;
        if (delayMs > 0 && delayMs < totalMs && !shouldSkipRepeatedBeep) {
          final t = Timer(Duration(milliseconds: delayMs), () {
            if (gen == _sessionGen) {
              triggerPitchOrBeep(step.midi, isFirst: false);
            }
          });
          _auditionStepTimers.add(t);
        }
      }

      _auditionTimer = Timer(Duration(milliseconds: totalMs), () {
        if (gen == _sessionGen && _activePreviewVoiceId == previewVoiceId) {
          bridge.noteOff(previewVoiceId);
          _activePreviewVoiceId = null;
        }
      });
      return;
    }

    final single = steps.first;
    final durMs = isOutOfPianoRange(single.midi)
        ? 120
        : (note.durationUs / 1000.0).round().clamp(120, 650);
    triggerPitchOrBeep(single.midi, isFirst: true);
    _auditionTimer = Timer(Duration(milliseconds: durMs), () {
      if (gen == _sessionGen && _activePreviewVoiceId == previewVoiceId) {
        bridge.noteOff(previewVoiceId);
        _activePreviewVoiceId = null;
      }
    });
  }

  void startKeyboardPreview(int midi) {
    _cancelAuditionTimers();
    const keyVoiceId = 501;
    _activePreviewVoiceId = keyVoiceId;
    bridge.noteOn(keyVoiceId, midi);
  }

  void stopKeyboardPreview() {
    if (_activePreviewVoiceId == 501) {
      bridge.noteOff(501);
      _activePreviewVoiceId = null;
    }
  }

  void startSliderPreview(int midi) {
    _cancelAuditionTimers();
    const sliderVoiceId = 503;
    _activePreviewVoiceId = sliderVoiceId;
    bridge.noteOn(sliderVoiceId, midi);
  }

  void switchSliderPreview(int midi) {
    const sliderVoiceId = 503;
    _activePreviewVoiceId = sliderVoiceId;
    bridge.switchVoice(sliderVoiceId, midi);
  }

  void stopSliderPreview() {
    if (_activePreviewVoiceId == 503) {
      bridge.noteOff(503);
      _activePreviewVoiceId = null;
    }
  }

  void _cancelAuditionTimers() {
    _auditionTimer?.cancel();
    _auditionTimer = null;
    for (final t in _auditionStepTimers) {
      t.cancel();
    }
    _auditionStepTimers.clear();
  }

  void _cancelTimers() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _cancelAuditionTimers();
  }

  @override
  void dispose() {
    _cancelTimers();
    bridge.hardStop();
    super.dispose();
  }
}
