import 'model.dart';
import 'pitch_utils.dart';

export 'model.dart' show PitchStepSegment;

/// Shared discrete-semitone step tracker with full-semitone hysteresis.
///
/// Switching upward requires reaching `currentMidi + 1.0` semitone; switching
/// downward requires reaching `currentMidi - 1.0` semitone. Once switched,
/// small reverse jitter inside `(newMidi - 1, newMidi + 1)` will not flicker
/// back until the adjacent semitone center is crossed.
class StepPitchTracker {
  StepPitchTracker({
    required this.centerMidi,
    required this.rangeSemitones,
    required double initialNormalizedY,
    this.anchorNormalizedY = 0.5,
    this.includeBlackKeys = true,
  }) : _currentMidi = estimateMidi(
         initialNormalizedY,
         centerMidi: centerMidi,
         rangeSemitones: rangeSemitones,
         anchorNormalizedY: anchorNormalizedY,
         includeBlackKeys: includeBlackKeys,
       );

  final int centerMidi;
  final int rangeSemitones;
  final double anchorNormalizedY;
  final bool includeBlackKeys;
  int _currentMidi;

  static const double _eps = 1e-9;

  int get currentMidi => _currentMidi;

  int? update(double normalizedY) {
    final cont = continuousMidi(
      normalizedY,
      centerMidi: centerMidi,
      rangeSemitones: rangeSemitones,
      anchorNormalizedY: anchorNormalizedY,
    );
    int nextMidi = _currentMidi;
    if (includeBlackKeys) {
      if (cont >= _currentMidi + 1.0 - _eps) {
        nextMidi = (cont + _eps).floor().clamp(
          kMinUnboundedMidi,
          kMaxUnboundedMidi,
        );
      } else if (cont <= _currentMidi - 1.0 + _eps) {
        nextMidi = (cont - _eps).ceil().clamp(
          kMinUnboundedMidi,
          kMaxUnboundedMidi,
        );
      }
    } else {
      final upTarget = nextWhiteMidiUp(_currentMidi);
      final downTarget = nextWhiteMidiDown(_currentMidi);
      if (cont >= upTarget - _eps) {
        var candidate = (cont + _eps).floor().clamp(
          kMinUnboundedMidi,
          kMaxUnboundedMidi,
        );
        if (isBlackKeyMidi(candidate)) {
          candidate = (candidate - 1).clamp(
            kMinUnboundedMidi,
            kMaxUnboundedMidi,
          );
        }
        if (candidate > _currentMidi) {
          nextMidi = candidate;
        }
      } else if (cont <= downTarget + _eps) {
        var candidate = (cont - _eps).ceil().clamp(
          kMinUnboundedMidi,
          kMaxUnboundedMidi,
        );
        if (isBlackKeyMidi(candidate)) {
          candidate = (candidate + 1).clamp(
            kMinUnboundedMidi,
            kMaxUnboundedMidi,
          );
        }
        if (candidate < _currentMidi) {
          nextMidi = candidate;
        }
      }
    }
    if (nextMidi != _currentMidi) {
      _currentMidi = nextMidi;
      return nextMidi;
    }
    return null;
  }
}

List<PitchStepSegment> computeRawStepSegments({
  required RawRecordedNote rawNote,
  required int centerMidi,
  required int rangeSemitones,
  double anchorNormalizedY = 0.5,
  bool includeBlackKeys = true,
}) {
  final totalDur = rawNote.rawDurationUs < 1 ? 1 : rawNote.rawDurationUs;
  final initialY = rawNote.pitchCurve.isNotEmpty
      ? rawNote.pitchCurve.first.normalizedY
      : rawNote.rawNormalizedY;
  final tracker = StepPitchTracker(
    centerMidi: centerMidi,
    rangeSemitones: rangeSemitones,
    initialNormalizedY: initialY,
    anchorNormalizedY: anchorNormalizedY,
    includeBlackKeys: includeBlackKeys,
  );

  final segments = <PitchStepSegment>[];
  var segStart = 0;
  var segMidi = tracker.currentMidi;

  for (final pt in rawNote.pitchCurve) {
    final offset = pt.offsetUs.clamp(0, totalDur);
    final next = tracker.update(pt.normalizedY);
    if (next != null) {
      if (offset > segStart) {
        segments.add(
          PitchStepSegment(
            startOffsetUs: segStart,
            endOffsetUs: offset,
            midi: segMidi,
          ),
        );
        segStart = offset;
      }
      segMidi = next;
    }
  }

  if (totalDur > segStart || segments.isEmpty) {
    segments.add(
      PitchStepSegment(
        startOffsetUs: segStart,
        endOffsetUs: totalDur,
        midi: segMidi,
      ),
    );
  }
  return segments;
}

