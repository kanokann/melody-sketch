import 'package:flutter_test/flutter_test.dart';
import 'package:melody_sketch_md3/core/editor_controller.dart';
import 'package:melody_sketch_md3/core/midi.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/playback.dart';
import 'package:melody_sketch_md3/core/recorder.dart';

void main() {
  SketchProject makeThreeNoteProject() {
    final take = OriginalTake(
      centerMidi: 60,
      octaves: 2.0,
      touchMode: TouchMode.fixed,
      liveMonitorEnabled: true,
      totalRecordedDurationUs: 1000000,
      notes: <RawRecordedNote>[
        RawRecordedNote(
          id: '1',
          rawStartUs: 0,
          rawDurationUs: 237000,
          rawNormalizedY: 0.5,
          initialEstimatedMidi: 60,
        ),
        RawRecordedNote(
          id: '2',
          rawStartUs: 400000,
          rawDurationUs: 200000,
          rawNormalizedY: 0.65,
          initialEstimatedMidi: 64,
        ),
        RawRecordedNote(
          id: '3',
          rawStartUs: 800000,
          rawDurationUs: 200000,
          rawNormalizedY: 0.75,
          initialEstimatedMidi: 67,
        ),
      ],
    );
    return SketchProject.fromTake(
      id: 'ed1',
      title: 'Editor Test',
      createdAtMs: 100,
      updatedAtMs: 200,
      take: take,
      gridUs: 100000, // 0.1s
    );
  }

  group('EditorController grid, overlap, reference transposition & undo', () {
    test('grid unit changes are non-destructive and formatting reflects grid precision', () {
      final ctrl = EditorController(project: makeThreeNoteProject());
      // Note 1 duration is 237ms (unaligned to 0.1s grid) -> displays ≈0.2s
      expect(formatTimeForGrid(237000, 100000), '≈0.2s');
      expect(formatTimeForGrid(1000000, 100000), '1.0s');

      ctrl.setGridUs(50000); // 0.05s
      expect(ctrl.project.notes[0].durationUs, 237000); // untouched!
      expect(formatTimeForGrid(237000, 50000), '≈0.25s');

      // Moving snaps to grid without restricting overlap over note 2 (start 1.4s).
      ctrl.commitOrPreviewMove('note_1', 1430000);
      expect(ctrl.project.notes[0].startUs, 1450000);
      expect(ctrl.project.notes[0].durationUs, 237000);

      // Resizing snaps to grid >= 1 grid unit and can extend freely across subsequent note.
      ctrl.commitOrPreviewResize('note_1', 1200000);
      expect(ctrl.project.notes[0].durationUs, 1200000);
      expect(formatTimeForGrid(1200000, 50000), '1.20s');
    });

    test('reference note shifts whole track preserving intervals & rejects out-of-range shifts', () {
      final ctrl = EditorController(project: makeThreeNoteProject());
      // Manually adjust note_2 independently first.
      ctrl.applyPitchChange('note_2', 70);
      expect(ctrl.project.notes.map((n) => n.midi), <int>[60, 70, 67]);

      // Set note_1 as reference note and shift up +4 -> all notes shift +4!
      ctrl.toggleReferenceNote('note_1');
      final ok = ctrl.applyPitchChange('note_1', 64);
      expect(ok.accepted, isTrue);
      expect(ctrl.project.notes.map((n) => n.midi), <int>[64, 74, 71]);

      // Shifting reference note up to 120 would push note_2 (74 + 56 = 130 > 127): must reject ENTIRE shift!
      final rejected = ctrl.applyPitchChange('note_1', 120);
      expect(rejected.accepted, isFalse);
      expect(ctrl.project.notes.map((n) => n.midi), <int>[64, 74, 71]);

      // Undo restores pre-shift pitches cleanly.
      ctrl.undo();
      expect(ctrl.project.notes.map((n) => n.midi), <int>[60, 70, 67]);
      ctrl.redo();
      expect(ctrl.project.notes.map((n) => n.midi), <int>[64, 74, 71]);
    });

    test('landscape big-keyboard draft confirms sequentially and discards on switch/close', () {
      final ctrl = EditorController(project: makeThreeNoteProject());
      ctrl.setLandscapeMode(true);
      ctrl.openBigKeyboard();
      expect(ctrl.isBigKeyboardOpen, isTrue);
      expect(ctrl.isFloatingToolsOpen, isFalse);

      // Edit note_1 in draft: not committed yet.
      ctrl.selectNote('note_1');
      ctrl.applyPitchChange('note_1', 62);
      expect(ctrl.hasPendingDraft, isTrue);
      expect(ctrl.displayedNotes.first.midi, 62);
      expect(ctrl.project.notes.first.midi, 60);

      // Confirm via checkmark keeps big keyboard open.
      expect(ctrl.confirmPendingDraft(), isTrue);
      expect(ctrl.hasPendingDraft, isFalse);
      expect(ctrl.project.notes.first.midi, 62);
      expect(ctrl.isBigKeyboardOpen, isTrue);

      // Modify note_2 then switch away without confirming -> discarded!
      ctrl.selectNote('note_2');
      ctrl.applyPitchChange('note_2', 75);
      expect(ctrl.displayedNotes[1].midi, 75);
      ctrl.selectNote('note_3');
      expect(ctrl.hasPendingDraft, isFalse);
      expect(ctrl.project.notes[1].midi, 64);

      // Modify note_3 then close big keyboard -> discarded!
      ctrl.applyPitchChange('note_3', 80);
      ctrl.closeBigKeyboard();
      expect(ctrl.project.notes[2].midi, 67);
    });
  });

  group('Polyphonic playback & Standard MIDI encoding/verification', () {
    test(
      'polyphonic playback assigns distinct voices & never delays rhythm',
      () {
        final bridge = FakePlatformBridge();
        final clock = FakeMonotonicClock();
        final playback = MelodyPlaybackController(bridge: bridge, clock: clock);

        // Two overlapping notes of the exact same MIDI pitch 60.
        final notes = <EditableNote>[
          const EditableNote(
            id: 'a',
            startUs: 100000,
            durationUs: 500000,
            midi: 60,
          ),
          const EditableNote(
            id: 'b',
            startUs: 300000,
            durationUs: 200000,
            midi: 60,
          ),
        ];

        playback.play(notes, null, fromUs: 0);
        clock.advanceMs(100);
        playback.tick();
        expect(
          bridge.audioLog
              .where((e) => e.type == 'noteOn' && e.midi == 60)
              .length,
          1,
        );

        clock.advanceMs(
          200,
        ); // t=300ms: second same-pitch note fires on distinct voice!
        playback.tick();
        final ons = bridge.audioLog.where((e) => e.type == 'noteOn').toList();
        expect(ons.length, 2);
        expect(ons[0].voiceId, isNot(ons[1].voiceId));

        playback.pause();
        expect(bridge.audioLog.last.type, 'hardStop');
        playback.dispose();
      },
    );

    test('MIDI export handles step glides and same-pitch overlaps without channel 9 or swallowing', () {
      double uForMidi(double midi) => 0.5 + (midi - 60.0) / 24.0;
      final take = OriginalTake(
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.glide,
        liveMonitorEnabled: true,
        totalRecordedDurationUs: 1000000,
        notes: <RawRecordedNote>[
          RawRecordedNote(
            id: 'g1',
            rawStartUs: 0,
            rawDurationUs: 800000,
            rawNormalizedY: uForMidi(60),
            initialEstimatedMidi: 60,
            pitchCurve: <PitchCurvePoint>[
              PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(60)),
              PitchCurvePoint(offsetUs: 400000, normalizedY: uForMidi(62)),
            ],
          ),
        ],
      );
      final proj = SketchProject(
        id: 'midi_test',
        title: 'Overlap Glide',
        createdAtMs: 1,
        updatedAtMs: 2,
        originalTake: take,
        notes: const <EditableNote>[
          EditableNote(
            id: 'n1',
            sourceRawId: 'g1',
            startUs: 1000000,
            durationUs: 800000,
            midi: 60,
          ),
          // Concurrent same-pitch note overlapping first segment AND ending earlier!
          EditableNote(
            id: 'n2',
            startUs: 1100000,
            durationUs: 200000,
            midi: 60,
          ),
        ],
      );

      final bytes = MidiEncoder.encodeProject(proj);
      final verified = MidiVerifier.parseAndVerify(bytes);
      expect(verified.ppq, 960);
      expect(
        verified.spans.length,
        3,
      ); // 60 (400ms), 60 (200ms overlap), 62 (400ms)
      expect(verified.spans.any((s) => s.channel == 9), isFalse);

      // The two concurrent C4 notes must occupy distinct MIDI channels.
      final c4Spans = verified.spans.where((s) => s.midi == 60).toList();
      expect(c4Spans.length, 2);
      expect(c4Spans[0].channel, isNot(c4Spans[1].channel));
    });

    test('extreme >15 concurrent identical pitch overlap spills cleanly to SMF Format 1', () {
      final take = OriginalTake(
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: false,
        totalRecordedDurationUs: 1000000,
      );
      final many = List<EditableNote>.generate(
        18,
        (i) => EditableNote(
          id: 'n$i',
          startUs: 1000000,
          durationUs: 500000,
          midi: 60,
        ),
      );
      final proj = SketchProject(
        id: 'many',
        title: 'Many',
        createdAtMs: 1,
        updatedAtMs: 2,
        originalTake: take,
        notes: many,
      );
      final bytes = MidiEncoder.encodeProject(proj);
      final verified = MidiVerifier.parseAndVerify(bytes);
      expect(verified.format, 1);
      expect(verified.trackCount, 2);
      expect(verified.spans.length, 18);
      expect(verified.spans.any((s) => s.channel == 9), isFalse);
    });
  });
}
