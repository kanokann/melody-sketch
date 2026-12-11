import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/editor_controller.dart';
import 'package:melody_sketch_md3/core/midi.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/pitch_utils.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/playback.dart';
import 'package:melody_sketch_md3/core/recorder.dart';
import 'package:melody_sketch_md3/core/step_pitch.dart';
import 'package:melody_sketch_md3/core/store.dart';
import 'package:melody_sketch_md3/features/editor_page.dart';
import 'package:melody_sketch_md3/features/piano_roll.dart';
import 'package:melody_sketch_md3/features/settings_page.dart';
import 'package:melody_sketch_md3/features/setup_page.dart';

void main() {
  double uForMidi(double midi, {int anchorMidi = 60, int range = 24}) =>
      0.5 + (midi - anchorMidi) / range;

  SketchProject makeArchGlideProject() {
    // Arch glide: D#4(63) [0..400ms] -> A4(69) [400..900ms] -> E4(64) [900..1400ms]
    final take = OriginalTake(
      centerMidi: 60,
      octaves: 2.0,
      touchMode: TouchMode.glide,
      liveMonitorEnabled: true,
      totalRecordedDurationUs: 1600000,
      notes: <RawRecordedNote>[
        RawRecordedNote(
          id: 'g1',
          rawStartUs: 0,
          rawDurationUs: 1400000,
          rawNormalizedY: uForMidi(63),
          initialEstimatedMidi: 63,
          pitchCurve: <PitchCurvePoint>[
            PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(63)),
            PitchCurvePoint(offsetUs: 400000, normalizedY: uForMidi(69)),
            PitchCurvePoint(offsetUs: 900000, normalizedY: uForMidi(64)),
          ],
        ),
      ],
    );
    return SketchProject.fromTake(
      id: 'arch_glide',
      title: 'Arch Glide',
      createdAtMs: 100,
      updatedAtMs: 200,
      take: take,
      gridUs: 100000,
    );
  }

  group('Glide hit-testing, selection gating, per-step resize & audition modes', () {
    testWidgets(
      'empty space under arch glide does not select or drag; blank tap clears selection; unselected drag pans canvas',
      (tester) async {
        final project = makeArchGlideProject();
        String? selectedId;
        int? selectedStep;
        int clearCalls = 0;
        int selectCalls = 0;
        final moved = <({String id, int startUs})>[];

        late StateSetter outerSetState;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(700, 420)),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    outerSetState = setState;
                    return SizedBox(
                      width: 700,
                      height: 420,
                      child: PianoRollView(
                        notes: project.notes,
                        originalTake: project.originalTake,
                        selectedNoteId: selectedId,
                        selectedStepIndex: selectedStep,
                        referenceNoteId: null,
                        gridUs: 100000,
                        trackTotalDurationUs: 4000000,
                        playbackPositionUs: 0,
                        isPlaying: false,
                        onSelectNote: (id, {stepIndex, required audition}) {
                          selectCalls++;
                          outerSetState(() {
                            selectedId = id;
                            selectedStep = stepIndex;
                          });
                        },
                        onClearSelection: () {
                          clearCalls++;
                          outerSetState(() {
                            selectedId = null;
                            selectedStep = null;
                          });
                        },
                        onMoveNote: (id, s) => moved.add((id: id, startUs: s)),
                        onResizeNote: (_, _) {},
                        onResizeNoteStep: (_, _, _) {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );

        // Screen coords inside the blank pocket below the A4 arch (t = 1.65s, pitch = 65 F4)
        final blankPocketX =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final blankPocketY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 65) * state.rowHeight;

        await tester.tapAt(Offset(blankPocketX, blankPocketY));
        await tester.pump();
        expect(selectCalls, 0);
        expect(selectedId, isNull);

        // Dragging on that pocket must pan canvas, NOT move the glide note.
        final startBeforePan = state.viewStartUs;
        final panDrag = await tester.startGesture(
          Offset(blankPocketX, blankPocketY),
        );
        await panDrag.moveBy(const Offset(-50, 0));
        await tester.pump();
        await panDrag.up();
        await tester.pump();
        expect(moved, isEmpty);
        expect(state.viewStartUs, greaterThan(startBeforePan));

        // Reset pan by dragging back, then drag ON the unselected A4 segment -> still pans (not moveNote)!
        final seg2X =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final seg2Y =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 69) * state.rowHeight;
        final dragUnselected = await tester.startGesture(Offset(seg2X, seg2Y));
        await dragUnselected.moveBy(const Offset(50, 0));
        await tester.pump();
        await dragUnselected.up();
        await tester.pump();
        expect(moved, isEmpty);

        // Now tap the actual A4 glide segment -> selects it!
        final seg2TapX =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final seg2TapY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 69) * state.rowHeight;
        await tester.tapAt(Offset(seg2TapX, seg2TapY));
        await tester.pump(const Duration(milliseconds: 400));
        expect(selectedId, project.notes.first.id);
        expect(selectedStep, 1);

        // Now dragging ON the selected segment moves the note!
        final dragSelected = await tester.startGesture(
          Offset(seg2TapX, seg2TapY),
        );
        await dragSelected.moveBy(Offset(state.pxPerSec * 0.2, 0));
        await tester.pump();
        await dragSelected.up();
        await tester.pump();
        expect(moved.length, 1);

        // Tapping blank pocket while selected clears selection!
        final pocketTapX =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final pocketTapY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 65) * state.rowHeight;
        await tester.tapAt(Offset(pocketTapX, pocketTapY));
        await tester.pump();
        expect(clearCalls, greaterThanOrEqualTo(1));
        expect(selectedId, isNull);
      },
    );

    testWidgets(
      'zoomed-out click selects whole glide; double-tap on unselected step selects whole glide',
      (tester) async {
        final project = makeArchGlideProject();
        String? selectedId;
        int? selectedStep;
        late StateSetter outerSetState;

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(700, 420)),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    outerSetState = setState;
                    return SizedBox(
                      width: 700,
                      height: 420,
                      child: PianoRollView(
                        notes: project.notes,
                        originalTake: project.originalTake,
                        selectedNoteId: selectedId,
                        selectedStepIndex: selectedStep,
                        referenceNoteId: null,
                        gridUs: 100000,
                        trackTotalDurationUs: 4000000,
                        playbackPositionUs: 0,
                        isPlaying: false,
                        onSelectNote: (id, {stepIndex, required audition}) {
                          outerSetState(() {
                            selectedId = id;
                            selectedStep = stepIndex;
                          });
                        },
                        onClearSelection: () {
                          outerSetState(() {
                            selectedId = null;
                            selectedStep = null;
                          });
                        },
                        onMoveNote: (_, _) {},
                        onResizeNote: (_, _) {},
                        onResizeNoteStep: (_, _, _) {},
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );

        // Double tap directly from unselected state on A4 step -> selects whole glide (stepIndex == null).
        final seg2X =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final seg2Y =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 69) * state.rowHeight;
        await tester.tapAt(Offset(seg2X, seg2Y));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(Offset(seg2X, seg2Y));
        await tester.pump(const Duration(milliseconds: 400));
        expect(selectedId, project.notes.first.id);
        expect(selectedStep, isNull);

        // Clear selection, then zoom far out so individual steps cannot be cleanly tapped -> single tap selects whole glide.
        outerSetState(() {
          selectedId = null;
          selectedStep = null;
        });
        await tester.pump();

        final z1 = await tester.startGesture(const Offset(180, 120));
        final z2 = await tester.startGesture(const Offset(520, 320));
        await z1.moveBy(const Offset(140, 80));
        await z2.moveBy(const Offset(-140, -80));
        await tester.pump();
        await z1.up();
        await z2.up();
        await tester.pump();

        final zoomedX =
            PianoRollViewState.pitchAxisWidth +
            ((1650000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final zoomedY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 69) * state.rowHeight;
        await tester.tapAt(Offset(zoomedX, zoomedY));
        await tester.pump();
        expect(selectedId, project.notes.first.id);
        expect(selectedStep, isNull);
      },
    );

    test('EditorController resizes individual glide step and shifts subsequent steps without overlap + playback full vs firstNoteOnly', () async {
      final project = makeArchGlideProject();
      final ctrl = EditorController(project: project);
      final noteId = project.notes.first.id;

      // Resize middle transition step (index 1: 500ms -> 800ms, delta = +300ms)
      ctrl.commitOrPreviewResizeStep(noteId, 1, 800000);
      final updated = ctrl.project.notes.first;
      final steps = resolveNotePitchSteps(updated, ctrl.project.originalTake);
      expect(steps.length, 3);
      expect(
        steps[0],
        const PitchStepSegment(startOffsetUs: 0, endOffsetUs: 400000, midi: 63),
      );
      expect(
        steps[1],
        const PitchStepSegment(
          startOffsetUs: 400000,
          endOffsetUs: 1200000,
          midi: 69,
        ),
      );
      // Step 2 shifted by +300ms: [900ms..1400ms] -> [1200ms..1700ms] without overlap!
      expect(
        steps[2],
        const PitchStepSegment(
          startOffsetUs: 1200000,
          endOffsetUs: 1700000,
          midi: 64,
        ),
      );
      expect(updated.durationUs, 1700000);

      ctrl.undo();
      final reverted = resolveNotePitchSteps(
        ctrl.project.notes.first,
        ctrl.project.originalTake,
      );
      expect(
        reverted[2],
        const PitchStepSegment(
          startOffsetUs: 900000,
          endOffsetUs: 1400000,
          midi: 64,
        ),
      );

      // Playback audition modes
      final bridge = FakePlatformBridge();
      final playback = MelodyPlaybackController(bridge: bridge);
      final glideNote = project.notes.first;

      playback.auditionNote(
        glideNote,
        project.originalTake,
        glideMode: GlideAuditionMode.firstNoteOnly,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(bridge.audioLog.where((e) => e.type == 'noteOn').single.midi, 63);
      expect(bridge.audioLog.where((e) => e.type == 'switchVoice'), isEmpty);

      bridge.audioLog.clear();
      playback.auditionNote(
        glideNote,
        project.originalTake,
        glideMode: GlideAuditionMode.full,
      );
      await Future<void>.delayed(const Duration(milliseconds: 1550));
      expect(bridge.audioLog.where((e) => e.type == 'noteOn').single.midi, 63);
      expect(
        bridge.audioLog
            .where((e) => e.type == 'switchVoice')
            .map((e) => e.midi),
        <int>[69, 64],
      );
      playback.dispose();
    });
  });

  group('Double-tap pitch slider & settings options', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    Future<void> pumpIo(WidgetTester tester, {int rounds = 25}) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_v11_ui_test_');
      store = await SketchStore.open(directory: tmpDir);
      bridge = FakePlatformBridge(storageDir: tmpDir.path);
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (await tmpDir.exists()) {
        try {
          await tmpDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets(
      'portrait vertical slider and landscape horizontal slider provide real-time piano feedback and respect dismiss settings',
      (tester) async {
        final take = OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 1000000,
          notes: <RawRecordedNote>[
            RawRecordedNote(
              id: 's1',
              rawStartUs: 0,
              rawDurationUs: 500000,
              rawNormalizedY: 0.5,
              initialEstimatedMidi: 60,
            ),
          ],
        );
        final proj = SketchProject.fromTake(
          id: 'slider_proj',
          title: 'Slider Test',
          createdAtMs: 100,
          updatedAtMs: 200,
          take: take,
        );

        // 1. Portrait mode with default onRelease dismiss
        tester.view.physicalSize = const Size(420, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: EditorPage(
              project: proj,
              store: store,
              bridge: bridge,
              initialPreferences: const GlobalPreferences(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final rollTopLeft = tester.getTopLeft(find.byType(PianoRollView));
        final tapX =
            rollTopLeft.dx +
            PianoRollViewState.pitchAxisWidth +
            ((1200000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final tapY =
            rollTopLeft.dy +
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 60) * state.rowHeight;

        // Select single note first, then double-tap it to open vertical pitch slider.
        await tester.tapAt(Offset(tapX, tapY));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tapAt(Offset(tapX, tapY));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(Offset(tapX, tapY));
        await tester.pumpAndSettle();

        final vTrack = find.byKey(
          const ValueKey<String>('pitch_slider_vertical_track'),
        );
        expect(vTrack, findsOneWidget);
        expect(tester.getSize(vTrack).height, greaterThan(400));

        bridge.audioLog.clear();
        final railFinder = find.byKey(
          const ValueKey<String>('pitch_slider_rail_listener'),
        );
        final railCenter = tester.getCenter(railFinder);
        final slide = await tester.startGesture(railCenter);
        await slide.moveBy(const Offset(0, -120));
        await tester.pump();
        expect(bridge.audioLog.any((e) => e.type == 'switchVoice'), isTrue);
        await slide.up();
        await tester.pumpAndSettle();
        // Default mode dismisses automatically on release!
        expect(vTrack, findsNothing);
        await pumpIo(tester);

        // 2. Test onTapBlank mode & horizontal slider in landscape
        await tester.runAsync(() async {
          await store.savePreferences(
            const GlobalPreferences(
              pitchSliderDismissMode: PitchSliderDismissMode.onTapBlank,
            ),
          );
        });
        await pumpIo(tester);

        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey<String>('landscape_slider_app'),
            home: EditorPage(
              project: proj,
              store: store,
              bridge: bridge,
              initialPreferences: const GlobalPreferences(
                pitchSliderDismissMode: PitchSliderDismissMode.onTapBlank,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final lState = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final lTopLeft = tester.getTopLeft(find.byType(PianoRollView));
        final lTapX =
            lTopLeft.dx +
            PianoRollViewState.pitchAxisWidth +
            ((1200000 - lState.viewStartUs) / 1000000.0) * lState.pxPerSec;
        final lTapY =
            lTopLeft.dy +
            PianoRollViewState.timeRulerHeight +
            (lState.topPitch - 60) * lState.rowHeight;

        await tester.tapAt(Offset(lTapX, lTapY));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tapAt(Offset(lTapX, lTapY));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(Offset(lTapX, lTapY));
        await tester.pumpAndSettle();

        final hTrack = find.byKey(
          const ValueKey<String>('pitch_slider_horizontal_track'),
        );
        expect(hTrack, findsOneWidget);
        expect(tester.getSize(hTrack).width, greaterThan(500));

        final hSlide = await tester.startGesture(tester.getCenter(railFinder));
        await hSlide.moveBy(const Offset(100, 0));
        await tester.pump();
        await hSlide.up();
        await tester.pump();
        // Remains open until blank area is tapped!
        expect(hTrack, findsOneWidget);

        await tester.tapAt(const Offset(120, 80));
        await tester.pumpAndSettle();
        expect(hTrack, findsNothing);
        await pumpIo(tester);
      },
    );

    testWidgets(
      'SettingsPage persists glide audition and slider dismiss options',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SettingsPage(
              store: store,
              initialPrefs: const GlobalPreferences(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstOnlyFinder = find.text('只播放第一个音');
        await tester.scrollUntilVisible(
          firstOnlyFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(firstOnlyFinder);
        await tester.pumpAndSettle();

        final tapBlankFinder = find.text('点击空白处收起');
        await tester.scrollUntilVisible(
          tapBlankFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(tapBlankFinder);
        await tester.pumpAndSettle();

        await pumpIo(tester, rounds: 30);
        final saved = await tester.runAsync(() => store.loadPreferences());
        expect(saved!.glideAuditionMode, GlideAuditionMode.firstNoteOnly);
        expect(saved.pitchSliderDismissMode, PitchSliderDismissMode.onTapBlank);
      },
    );
  });

  group('Custom recording base note & out-of-range handling', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_setup_test_');
      store = await SketchStore.open(directory: tmpDir);
      bridge = FakePlatformBridge(storageDir: tmpDir.path);
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (await tmpDir.exists()) {
        try {
          await tmpDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets(
      'SetupPage shows out-of-range warning before entering recorder when custom base + range exceeds A0..C8',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SetupPage(
              store: store,
              bridge: bridge,
              preferences: const GlobalPreferences(defaultOctaves: 2.0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Default (C4 center, 2 octaves) never exceeds A0..C8 -> no warning
        expect(
          find.byKey(const ValueKey<String>('setup_out_of_range_warning')),
          findsNothing,
        );

        // Switch to custom base note and pick C7 (96) -> 96 + 24 = 120 > 108 -> shows warning!
        await tester.tap(find.text('指定基准音'));
        await tester.pumpAndSettle();
        final c7Key = find.byKey(const ValueKey<String>('piano_key_96'));
        await tester.ensureVisible(c7Key);
        await tester.tap(c7Key);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('setup_out_of_range_warning')),
          findsOneWidget,
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
      },
    );

    test('MelodyRecorder anchors first touch to base note, emits continuous beep when out of range, and EditorController shifts out-of-range notes with reference note', () {
      final clock = FakeMonotonicClock();
      final bridge = FakePlatformBridge();
      // Base pitch G7 (103), 1 octave (12 semitones). First touch at u = 0.25 (y = 300/400).
      final rec = MelodyRecorder(
        projectId: 'base_test',
        title: 'Base Test',
        createdAtMs: 1000,
        centerMidi: 60,
        octaves: 1.0,
        touchMode: TouchMode.glide,
        liveMonitorEnabled: true,
        initialBaseMidi: 103,
        bridge: bridge,
        clock: clock,
      );

      rec.onPointerDown(pointer: 1, localY: 300, areaHeight: 400);
      expect(rec.effectiveAnchorNormalizedY, closeTo(0.25, 1e-6));
      expect(rec.currentLiveMidi, 103);
      expect(bridge.audioLog.last, const AudioCommandRecord('noteOn', 0, 103));

      // Move upward above C8 (108): at y=0 (u=1.0), delta u = +0.75 * 12 = +9 semitones -> 112 (out of range!)
      clock.advanceMs(200);
      rec.onPointerMove(
        pointer: 1,
        localY: 100,
        areaHeight: 400,
      ); // u=0.75 -> 103 + 6 = 109 (out!)
      expect(rec.currentLiveMidi, 109);
      expect(bridge.audioLog.last.type, 'beepOn');

      // Continue holding/sliding higher inside out-of-range -> continues beeping (no piano noteOn/switchVoice, no noteOff)
      final logLenBefore = bridge.audioLog.length;
      clock.advanceMs(500);
      rec.onPointerMove(
        pointer: 1,
        localY: 20,
        areaHeight: 400,
      ); // u=0.95 -> 111
      expect(rec.currentLiveMidi, greaterThan(108));
      expect(
        bridge.audioLog.length,
        logLenBefore,
      ); // continuous beep stays active without cut

      // Slide back into piano range (C8 = 108 or G7 = 103) -> switches smoothly back to piano
      clock.advanceMs(200);
      rec.onPointerMove(
        pointer: 1,
        localY: 300,
        areaHeight: 400,
      ); // back to 103
      expect(
        bridge.audioLog.last,
        const AudioCommandRecord('switchVoice', 0, 103),
      );

      // Slide back into out-of-range and release -> noteOff stops beep on release
      clock.advanceMs(150);
      rec.onPointerMove(pointer: 1, localY: 20, areaHeight: 400);
      expect(bridge.audioLog.last.type, 'beepOn');
      clock.advanceMs(300);
      rec.onPointerUp(pointer: 1);
      expect(bridge.audioLog.last.type, 'noteOff');

      // Record a second standalone note completely out of range (>108)
      clock.advanceMs(100);
      rec.onPointerDown(pointer: 1, localY: 20, areaHeight: 400);
      expect(bridge.audioLog.last.type, 'beepOn');
      clock.advanceMs(300);
      rec.onPointerUp(pointer: 1);

      final proj = rec.finish();
      // First note becomes default reference note!
      expect(proj.referenceNoteId, proj.notes.first.id);
      expect(proj.notes[0].midi, 103);
      expect(proj.notes[1].midi, greaterThan(108));

      // MIDI export safely skips out-of-range steps while keeping valid in-range spans
      final midiBytes = MidiEncoder.encodeProject(proj);
      final verified = MidiVerifier.parseAndVerify(midiBytes);
      expect(
        verified.spans.every((s) => s.midi >= 21 && s.midi <= 108),
        isTrue,
      );

      // Shifting reference note down by -12 semitones (103 -> 91) pulls the out-of-range note into valid piano range!
      final ctrl = EditorController(project: proj);
      final origOutMidi = ctrl.project.notes[1].midi;
      final shiftRes = ctrl.applyPitchChange(proj.notes.first.id, 91);
      expect(shiftRes.accepted, isTrue);
      expect(ctrl.project.notes[1].midi, origOutMidi - 12);
      expect(isOutOfPianoRange(ctrl.project.notes[1].midi), isFalse);
    });
  });
}
