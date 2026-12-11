import 'package:flutter_test/flutter_test.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/recorder.dart';

void main() {
  group('MelodyRecorder state machine & timing', () {
    test('standby does not advance clock; first down starts at 0; +1s leading silence applied once', () {
      final clock = FakeMonotonicClock();
      final bridge = FakePlatformBridge();
      final rec = MelodyRecorder(
        projectId: 'p1',
        title: 'Test',
        createdAtMs: 1000,
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: true,
        bridge: bridge,
        clock: clock,
      );

      clock.advanceMs(5000);
      expect(rec.phase, RecorderPhase.standby);
      expect(rec.currentElapsedUs(), 0);

      // First touch starts origin at 0.
      rec.onPointerDown(pointer: 1, localY: 200, areaHeight: 400);
      expect(rec.phase, RecorderPhase.recording);
      expect(rec.currentElapsedUs(), 0);

      clock.advanceMs(400);
      rec.onPointerUp(pointer: 1);

      clock.advanceMs(300);
      rec.onPointerDown(pointer: 1, localY: 150, areaHeight: 400);
      clock.advanceMs(250);
      rec.onPointerUp(pointer: 1);

      final project = rec.finish();
      expect(project.isRecordingIncomplete, isFalse);
      expect(project.originalTake.notes.length, 2);
      expect(project.originalTake.notes[0].rawStartUs, 0);
      expect(project.originalTake.notes[0].rawDurationUs, 400000);
      expect(project.originalTake.notes[1].rawStartUs, 700000);
      expect(project.originalTake.notes[1].rawDurationUs, 250000);

      // Track notes receive +1,000,000 us once.
      expect(project.notes[0].startUs, 1000000);
      expect(project.notes[1].startUs, 1700000);

      // JSON serialize/deserialize must NOT add another 1s.
      final roundtrip = SketchProject.fromJson(project.toJson());
      expect(roundtrip.notes[0].startUs, 1000000);
      expect(roundtrip.notes[1].startUs, 1700000);
    });

    test('multi-finger interference does not interrupt primary finger', () {
      final clock = FakeMonotonicClock();
      final bridge = FakePlatformBridge();
      final rec = MelodyRecorder(
        projectId: 'p2',
        title: 'Multi',
        createdAtMs: 1000,
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: true,
        bridge: bridge,
        clock: clock,
      );

      rec.onPointerDown(pointer: 1, localY: 200, areaHeight: 400);
      clock.advanceMs(100);
      // Secondary finger touches and releases while primary stays down.
      rec.onPointerDown(pointer: 2, localY: 50, areaHeight: 400);
      clock.advanceMs(100);
      rec.onPointerMove(pointer: 2, localY: 350, areaHeight: 400);
      rec.onPointerUp(pointer: 2);
      expect(rec.hasActivePointer, isTrue);
      expect(rec.completedNotes, isEmpty);

      clock.advanceMs(200);
      rec.onPointerUp(pointer: 1);
      final project = rec.finish();
      expect(project.notes.length, 1);
      expect(project.notes.first.durationUs, 400000);
      expect(project.notes.first.midi, 60);
    });

    test('pause closes active note, stops audio, and deducts pause gap', () {
      final clock = FakeMonotonicClock();
      final bridge = FakePlatformBridge();
      final rec = MelodyRecorder(
        projectId: 'p3',
        title: 'Pause',
        createdAtMs: 1000,
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: true,
        bridge: bridge,
        clock: clock,
      );

      rec.onPointerDown(pointer: 1, localY: 200, areaHeight: 400);
      clock.advanceMs(350);
      rec.pause();
      expect(rec.phase, RecorderPhase.paused);
      expect(rec.hasActivePointer, isFalse);
      expect(bridge.audioLog.last.type, 'hardStop');
      expect(rec.completedNotes.length, 1);
      expect(rec.completedNotes.first.rawDurationUs, 350000);

      // 10 seconds paused must not advance recorded timeline.
      clock.advanceMs(10000);
      expect(rec.currentElapsedUs(), 350000);

      rec.resume();
      clock.advanceMs(100);
      rec.onPointerDown(pointer: 1, localY: 100, areaHeight: 400);
      clock.advanceMs(200);
      rec.onPointerUp(pointer: 1);

      final project = rec.finish();
      expect(project.notes.length, 2);
      expect(project.notes[1].startUs, 1450000); // 1s + 350ms + 100ms
      expect(project.notes[1].durationUs, 200000);
    });

    test('live monitor ON vs OFF produces equivalent recorded data', () {
      SketchProject runTake(bool monitor) {
        final clock = FakeMonotonicClock();
        final bridge = FakePlatformBridge();
        final rec = MelodyRecorder(
          projectId: 'eq',
          title: 'Eq',
          createdAtMs: 1000,
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.glide,
          liveMonitorEnabled: monitor,
          bridge: bridge,
          clock: clock,
        );
        rec.onPointerDown(pointer: 1, localY: 200, areaHeight: 240);
        clock.advanceMs(120);
        rec.onPointerMove(pointer: 1, localY: 180, areaHeight: 240);
        clock.advanceMs(120);
        rec.onPointerMove(pointer: 1, localY: 150, areaHeight: 240);
        clock.advanceMs(120);
        rec.onPointerUp(pointer: 1);
        final res = rec.finish();
        if (!monitor) {
          expect(
            bridge.audioLog.where(
              (e) => e.type == 'noteOn' || e.type == 'switchVoice',
            ),
            isEmpty,
          );
        } else {
          expect(bridge.audioLog.where((e) => e.type == 'noteOn'), isNotEmpty);
        }
        return res;
      }

      final a = runTake(true);
      final b = runTake(false);
      expect(a.notes, equals(b.notes));
      expect(
        a.originalTake.notes.first.pitchCurve.length,
        equals(b.originalTake.notes.first.pitchCurve.length),
      );
    });

    test('checkpoint snapshot during long hold preserves single final note on release', () {
      final clock = FakeMonotonicClock();
      final bridge = FakePlatformBridge();
      final checkpoints = <SketchProject>[];
      final rec = MelodyRecorder(
        projectId: 'cp',
        title: 'Checkpoint',
        createdAtMs: 1000,
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: false,
        bridge: bridge,
        clock: clock,
        onCheckpoint: checkpoints.add,
      );

      rec.onPointerDown(pointer: 1, localY: 200, areaHeight: 400);
      clock.advanceMs(2200);
      final snap = rec.buildSnapshot(isRecordingIncomplete: true);
      expect(snap.isRecordingIncomplete, isTrue);
      expect(snap.notes.length, 1);
      expect(snap.notes.first.startUs, 1000000);
      expect(snap.notes.first.durationUs, 2200000);

      clock.advanceMs(800);
      rec.onPointerUp(pointer: 1);
      final finalProj = rec.finish();
      expect(finalProj.isRecordingIncomplete, isFalse);
      expect(finalProj.notes.length, 1);
      expect(finalProj.notes.first.durationUs, 3000000);
    });
  });
}