List<PitchStepSegment> resolveNotePitchSteps(
  EditableNote note,
  OriginalTake? take,
) {
  final dur = note.durationUs < 1 ? 1 : note.durationUs;
  final custom = note.customSteps;
  if (custom != null && custom.isNotEmpty) {
    final delta = note.midi - custom.first.midi;
    return custom
        .map(
          (seg) => PitchStepSegment(
            startOffsetUs: seg.startOffsetUs,
            endOffsetUs: seg.endOffsetUs,
            midi: (seg.midi + delta).clamp(
              kMinUnboundedMidi,
              kMaxUnboundedMidi,
            ),
          ),
        )
        .toList(growable: false);
  }

  if (take == null ||
      note.sourceRawId == null ||
      take.touchMode != TouchMode.glide) {
    return <PitchStepSegment>[
      PitchStepSegment(startOffsetUs: 0, endOffsetUs: dur, midi: note.midi),
    ];
  }

  RawRecordedNote? raw;
  for (final candidate in take.notes) {
    if (candidate.id == note.sourceRawId) {
      raw = candidate;
      break;
    }
  }
  if (raw == null || raw.pitchCurve.isEmpty) {
    return <PitchStepSegment>[
      PitchStepSegment(startOffsetUs: 0, endOffsetUs: dur, midi: note.midi),
    ];
  }

  final rawSteps = computeRawStepSegments(
    rawNote: raw,
    centerMidi: take.effectiveAnchorMidi,
    rangeSemitones: take.rangeSemitones,
    anchorNormalizedY: take.anchorNormalizedY,
    includeBlackKeys: take.includeBlackKeys,
  );
  final delta = note.midi - rawSteps.first.midi;
  final resolved = <PitchStepSegment>[];
  for (var i = 0; i < rawSteps.length; i++) {
    final s = rawSteps[i];
    if (s.startOffsetUs >= dur) break;
    final isLastIncluded =
        i == rawSteps.length - 1 || rawSteps[i + 1].startOffsetUs >= dur;
    final end = isLastIncluded
        ? dur
        : s.endOffsetUs.clamp(s.startOffsetUs, dur);
    if (end > s.startOffsetUs) {
      final shiftedMidi = (s.midi + delta).clamp(
        kMinUnboundedMidi,
        kMaxUnboundedMidi,
      );
      if (resolved.isNotEmpty && resolved.last.midi == shiftedMidi) {
        final prev = resolved.removeLast();
        resolved.add(
          PitchStepSegment(
            startOffsetUs: prev.startOffsetUs,
            endOffsetUs: end,
            midi: shiftedMidi,
          ),
        );
      } else {
        resolved.add(
          PitchStepSegment(
            startOffsetUs: s.startOffsetUs,
            endOffsetUs: end,
            midi: shiftedMidi,
          ),
        );
      }
    }
  }
  if (resolved.isEmpty) {
    resolved.add(
      PitchStepSegment(startOffsetUs: 0, endOffsetUs: dur, midi: note.midi),
    );
  }
  return resolved;
}

bool isMultiStepGlideNote(EditableNote note, OriginalTake? take) =>
    resolveNotePitchSteps(note, take).length > 1;

({int minMidi, int maxMidi}) resolveNotePitchBounds(
  EditableNote note,
  OriginalTake? take,
) {
  final steps = resolveNotePitchSteps(note, take);
  var minM = steps.first.midi;
  var maxM = steps.first.midi;
  for (final s in steps) {
    if (s.midi < minM) minM = s.midi;
    if (s.midi > maxM) maxM = s.midi;
  }
  return (minMidi: minM, maxMidi: maxM);
}
