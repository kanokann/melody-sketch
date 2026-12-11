import 'package:flutter_test/flutter_test.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/pitch_utils.dart';
import 'package:melody_sketch_md3/core/step_pitch.dart';

void main() {
  group('Pitch mapping & discrete step hysteresis', () {
    test('higher screen position maps to higher MIDI pitch', () {
      const areaH = 400.0;
      final uTop = normalizedHeight(20.0, areaH);
      final uMid = normalizedHeight(200.0, areaH);
      final uBot = normalizedHeight(380.0, areaH);
      expect(uTop, greaterThan(uMid));
      expect(uMid, greaterThan(uBot));

      final mTop = estimateMidi(uTop, centerMidi: 60, rangeSemitones: 24);
      final mMid = estimateMidi(uMid, centerMidi: 60, rangeSemitones: 24);
      final mBot = estimateMidi(uBot, centerMidi: 60, rangeSemitones: 24);
      expect(mTop, greaterThan(mMid));
      expect(mMid, greaterThan(mBot));
      expect(mMid, equals(60));
    });

    test(
      'discrete semitone step switches only on full semitone with hysteresis',
      () {
        // 2 octaves = 24 semitones around MIDI 60 => u=0.5 is MIDI 60, 1 semitone = 1/24.
        double uForMidi(double midi) => 0.5 + (midi - 60.0) / 24.0;

        final tracker = StepPitchTracker(
          centerMidi: 60,
          rangeSemitones: 24,
          initialNormalizedY: uForMidi(60.0),
        );
        expect(tracker.currentMidi, 60);

        // Sub-semitone drift does not switch.
        expect(tracker.update(uForMidi(60.6)), isNull);
        expect(tracker.update(uForMidi(60.95)), isNull);
        expect(tracker.currentMidi, 60);

        // Crossing +1.0 semitone switches directly to 61.
        expect(tracker.update(uForMidi(61.02)), equals(61));
        expect(tracker.currentMidi, 61);

        // Slight downward jitter across 60.5 boundary must NOT flicker back to 60!
        expect(tracker.update(uForMidi(60.45)), isNull);
        expect(tracker.update(uForMidi(60.15)), isNull);
        expect(tracker.currentMidi, 61);

        // Only reaching 60.0 switches back to 60.
        expect(tracker.update(uForMidi(60.0)), equals(60));
        expect(tracker.currentMidi, 60);
      },
    );

    test(
      'resolveNotePitchSteps applies transposition and duration clip/extend',
      () {
        double uForMidi(double midi) => 0.5 + (midi - 60.0) / 24.0;
        final raw = RawRecordedNote(
          id: '1',
          rawStartUs: 0,
          rawDurationUs: 900000,
          rawNormalizedY: uForMidi(60),
          initialEstimatedMidi: 60,
          pitchCurve: <PitchCurvePoint>[
            PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(60)),
            PitchCurvePoint(offsetUs: 300000, normalizedY: uForMidi(62)),
            PitchCurvePoint(offsetUs: 600000, normalizedY: uForMidi(64)),
          ],
        );
        final take = OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.glide,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 900000,
          notes: <RawRecordedNote>[raw],
        );

        // Transposed up +5 semitones and extended to 1.2s
        final extended = EditableNote(
          id: 'n1',
          sourceRawId: '1',
          startUs: 1000000,
          durationUs: 1200000,
          midi: 65,
        );
        final extSteps = resolveNotePitchSteps(extended, take);
        expect(extSteps, <PitchStepSegment>[
          const PitchStepSegment(
            startOffsetUs: 0,
            endOffsetUs: 300000,
            midi: 65,
          ),
          const PitchStepSegment(
            startOffsetUs: 300000,
            endOffsetUs: 600000,
            midi: 67,
          ),
          const PitchStepSegment(
            startOffsetUs: 600000,
            endOffsetUs: 1200000,
            midi: 69,
          ),
        ]);

        // Shortened to 450ms cuts off the third step cleanly
        final shortened = extended.copyWith(durationUs: 450000);
        final shortSteps = resolveNotePitchSteps(shortened, take);
        expect(shortSteps, <PitchStepSegment>[
          const PitchStepSegment(
            startOffsetUs: 0,
            endOffsetUs: 300000,
            midi: 65,
          ),
          const PitchStepSegment(
            startOffsetUs: 300000,
            endOffsetUs: 450000,
            midi: 67,
          ),
        ]);
      },
    );
  });
}
