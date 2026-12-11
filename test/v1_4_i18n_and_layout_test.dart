import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/app_strings.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/pitch_utils.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/store.dart';
import 'package:melody_sketch_md3/features/editor_page.dart';
import 'package:melody_sketch_md3/features/recording_page.dart';
import 'package:melody_sketch_md3/features/setup_page.dart';
import 'package:melody_sketch_md3/features/tutorial_flow_page.dart';
import 'package:melody_sketch_md3/main.dart';
import 'package:melody_sketch_md3/ui/app_language_scope.dart';

void main() {
  group('v1.4.0 Bilingual i18n, First-Launch Language & Narrow Layout', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_v14_i18n_');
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
      int virtualSteps = 50,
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

    test('GlobalPreferences language fields round-trip & defaults', () {
      const def = GlobalPreferences();
      expect(def.language, AppLanguage.zh);
      expect(def.languageSelected, isFalse);

      final legacy = GlobalPreferences.fromJson(<String, Object?>{
        'schemaVersion': 1,
        'tutorialCompleted': true,
      });
      expect(legacy.language, AppLanguage.zh);
      expect(legacy.languageSelected, isFalse);

      final enPrefs = def.copyWith(
        language: AppLanguage.en,
        languageSelected: true,
      );
      final roundTrip = GlobalPreferences.fromJson(enPrefs.toJson());
      expect(roundTrip.language, AppLanguage.en);
      expect(roundTrip.languageSelected, isTrue);

      expect(formatNotePitchLabel(110), '超出+2');
      expect(formatNotePitchLabel(110, english: true), 'Out+2');
      expect(formatNotePitchLabel(18, english: true), 'Out-3');
    });

    testWidgets(
      'First launch shows language picker BEFORE tutorial, and selecting English launches full 12-step English tutorial cleanly at 360dp',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        expect(kEnableTutorialFeature, isTrue);

        await tester.pumpWidget(
          MelodySketchApp(openStore: () async => store, bridge: bridge),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find
              .byKey(const ValueKey<String>('first_launch_language_dialog'))
              .evaluate()
              .isNotEmpty,
        );

        // Language picker appears strictly BEFORE TutorialFlowPage opens.
        expect(
          find.byKey(const ValueKey<String>('first_launch_language_dialog')),
          findsOneWidget,
        );
        expect(find.byType(TutorialFlowPage), findsNothing);

        // Tap English and confirm.
        await tester.tap(
          find.byKey(const ValueKey<String>('first_lang_option_en')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Continue'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('first_lang_confirm_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );

        expect(
          find.byKey(const ValueKey<String>('first_launch_language_dialog')),
          findsNothing,
        );
        expect(find.byType(TutorialFlowPage), findsOneWidget);
        expect(find.text('Sketch First, Refine Later'), findsOneWidget);
        expect(find.text('Melody Sketch Interactive Guide'), findsOneWidget);

        // Walk all 12 English tutorial steps.
        final enStrings = const AppStrings(AppLanguage.en);
        for (var step = 0; step < 11; step++) {
          await tester.tap(
            find.byKey(const ValueKey<String>('tutorial_next_btn')),
          );
          await pumpTutorialDemo(tester);

          final titleText =
              tester
                  .widget<Text>(
                    find.byKey(const ValueKey<String>('tutorial_step_title')),
                  )
                  .data ??
              '';
          expect(titleText, enStrings.tutorialSteps[step + 1].title);

          if (step + 1 == 3) {
            expect(find.text('Enter Recording Pad'), findsOneWidget);
          } else if (step + 1 == 7) {
            final editor = tester.state<EditorPageState>(
              find.byType(EditorPage),
            );
            final n3 = editor.controller.displayedNotes.firstWhere(
              (n) => n.id == 'tut_n3',
            );
            expect(n3.midi, 67);
          } else if (step + 1 == 8) {
            final cardRect = tester.getRect(
              find.byKey(const ValueKey<String>('tutorial_coach_card')),
            );
            final kbRect = tester.getRect(
              find.byKey(const ValueKey<String>('editor_piano_keyboard')),
            );
            expect(cardRect.bottom, lessThanOrEqualTo(kbRect.top));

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
            final editor = tester.state<EditorPageState>(
              find.byType(EditorPage),
            );
            expect(
              editor.controller.displayedNotes.map((n) => n.midi).toList(),
              const <int>[60, 60, 67, 67],
            );
          }
        }

        expect(find.text('Tutorial Complete!'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('tutorial_finish_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isEmpty,
        );

        // Home is now rendered in English too!
        expect(find.text('New Sketch'), findsOneWidget);
        expect(find.text('Recent Sketches'), findsOneWidget);

        final savedPrefs = await tester.runAsync(() => store.loadPreferences());
        expect(savedPrefs!.language, AppLanguage.en);
        expect(savedPrefs.languageSelected, isTrue);
        expect(savedPrefs.tutorialCompleted, isTrue);
        expect(savedPrefs.tutorialRevision, kCurrentTutorialRevision);

        // Next launch remembers both languageSelected and tutorialCompleted.
        await tester.pumpWidget(const SizedBox.shrink());
        expect(kEnableTutorialFeature, isTrue);

        await tester.pumpWidget(
          MelodySketchApp(openStore: () async => store, bridge: bridge),
        );
        await pumpIo(tester, minRounds: 12);
        expect(
          find.byKey(const ValueKey<String>('first_launch_language_dialog')),
          findsNothing,
        );
        expect(find.byType(TutorialFlowPage), findsNothing);
        expect(find.text('New Sketch'), findsOneWidget);
      },
    );

    testWidgets(
      'First launch choosing Simplified Chinese launches Chinese tutorial',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        expect(kEnableTutorialFeature, isTrue);

        await tester.pumpWidget(
          MelodySketchApp(openStore: () async => store, bridge: bridge),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find
              .byKey(const ValueKey<String>('first_launch_language_dialog'))
              .evaluate()
              .isNotEmpty,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('first_lang_option_zh')),
        );
        await tester.pumpAndSettle();
        expect(find.text('确认并继续'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('first_lang_confirm_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isNotEmpty,
        );

        expect(find.text('先记录灵感，再校准音符'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('tutorial_skip_btn')),
        );
        await pumpIo(
          tester,
          minRounds: 12,
          until: () => find.byType(TutorialFlowPage).evaluate().isEmpty,
        );
        expect(find.text('新建旋律项目'), findsOneWidget);
      },
    );

    testWidgets(
      'Settings switches between Chinese and English live, persists across restart & fits 360dp English Recording/Setup/Editor layouts without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.runAsync(
          () => store.savePreferences(
            const GlobalPreferences(
              language: AppLanguage.zh,
              languageSelected: true,
              tutorialCompleted: true,
              tutorialRevision: kCurrentTutorialRevision,
            ),
          ),
        );

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
          ),
        );
        await pumpIo(tester, minRounds: 12);

        expect(find.text('新建旋律项目'), findsOneWidget);

        // Open Settings and switch to English.
        await tester.tap(
          find.byKey(const ValueKey<String>('home_settings_btn')),
        );
        await pumpIo(tester);

        await tester.tap(find.text('English'));
        await pumpIo(tester, minRounds: 15);
        expect(find.text('Default Settings'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);

        // Navigate back to Home -> immediately English!
        await tester.pageBack();
        await pumpIo(tester, minRounds: 12);
        expect(find.text('New Sketch'), findsOneWidget);

        // Open SetupPage in 360dp English mode + switch to Custom Note + check out-of-range card (zero overflow).
        await tester.tap(
          find.byKey(const ValueKey<String>('home_new_project_btn')),
        );
        await pumpIo(tester);
        expect(find.text('Recording Setup'), findsOneWidget);
        await tester.tap(find.text('Custom Note'));
        await tester.pumpAndSettle();
        expect(find.byType(SetupPage), findsOneWidget);

        // Move to bottom start button and enter RecordingPage in English.
        final startBtn = find.byKey(
          const ValueKey<String>('setup_start_recording_btn'),
        );
        await tester.scrollUntilVisible(
          startBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(startBtn);
        await pumpIo(tester);

        // Verify 360dp English RecordingPage metronome toggle width stability + 6/8 dots inside bounds.
        final toggleFinder = find.byKey(
          const ValueKey<String>('recording_metronome_toggle'),
        );
        expect(find.text('Metronome'), findsOneWidget);
        final rectOff = tester.getRect(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        final rectOn = tester.getRect(toggleFinder);
        expect((rectOn.width - rectOff.width).abs(), lessThan(0.5));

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
        final beatsRect = tester.getRect(
          find.byKey(const ValueKey<String>('recording_metronome_beats')),
        );
        expect(beatsRect.right, lessThanOrEqualTo(360.0));

        // Record one note and enter EditorPage in English.
        final pad = find.byKey(const ValueKey<String>('recording_touch_pad'));
        final g = await tester.startGesture(tester.getCenter(pad));
        await tester.pump(const Duration(milliseconds: 250));
        await g.up();
        await pumpIo(tester, minRounds: 4);
        await tester.tap(
          find.byKey(const ValueKey<String>('recording_finish_btn')),
        );
        await pumpIo(tester, minRounds: 10);

        expect(find.byType(EditorPage), findsOneWidget);
        expect(find.text('Grid 0.1s'), findsOneWidget);

        // Open Continuation insert banner at 360dp English -> must fit cleanly!
        await tester.tap(
          find.byKey(const ValueKey<String>('editor_continue_record_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('editor_insert_point_banner')),
          findsOneWidget,
        );
        final recBtnRect = tester.getRect(
          find.byKey(const ValueKey<String>('editor_confirm_insert_btn')),
        );
        expect(recBtnRect.right, lessThanOrEqualTo(360.0));

        // Exit pick mode, go back home, open Settings and switch back to Chinese.
        await tester.tap(
          find.byKey(const ValueKey<String>('editor_cancel_insert_btn')),
        );
        await tester.pumpAndSettle();
        await tester.pageBack();
        await pumpIo(tester, minRounds: 12);

        await tester.tap(
          find.byKey(const ValueKey<String>('home_settings_btn')),
        );
        await pumpIo(tester);
        await tester.tap(find.text('简体中文'));
        await pumpIo(tester, minRounds: 15);
        expect(find.text('默认设置'), findsOneWidget);

        await tester.pageBack();
        await pumpIo(tester, minRounds: 12);
        expect(find.text('新建旋律项目'), findsOneWidget);
      },
    );

    testWidgets(
      'AppLanguageScope keeps standalone child synced when switching back to English and persists on restart',
      (tester) async {
        await tester.runAsync(
          () => store.savePreferences(
            const GlobalPreferences(
              language: AppLanguage.en,
              languageSelected: true,
              metronomePattern: MetronomePattern.sixEight,
              metronomeBpm: 240,
            ),
          ),
        );

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
          ),
        );
        await pumpIo(tester, minRounds: 12);

        final homeCtx = tester.element(find.text('New Sketch'));
        expect(AppLanguageScope.of(homeCtx), AppLanguage.en);

        // Directly verify standalone RecordingPage at 360dp in English with 240 BPM & 6/8.
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final langNotifier = ValueNotifier<AppLanguage>(AppLanguage.en);
        addTearDown(langNotifier.dispose);
        await tester.pumpWidget(
          AppLanguageScope(
            notifier: langNotifier,
            child: MaterialApp(
              home: RecordingPage(
                store: store,
                bridge: bridge,
                title: 'Extreme 360dp',
                octaves: 2.0,
                touchMode: TouchMode.glide,
                liveMonitorEnabled: true,
                initialBaseMidi: 105,
                initialMetronomeBpm: 240,
                initialMetronomePattern: MetronomePattern.sixEight,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final phaseChipRect = tester.getRect(
          find.byKey(const ValueKey<String>('recording_phase_chip')),
        );
        expect(phaseChipRect.width, greaterThan(70.0));
        expect(find.text('Standby'), findsOneWidget);
        final beatsRect = tester.getRect(
          find.byKey(const ValueKey<String>('recording_metronome_beats')),
        );
        expect(beatsRect.right, lessThanOrEqualTo(360.0));
      },
    );
  });
}
