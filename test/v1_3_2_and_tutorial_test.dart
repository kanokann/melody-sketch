import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/store.dart';
import 'package:melody_sketch_md3/features/editor_page.dart';
import 'package:melody_sketch_md3/features/recording_page.dart';
import 'package:melody_sketch_md3/features/tutorial_flow_page.dart';
import 'package:melody_sketch_md3/main.dart';

void main() {
  group('v1.3.2 Metronome strip fix, Home rounded long-press & Tutorial', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_v132_test_');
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

    Future<void> pumpTutorialDemo(
      WidgetTester tester, {
      int ioRounds = 4,
      int virtualSteps = 45,
      int stepMs = 200,
    }) async {
      for (var i = 0; i < ioRounds; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 12));
        });
        await tester.pump();
      }
      for (var i = 0; i < virtualSteps; i++) {
        await tester.pump(Duration(milliseconds: stepMs));
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Fix 1: 360dp RecordingPage metronome bar is non-scrollable, preserves toggle width, and keeps all 4/4 & 6/8 dots inside screen',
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
              title: '节拍条布局校验',
              octaves: 2.0,
              touchMode: TouchMode.fixed,
              liveMonitorEnabled: true,
              initialMetronomeBpm: 240,
              initialMetronomePattern: MetronomePattern.fourFour,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final barFinder = find.byKey(
          const ValueKey<String>('recording_metronome_bar'),
        );
        expect(barFinder, findsOneWidget);
        expect(
          find.descendant(
            of: barFinder,
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );

        final toggleFinder = find.byKey(
          const ValueKey<String>('recording_metronome_toggle'),
        );
        final rectOff = tester.getRect(toggleFinder);

        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        final rectOn = tester.getRect(toggleFinder);
        expect((rectOn.width - rectOff.width).abs(), lessThan(0.5));

        final beatsFinder = find.byKey(
          const ValueKey<String>('recording_metronome_beats'),
        );
        expect(tester.getRect(beatsFinder).right, lessThanOrEqualTo(360.0));

        // Switch to 6/8 pattern (6 dots) at 240 BPM -> still completely visible inside 360dp!
        await tester.tap(
          find.byKey(const ValueKey<String>('recording_metronome_config_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('metronome_pattern_6/8')),
        );
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        final beatsRect68 = tester.getRect(beatsFinder);
        expect(beatsRect68.right, lessThanOrEqualTo(360.0));
        expect(beatsRect68.left, greaterThanOrEqualTo(0.0));
      },
    );

    testWidgets(
      'Fix 2: HomePage project card & ListTile share 12dp rounded corners and clip ink feedback',
      (tester) async {
        final proj = SketchProject.fromTake(
          id: 'round_p1',
          title: '圆角长按测试项目',
          createdAtMs: 1000,
          updatedAtMs: 2000,
          take: OriginalTake(
            centerMidi: 60,
            octaves: 2.0,
            touchMode: TouchMode.fixed,
            liveMonitorEnabled: true,
            totalRecordedDurationUs: 300000,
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

        // Standard APK hides tutorial button and does not auto-launch tutorial.
        expect(
          find.byKey(const ValueKey<String>('home_replay_tutorial_btn')),
          findsNothing,
        );
        expect(find.byType(TutorialFlowPage), findsNothing);

        final tileFinder = find.byKey(
          const ValueKey<String>('project_tile_round_p1'),
        );
        expect(tileFinder, findsOneWidget);
        final listTile = tester.widget<ListTile>(tileFinder);
        const expectedShape = RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
        );
        expect(listTile.shape, equals(expectedShape));

        final cardFinder = find.ancestor(
          of: tileFinder,
          matching: find.byType(Card),
        );
        expect(cardFinder, findsOneWidget);
        final card = tester.widget<Card>(cardFinder);
        expect(card.clipBehavior, Clip.antiAlias);
        expect(card.shape, equals(expectedShape));
      },
    );

    testWidgets(
      'Tutorial APK auto-launches on first entry, allows skipping mid-way without creating projects, and remembers completion',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: true,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );

        expect(find.byType(TutorialFlowPage), findsOneWidget);
        expect(find.text('先记录灵感，再校准音符'), findsOneWidget);

        // Advance to Step 5 (RecordingPage demo) then skip.
        for (var s = 0; s < 5; s++) {
          await tester.tap(
            find.byKey(const ValueKey<String>('tutorial_next_btn')),
          );
          await pumpTutorialDemo(tester, virtualSteps: 18);
        }
        expect(
          find.byKey(const ValueKey<String>('recording_touch_pad')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('tutorial_skip_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isEmpty,
        );

        expect(find.byType(TutorialFlowPage), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('home_replay_tutorial_btn')),
          findsOneWidget,
        );

        final savedPrefs = await tester.runAsync(() => store.loadPreferences());
        expect(savedPrefs!.tutorialCompleted, isTrue);
        expect(savedPrefs.tutorialRevision, kCurrentTutorialRevision);
        final projects = await tester.runAsync(() => store.listProjects());
        expect(projects!.projects, isEmpty);

        // Relaunching app when tutorialCompleted == true & current revision does not auto-open tutorial.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: true,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(tester, minRounds: 12);
        expect(find.byType(TutorialFlowPage), findsNothing);

        // Upgrading from an older tutorial revision auto-opens the updated tutorial once.
        await tester.runAsync(
          () => store.savePreferences(savedPrefs.copyWith(tutorialRevision: 0)),
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: true,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );
        expect(find.byType(TutorialFlowPage), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('tutorial_skip_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isEmpty,
        );

        // Manual help icon launches tutorial on demand.
        await tester.tap(
          find.byKey(const ValueKey<String>('home_replay_tutorial_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 10,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );
        expect(find.byType(TutorialFlowPage), findsOneWidget);
      },
    );

    testWidgets(
      'Tutorial APK full 12-step Twinkle walkthrough executes setup, recording, double-tap slider F4->G4, keyboard/move/resize A4->G4 & calibrated playback cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: true,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );

        // Step 0 -> Step 11 walkthrough
        for (var step = 0; step < 11; step++) {
          await tester.tap(
            find.byKey(const ValueKey<String>('tutorial_next_btn')),
          );
          await pumpTutorialDemo(tester, virtualSteps: 50, stepMs: 200);

          final cardFinder = find.byKey(
            const ValueKey<String>('tutorial_coach_card'),
          );
          final bodyText =
              tester
                  .widget<Text>(
                    find.byKey(const ValueKey<String>('tutorial_step_body')),
                  )
                  .data ??
              '';
          final titleText =
              tester
                  .widget<Text>(
                    find.byKey(const ValueKey<String>('tutorial_step_title')),
                  )
                  .data ??
              '';

          if (step + 1 == 3) {
            // Step 4/12 copy fix + top card placement does not overlap bottom start button.
            expect(bodyText, contains('进入录制区即可开始录制'));
            expect(bodyText, isNot(contains('点击「进入录制区」')));
            final cardRect = tester.getRect(cardFinder);
            final startBtnRect = tester.getRect(
              find.byKey(const ValueKey<String>('setup_start_recording_btn')),
            );
            expect(cardRect.bottom, lessThanOrEqualTo(startBtnRect.top));
          } else if (step + 1 == 5) {
            // Step 6/12 must not emphasize intentional mistakes.
            expect(titleText, isNot(contains('故意')));
            expect(bodyText, isNot(contains('故意')));
          } else if (step + 1 == 7) {
            // Double-tap slider demo must calibrate tut_n3 from F4 (65) to G4 (67).
            final editor = tester.state<EditorPageState>(
              find.byType(EditorPage),
            );
            final n3 = editor.controller.displayedNotes.firstWhere(
              (n) => n.id == 'tut_n3',
            );
            expect(n3.midi, 67);
            expect(tester.getRect(cardFinder).center.dy, lessThan(400.0));
          } else if (step + 1 == 8) {
            // Step 9/12: coach card sits at top, never covering bottom PianoKeyboard!
            final cardRect = tester.getRect(cardFinder);
            final kbRect = tester.getRect(
              find.byKey(const ValueKey<String>('editor_piano_keyboard')),
            );
            expect(cardRect.bottom, lessThanOrEqualTo(kbRect.top));

            // Test collapsible coach card height reduction & restore.
            await tester.tap(
              find.byKey(const ValueKey<String>('tutorial_collapse_card_btn')),
            );
            await tester.pumpAndSettle();
            expect(
              tester.getRect(cardFinder).height,
              lessThan(cardRect.height),
            );
            await tester.tap(
              find.byKey(const ValueKey<String>('tutorial_collapse_card_btn')),
            );
            await tester.pumpAndSettle();

            // Keyboard + move + resize demo must calibrate tut_n4 to G4 (67), 2.5s..3.0s.
            final editor = tester.state<EditorPageState>(
              find.byType(EditorPage),
            );
            final n4 = editor.controller.displayedNotes.firstWhere(
              (n) => n.id == 'tut_n4',
            );
            expect(n4.midi, 67);
            expect(n4.startUs, 2500000);
            expect(n4.durationUs, 500000);
          } else if (step + 1 == 10) {
            // Calibrated playback step: verify all 4 notes are C4, C4, G4, G4.
            final editor = tester.state<EditorPageState>(
              find.byType(EditorPage),
            );
            expect(
              editor.controller.displayedNotes.map((n) => n.midi).toList(),
              const <int>[60, 60, 67, 67],
            );
          }
        }

        expect(find.text('新手教程完成！'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('tutorial_finish_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isEmpty,
        );

        expect(find.byType(TutorialFlowPage), findsNothing);
        final savedPrefs = await tester.runAsync(() => store.loadPreferences());
        expect(savedPrefs!.tutorialCompleted, isTrue);
      },
    );
  });
}
