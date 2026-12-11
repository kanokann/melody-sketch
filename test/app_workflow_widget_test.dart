import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/platform_bridge.dart';
import 'package:melody_sketch_md3/core/store.dart';
import 'package:melody_sketch_md3/features/editor_page.dart';
import 'package:melody_sketch_md3/features/piano_roll.dart';
import 'package:melody_sketch_md3/main.dart';

void main() {
  group('End-to-end UI, top-bar clipping & landscape desk workflow', () {
    late Directory tmpDir;
    late SketchStore store;
    late FakePlatformBridge bridge;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_ui_test_');
      store = await SketchStore.open(directory: tmpDir);
      bridge = FakePlatformBridge(storageDir: tmpDir.path);
    });

    tearDown(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    Future<void> pumpIo(
      WidgetTester tester, {
      int minRounds = 8,
      int maxRounds = 120,
    }) async {
      for (var i = 0; i < maxRounds; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        });
        await tester.pump();
        if (i + 1 >= minRounds &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'top bar shares surface color, keeps permanent hairline & clips scrolled content',
      (tester) async {
        final baseTake = OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 500000,
        );
        await tester.runAsync(() async {
          for (var i = 0; i < 12; i++) {
            await store.saveProject(
              SketchProject.fromTake(
                id: 'p$i',
                title: 'Project Scroll Item $i',
                createdAtMs: 1000 + i,
                updatedAtMs: 2000 + i,
                take: baseTake,
              ),
            );
          }
        });

        await tester.pumpWidget(
          MelodySketchApp(
            openStore: () async => store,
            bridge: bridge,
            enableTutorial: false,
            promptLanguageOnFirstLaunch: false,
          ),
        );
        await pumpIo(tester);

        final appBar = tester.widget<AppBar>(find.byType(AppBar));
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(appBar.elevation, 0);
        expect(appBar.scrolledUnderElevation, 0);
        expect(appBar.surfaceTintColor, Colors.transparent);
        expect(appBar.backgroundColor, equals(scaffold.backgroundColor));

        final dividerFinder = find.byKey(
          const ValueKey<String>('top_bar_divider'),
        );
        final clipFinder = find.byKey(
          const ValueKey<String>('top_bar_body_clip'),
        );
        expect(dividerFinder, findsOneWidget);
        expect(clipFinder, findsOneWidget);

        final dividerBottom = tester.getBottomLeft(dividerFinder).dy;
        final clipTop = tester.getTopLeft(clipFinder).dy;
        expect(clipTop, greaterThanOrEqualTo(dividerBottom - 0.5));

        await tester.drag(
          find.byKey(const ValueKey<String>('home_project_list')),
          const Offset(0, -350),
        );
        await tester.pumpAndSettle();
        final appBarAfter = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBarAfter.backgroundColor, equals(scaffold.backgroundColor));
        expect(
          tester.getTopLeft(clipFinder).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(dividerFinder).dy - 0.5),
        );
      },
    );

    testWidgets('delete project requires confirmation dialog', (tester) async {
      final proj = SketchProject.fromTake(
        id: 'del1',
        title: 'Delete Target',
        createdAtMs: 1000,
        updatedAtMs: 2000,
        take: OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 200000,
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

      expect(find.text('Delete Target'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('delete_project_del1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('确认删除项目'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Target'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('delete_project_del1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await pumpIo(tester);
      expect(find.text('Delete Target'), findsNothing);
    });

    testWidgets(
      'setup -> standby recording -> touch note -> finish -> editor preserves +1s leading offset',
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

        await tester.tap(
          find.byKey(const ValueKey<String>('home_new_project_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('录制准备'), findsOneWidget);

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
        await tester.pumpAndSettle();
        expect(bridge.keepScreenOn, isTrue);

        // Standby keeps timer at 00:00.0 even after pumping time.
        await tester.pump(const Duration(seconds: 2));
        final timerText = tester.widget<Text>(
          find.byKey(const ValueKey<String>('recording_timer_text')),
        );
        expect(timerText.data, '00:00.0');

        // Record a single note in the touch pad.
        final padFinder = find.byKey(
          const ValueKey<String>('recording_touch_pad'),
        );
        final padCenter = tester.getCenter(padFinder);
        final g = await tester.startGesture(padCenter);
        await tester.pump(const Duration(milliseconds: 250));
        await g.up();
        await pumpIo(tester, minRounds: 4);

        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('recording_note_count')),
              )
              .data,
          '1 音',
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('recording_finish_btn')),
        );
        await pumpIo(tester);

        expect(bridge.keepScreenOn, isFalse);
        final statusText = tester.widget<Text>(
          find.byKey(const ValueKey<String>('editor_note_status_text')),
        );
        expect(statusText.data, contains('轻点音块选中试听'));
        final loaded = await tester.runAsync(() => store.listProjects());
        expect(loaded!.projects.length, 1);
        expect(loaded.projects.first.notes.first.startUs, 1000000);
      },
    );

    testWidgets(
      'landscape desk: no AppBar, non-modal floating tools, 44% big keyboard above rail, z-order & continuous ✓ save, SAF cancel safe',
      (tester) async {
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
              rawDurationUs: 400000,
              rawNormalizedY: 0.5,
              initialEstimatedMidi: 60,
            ),
            RawRecordedNote(
              id: '2',
              rawStartUs: 500000,
              rawDurationUs: 400000,
              rawNormalizedY: 0.6,
              initialEstimatedMidi: 64,
            ),
          ],
        );
        final project = SketchProject.fromTake(
          id: 'land1',
          title: 'Landscape Project',
          createdAtMs: 100,
          updatedAtMs: 200,
          take: take,
        );

        tester.view.physicalSize = const Size(844, 390);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: EditorPage(project: project, store: store, bridge: bridge),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppBar), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('landscape_desk_root')),
          findsOneWidget,
        );

        final floatingFinder = find.byKey(
          const ValueKey<String>('landscape_floating_tools'),
        );
        expect(floatingFinder, findsOneWidget);
        await tester.tapAt(const Offset(120, 150));
        await tester.pump();
        expect(floatingFinder, findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('open_big_keyboard_btn')),
        );
        await tester.pumpAndSettle();
        expect(floatingFinder, findsNothing);

        final bigKbFinder = find.byKey(
          const ValueKey<String>('landscape_big_keyboard'),
        );
        final railFinder = find.byKey(
          const ValueKey<String>('landscape_control_rail'),
        );
        expect(bigKbFinder, findsOneWidget);
        expect(railFinder, findsOneWidget);

        final kbRect = tester.getRect(bigKbFinder);
        final railRect = tester.getRect(railFinder);
        expect(kbRect.height / 390.0, inInclusiveRange(0.38, 0.47));
        expect(kbRect.right, lessThanOrEqualTo(railRect.left + 0.5));

        await tester.tap(
          find.byKey(const ValueKey<String>('landscape_toggle_tools_btn')),
        );
        await tester.pumpAndSettle();
        expect(floatingFinder, findsOneWidget);
        expect(bigKbFinder, findsOneWidget);

        bridge.nextExportResult = const MidiExportResult(
          status: MidiExportStatus.cancelled,
        );
        await tester.tap(find.text('导出 MIDI'));
        await tester.pumpAndSettle();
        expect(find.text('MIDI 导出成功'), findsNothing);
        expect(find.textContaining('失败'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('landscape_toggle_tools_btn')),
        );
        await tester.pumpAndSettle();

        // Select visible note 2 (start=1.5s, midi=64) on track before editing pitch on big keyboard.
        final rollState = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final rollTopLeft = tester.getTopLeft(find.byType(PianoRollView));
        final noteTapX =
            rollTopLeft.dx +
            PianoRollViewState.pitchAxisWidth +
            ((1700000 - rollState.viewStartUs) / 1000000.0) *
                rollState.pxPerSec;
        final noteTapY =
            rollTopLeft.dy +
            PianoRollViewState.timeRulerHeight +
            (rollState.topPitch - 64) * rollState.rowHeight;
        await tester.tapAt(Offset(noteTapX, noteTapY));
        await tester.pump(const Duration(milliseconds: 450));

        await tester.tap(find.byKey(const ValueKey<String>('piano_key_62')));
        await tester.pump();
        expect(find.textContaining('待确认草稿'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('landscape_confirm_draft_btn')),
        );
        await pumpIo(tester, minRounds: 4);
        expect(bigKbFinder, findsOneWidget);
        expect(find.textContaining('待确认草稿'), findsNothing);
        final statusText = tester.widget<Text>(
          find.byKey(const ValueKey<String>('editor_note_status_text')),
        );
        expect(statusText.data, contains('D4'));
      },
    );
  });
}
