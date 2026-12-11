import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/editor_controller.dart';
import 'package:melody_sketch_md3/core/metronome.dart';
import 'package:melody_sketch_md3/core/midi.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/recorder.dart';
import 'package:melody_sketch_md3/core/step_pitch.dart';
import 'package:melody_sketch_md3/core/store.dart';
import 'package:melody_sketch_md3/features/editor_page.dart';
import 'package:melody_sketch_md3/features/piano_roll.dart';
import 'package:melody_sketch_md3/features/recording_page.dart';
import 'package:melody_sketch_md3/main.dart';

void main() {
  double uForMidi(double midi, {int anchorMidi = 60, int range = 24}) =>
      0.5 + (midi - anchorMidi) / range;

  group('v1.3 Theme mode, Home rename, Metronome & Continuation recording', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_v13_test_');
      store = await SketchStore.open(directory: tmpDir);
      bridge = FakePlatformBridge(storageDir: tmpDir.path);
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      if (await tmpDir.exists()) {
        try {
          await tmpDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    Future<void> pumpIo(
      WidgetTester tester, {
      int minRounds = 10,
      int maxRounds = 120,
      bool Function()? until,
    }) async {
      for (var i = 0; i < maxRounds; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        await tester.pump();
        if (i + 1 >= minRounds &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            (until == null || until())) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    test('GlobalPreferences JSON round-trip & backward compatibility', () {
      final legacy = GlobalPreferences.fromJson(<String, Object?>{
        'schemaVersion': 1,
        'defaultOctaves': 2.0,
      });
      expect(legacy.themeMode, AppThemeMode.system);
      expect(legacy.metronomeBpm, 120);
      expect(legacy.metronomePattern, MetronomePattern.fourFour);
      expect(legacy.metronomeVolume, 0.75);

      const custom = GlobalPreferences(
        themeMode: AppThemeMode.dark,
        metronomeBpm: 96,
        metronomePattern: MetronomePattern.threeFour,
        metronomeVolume: 0.4,
      );
      final decoded = GlobalPreferences.fromJson(custom.toJson());
      expect(decoded.themeMode, AppThemeMode.dark);
      expect(decoded.metronomeBpm, 96);
      expect(decoded.metronomePattern, MetronomePattern.threeFour);
      expect(decoded.metronomeVolume, 0.4);

      final clamped = GlobalPreferences.fromJson(<String, Object?>{
        'metronomeBpm': 999,
        'metronomeVolume': 2.5,
        'themeMode': 'unknown_wire',
        'metronomePattern': 'unknown_pattern',
      });
      expect(clamped.metronomeBpm, 240);
      expect(clamped.metronomeVolume, 1.0);
      expect(clamped.themeMode, AppThemeMode.system);
      expect(clamped.metronomePattern, MetronomePattern.fourFour);

      final clampedLow = GlobalPreferences.fromJson(<String, Object?>{
        'metronomeVolume': -0.5,
      });
      expect(clampedLow.metronomeVolume, 0.0);
    });

    testWidgets(
      'App supports quick dark/light toggle on Home and 3-way theme mode in Settings with persistence',
      (tester) async {
        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(tester);

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.system,
        );

        // Quick toggle on Home switches to Dark (assuming test default brightness is light).
        await tester.tap(
          find.byKey(const ValueKey<String>('home_theme_toggle_btn')),
        );
        await pumpIo(tester, minRounds: 15);

        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );
        var saved = await tester.runAsync(() => store.loadPreferences());
        expect(saved!.themeMode, AppThemeMode.dark);

        // Toggle again -> Light.
        await tester.tap(
          find.byKey(const ValueKey<String>('home_theme_toggle_btn')),
        );
        await pumpIo(tester, minRounds: 15);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.light,
        );

        // Open Settings and select Dark via SegmentedButton.
        await tester.tap(
          find.byKey(const ValueKey<String>('home_settings_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('深色'));
        await pumpIo(tester, minRounds: 15);

        // Rebuild full app cleanly from store -> must restore Dark mode.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(tester, minRounds: 15);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );
      },
    );

    testWidgets(
      'HomePage long-press opens rename dialog, validates non-empty & persists new project title',
      (tester) async {
        final proj = SketchProject.fromTake(
          id: 'rename_p1',
          title: '原始旋律名称',
          createdAtMs: 1000,
          updatedAtMs: 2000,
          take: OriginalTake(
            centerMidi: 60,
            octaves: 2.0,
            touchMode: TouchMode.fixed,
            liveMonitorEnabled: true,
            totalRecordedDurationUs: 400000,
          ),
        );
        await tester.runAsync(() => store.saveProject(proj));

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(tester);

        expect(find.text('原始旋律名称'), findsOneWidget);
        await tester.longPress(
          find.byKey(const ValueKey<String>('project_tile_rename_p1')),
        );
        await tester.pumpAndSettle();
        expect(find.text('重命名项目'), findsOneWidget);

        // Empty title rejected with inline validation error.
        await tester.enterText(
          find.byKey(const ValueKey<String>('rename_project_field')),
          '   ',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('rename_project_save_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('项目名称不能为空'), findsOneWidget);
        expect(find.text('重命名项目'), findsOneWidget);

        // Valid title saved and reflected in list & store.
        await tester.enterText(
          find.byKey(const ValueKey<String>('rename_project_field')),
          '副歌灵感草稿',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('rename_project_save_btn')),
        );
        await tester.pumpAndSettle();
        await pumpIo(
          tester,
          minRounds: 15,
          until: () => find.text('已重命名为「副歌灵感草稿」').evaluate().isNotEmpty,
        );

        expect(find.text('重命名项目'), findsNothing);
        expect(find.text('副歌灵感草稿'), findsOneWidget);
        expect(find.text('原始旋律名称'), findsNothing);

        final loaded = await tester.runAsync(() => store.listProjects());
        expect(loaded!.projects.single.title, '副歌灵感草稿');
      },
    );

    testWidgets(
      'MetronomeController accents first beat across patterns, supports BPM updates & stop',
      (tester) async {
        final controller = MetronomeController(
          bridge: bridge,
          initialBpm: 120, // 500ms per beat
          initialPattern: MetronomePattern.threeFour,
        );
        addTearDown(controller.dispose);

        controller.start();
        expect(controller.isRunning, isTrue);
        expect(controller.currentBeatIndex, 0);
        // Immediate beat 0 is accented (midi field encodes 1 for accent, 0 for weak).
        expect(bridge.audioLog, const <AudioCommandRecord>[
          AudioCommandRecord('metronomeClick', -2, 1),
        ]);

        // Advance 3 beats (500ms each) -> weak(1), weak(2), accent(0).
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(bridge.audioLog.map((e) => e.midi).toList(), const <int>[
          1,
          0,
          0,
          1,
        ]);

        // Switch pattern to 2/4 -> beatsPerBar = 2 -> next beat wraps: weak(1), accent(0).
        controller.setPattern(MetronomePattern.twoFour);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(bridge.audioLog.map((e) => e.midi).toList(), const <int>[
          1,
          0,
          0,
          1,
          0,
          1,
        ]);

        // Increase BPM to 240 (250ms per beat).
        bridge.audioLog.clear();
        controller.setBpm(240);
        await tester.pump(const Duration(milliseconds: 250));
        expect(bridge.audioLog.length, 1);

        // Stop cancels subsequent clicks.
        controller.stop();
        expect(controller.isRunning, isFalse);
        expect(controller.currentBeatIndex, -1);
        bridge.audioLog.clear();
        await tester.pump(const Duration(seconds: 2));
        expect(bridge.audioLog, isEmpty);
      },
    );

    testWidgets(
      'RecordingPage metronome adjusts speed/pattern and plays clicks without starting recording before first touch',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: RecordingPage(
              store: store,
              bridge: bridge,
              title: '节拍器录制测试',
              octaves: 2.0,
              touchMode: TouchMode.fixed,
              liveMonitorEnabled: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Turn metronome on via toggle chip.
        await tester.tap(
          find.byKey(const ValueKey<String>('recording_metronome_toggle')),
        );
        await tester.pump();
        expect(
          bridge.audioLog,
          contains(const AudioCommandRecord('metronomeClick', -2, 1)),
        );

        // Open metronome config bottom sheet, change pattern to 3/4 and raise BPM +5.
        await tester.tap(
          find.byKey(const ValueKey<String>('recording_metronome_config_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('metronome_pattern_3/4')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('metronome_bpm_plus5_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('metronome_bpm_value_text')),
              )
              .data,
          '125 BPM',
        );

        // Close bottom sheet.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Let several beats fire -> recording MUST still be standby (00:00.0, 0 音)!
        await tester.pump(const Duration(seconds: 2));
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('recording_timer_text')),
              )
              .data,
          '00:00.0',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('recording_note_count')),
              )
              .data,
          '0 音',
        );
        final clicks = bridge.audioLog
            .where((e) => e.type == 'metronomeClick')
            .map((e) => e.midi!)
            .toList();
        expect(clicks.contains(1), isTrue);
        expect(clicks.contains(0), isTrue);

        // First touch on recording pad starts actual recording.
        final padCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('recording_touch_pad')),
        );
        final g = await tester.startGesture(padCenter);
        await tester.pump(const Duration(milliseconds: 200));
        await g.up();
        await tester.pump();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('recording_note_count')),
              )
              .data,
          '1 音',
        );
      },
    );

    test('EditorController.insertRecordedTake appends at end, splits mid-note/mid-glide, pushes tail +0.5s, and supports undo/redo', () {
      final origTake = OriginalTake(
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.glide,
        liveMonitorEnabled: true,
        totalRecordedDurationUs: 3000000,
        initialBaseMidi: 60,
        anchorNormalizedY: 0.5,
        notes: <RawRecordedNote>[
          RawRecordedNote(
            id: 'r1',
            rawStartUs: 0,
            rawDurationUs: 800000,
            rawNormalizedY: uForMidi(60),
            initialEstimatedMidi: 60,
            pitchCurve: <PitchCurvePoint>[
              PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(60)),
              PitchCurvePoint(offsetUs: 400000, normalizedY: uForMidi(64)),
            ],
          ),
          RawRecordedNote(
            id: 'r2',
            rawStartUs: 1200000,
            rawDurationUs: 500000,
            rawNormalizedY: uForMidi(67),
            initialEstimatedMidi: 67,
          ),
        ],
      );
      // Project notes:
      // n1: [1.0s .. 1.8s] glide (C4 0..400ms, E4 400..800ms), referenceNoteId = note_r1
      // n2: [2.2s .. 2.7s] single G4
      final proj = SketchProject.fromTake(
        id: 'cont_unit',
        title: 'Continuation Unit',
        createdAtMs: 100,
        updatedAtMs: 200,
        take: origTake,
      );
      final controller = EditorController(project: proj);

      // Build continuation glide take: 2 notes over [0..600ms], [700ms..1.0s] -> total span 1.0s
      final contTake = OriginalTake(
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.glide,
        liveMonitorEnabled: true,
        totalRecordedDurationUs: 1000000,
        notes: <RawRecordedNote>[
          RawRecordedNote(
            id: 'c1',
            rawStartUs: 0,
            rawDurationUs: 600000,
            rawNormalizedY: uForMidi(62),
            initialEstimatedMidi: 62,
            pitchCurve: <PitchCurvePoint>[
              PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(62)),
              PitchCurvePoint(offsetUs: 300000, normalizedY: uForMidi(65)),
            ],
          ),
          RawRecordedNote(
            id: 'c2',
            rawStartUs: 700000,
            rawDurationUs: 300000,
            rawNormalizedY: uForMidi(69),
            initialEstimatedMidi: 69,
          ),
        ],
      );

      // Insert right at 1.50s (inside second step [1.4s..1.8s] of glide n1!).
      final res = controller.insertRecordedTake(
        insertPointUs: 1500000,
        recordedTake: contTake,
      );
      expect(res.insertedCount, 2);
      expect(res.tailShiftedCount, 2); // split tail of n1 + n2

      final notes = controller.project.notes;
      expect(notes.length, 5);

      // 1. Head piece preserves original id & referenceNoteId: [1.0s .. 1.5s]
      final head = notes[0];
      expect(head.id, 'note_r1');
      expect(controller.referenceNoteId, 'note_r1');
      expect(head.startUs, 1000000);
      expect(head.durationUs, 500000);
      final headSteps = resolveNotePitchSteps(
        head,
        controller.project.originalTake,
      );
      expect(headSteps.length, 2);
      expect(headSteps[0].midi, 60);
      expect(headSteps[0].durationUs, 400000);
      expect(headSteps[1].midi, 64);
      expect(headSteps[1].durationUs, 100000);

      // 2. First inserted note: [1.5s .. 2.1s] glide D4 -> F4
      final ins1 = notes[1];
      expect(ins1.startUs, 1500000);
      expect(ins1.durationUs, 600000);
      final ins1Steps = resolveNotePitchSteps(
        ins1,
        controller.project.originalTake,
      );
      expect(ins1Steps.map((s) => s.midi).toList(), <int>[62, 65]);

      // 3. Second inserted note: [2.2s .. 2.5s] A4 (new melody ends at 2.5s)
      final ins2 = notes[2];
      expect(ins2.startUs, 2200000);
      expect(ins2.endUs, 2500000);

      // 4. Tail split from n1 (originally 1.5s..1.8s, E4, dur=300ms):
      //    must be pushed back to newMelodyEndUs (2.5s) + 0.5s = 3.0s!
      final splitTail = notes[3];
      expect(splitTail.startUs, 3000000);
      expect(splitTail.durationUs, 300000);
      expect(splitTail.midi, 64);

      // 5. Note r2 (originally 2.2s, delta +700ms after 1.5s):
      //    must maintain relative gap -> 3.0s + 700ms = 3.7s!
      final shiftedN2 = notes[4];
      expect(shiftedN2.startUs, 3700000);
      expect(shiftedN2.durationUs, 500000);
      expect(shiftedN2.midi, 67);

      // MIDI encoding & verification must pass cleanly.
      final midiBytes = MidiEncoder.encodeProject(controller.project);
      MidiVerifier.parseAndVerify(midiBytes);

      // Undo & redo must restore exact original notes and re-apply split/shift.
      controller.undo();
      expect(controller.project.notes.length, 2);
      expect(controller.project.notes[0].durationUs, 800000);
      expect(controller.project.notes[1].startUs, 2200000);
      controller.redo();
      expect(controller.project.notes.length, 5);
      expect(controller.project.notes[3].startUs, 3000000);

      // Append at end (after 4.2s at 4.5s) shifts zero notes and appends cleanly.
      final appendRes = controller.insertRecordedTake(
        insertPointUs: 4500000,
        recordedTake: OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: false,
          totalRecordedDurationUs: 400000,
          notes: <RawRecordedNote>[
            RawRecordedNote(
              id: 'a1',
              rawStartUs: 100000,
              rawDurationUs: 300000,
              rawNormalizedY: uForMidi(72),
              initialEstimatedMidi: 72,
            ),
          ],
        ),
      );
      expect(appendRes.insertedCount, 1);
      expect(appendRes.tailShiftedCount, 0);
      expect(controller.project.notes.last.startUs, 4500000);
      expect(controller.project.notes.last.midi, 72);
    });

    testWidgets(
      'EditorPage workflow: pick insert point on PianoRoll, record continuation, merge with +0.5s tail gap without duplicate project',
      (tester) async {
        final take = OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 2500000,
          notes: <RawRecordedNote>[
            RawRecordedNote(
              id: 'n1',
              rawStartUs: 0,
              rawDurationUs: 400000,
              rawNormalizedY: 0.5,
              initialEstimatedMidi: 60,
            ),
            RawRecordedNote(
              id: 'n2',
              rawStartUs: 1000000,
              rawDurationUs: 400000,
              rawNormalizedY: 0.65,
              initialEstimatedMidi: 64,
            ),
          ],
        );
        final proj = SketchProject.fromTake(
          id: 'edit_cont_1',
          title: '续录测试项目',
          createdAtMs: 100,
          updatedAtMs: 200,
          take: take,
          gridUs: 100000,
        );
        await tester.runAsync(() => store.saveProject(proj));

        tester.view.physicalSize = const Size(480, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final contClock = FakeMonotonicClock();

        await tester.pumpWidget(
          MaterialApp(
            home: EditorPage(
              project: proj,
              store: store,
              bridge: bridge,
              initialPreferences: const GlobalPreferences(),
              continuationClock: contClock,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter insert-point pick mode.
        await tester.tap(
          find.byKey(const ValueKey<String>('editor_continue_record_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('editor_insert_point_banner')),
          findsOneWidget,
        );

        // Tap on PianoRoll canvas at exact time 1.60s (between 1.4s end of n1 and 2.0s start of n2).
        final rollFinder = find.byType(PianoRollView);
        final state = tester.state<PianoRollViewState>(rollFinder);
        final topLeft = tester.getTopLeft(rollFinder);
        final targetX =
            topLeft.dx +
            PianoRollViewState.pitchAxisWidth +
            ((1600000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final targetY = topLeft.dy + PianoRollViewState.timeRulerHeight + 80.0;
        await tester.tapAt(Offset(targetX, targetY));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('editor_insert_point_label')),
              )
              .data,
          '起点 1.6s',
        );

        // Confirm and launch continuation RecordingPage.
        await tester.tap(
          find.byKey(const ValueKey<String>('editor_confirm_insert_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('recording_touch_pad')),
          findsOneWidget,
        );
        expect(find.text('完成并插入'), findsOneWidget);

        // Record a 300ms note starting at C4.
        final padCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('recording_touch_pad')),
        );
        final g = await tester.startGesture(padCenter);
        contClock.advanceMs(300);
        await g.up();
        await tester.pump();

        // Finish & return to EditorPage.
        await tester.tap(
          find.byKey(const ValueKey<String>('recording_finish_btn')),
        );
        await pumpIo(tester);

        expect(
          find.byKey(const ValueKey<String>('editor_continue_record_btn')),
          findsOneWidget,
        );

        // Check store: still only 1 project, now 3 notes, tail note shifted to 1.6 + 0.3 + 0.5 = 2.4s!
        await pumpIo(tester, minRounds: 15);
        final listRes = await tester.runAsync(() => store.listProjects());
        expect(listRes!.projects.length, 1);
        final updatedNotes = listRes.projects.single.notes;
        expect(updatedNotes.length, 3);
        expect(updatedNotes[0].startUs, 1000000);
        expect(updatedNotes[1].startUs, 1600000);
        expect(updatedNotes[1].endUs, 1900000);
        expect(updatedNotes[2].startUs, 2400000);
        expect(updatedNotes[2].durationUs, 400000);
      },
    );

    testWidgets(
      'Narrow 360dp RecordingPage metronome sheet keeps all BPM buttons in bounds and adjusts metronome volume without affecting piano velocity',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: RecordingPage(
              store: store,
              bridge: bridge,
              title: '窄屏节拍器测试',
              octaves: 2.0,
              touchMode: TouchMode.fixed,
              liveMonitorEnabled: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('recording_metronome_config_btn')),
        );
        await tester.pumpAndSettle();

        // All 4 BPM stepper buttons must remain strictly inside [0, 360].
        for (final btnKey in const <String>[
          'metronome_bpm_minus5_btn',
          'metronome_bpm_minus1_btn',
          'metronome_bpm_plus1_btn',
          'metronome_bpm_plus5_btn',
        ]) {
          final rect = tester.getRect(find.byKey(ValueKey<String>(btnKey)));
          expect(
            rect.left,
            greaterThanOrEqualTo(0.0),
            reason: '$btnKey clipped left',
          );
          expect(
            rect.right,
            lessThanOrEqualTo(360.0),
            reason: '$btnKey overflowed right: ${rect.right}',
          );
        }

        // Rightmost fast_forward (+5 BPM) button is actually tappable and increments BPM.
        await tester.tap(
          find.byKey(const ValueKey<String>('metronome_bpm_plus5_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('metronome_bpm_value_text')),
              )
              .data,
          '125 BPM',
        );

        // Adjust metronome volume slider downward (75% -> lower volume) & enable metronome.
        final sliderFinder = find.byKey(
          const ValueKey<String>('metronome_volume_slider'),
        );
        expect(sliderFinder, findsOneWidget);
        await tester.scrollUntilVisible(
          sliderFinder,
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        final sliderRect = tester.getRect(sliderFinder);
        await tester.tapAt(
          Offset(
            sliderRect.left + sliderRect.width * 0.25,
            sliderRect.center.dy,
          ),
        );
        await pumpIo(tester, minRounds: 15);

        final volText = tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('metronome_volume_value_text')),
            )
            .data!;
        final pct = int.parse(volText.replaceAll('%', ''));
        expect(pct, inInclusiveRange(15, 35));

        final savedPrefs = await tester.runAsync(() => store.loadPreferences());
        expect(savedPrefs!.metronomeVolume, closeTo(pct / 100.0, 0.06));

        // Turn metronome on and verify emitted clicks use adjusted metronome volume.
        await tester.tap(
          find.byKey(const ValueKey<String>('metronome_sheet_switch')),
        );
        await tester.pump(const Duration(milliseconds: 520));
        expect(bridge.metronomeLog.length, greaterThanOrEqualTo(2));
        for (final entry in bridge.metronomeLog) {
          expect(entry.volume, closeTo(pct / 100.0, 0.06));
        }

        // Dismiss sheet and touch pad -> piano noteOn keeps untouched 0.9 default velocity.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        final padCenter = tester.getCenter(
          find.byKey(const ValueKey<String>('recording_touch_pad')),
        );
        final g = await tester.startGesture(padCenter);
        await tester.pump(const Duration(milliseconds: 120));
        await g.up();
        await tester.pump();
        expect(bridge.noteOnVelocityLog, isNotEmpty);
        expect(bridge.noteOnVelocityLog.last.velocity, 0.9);
      },
    );
  });
}
