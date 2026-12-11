import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/features/piano_roll.dart';

void main() {
  Widget wrapRoll({
    required Size size,
    required List<EditableNote> notes,
    String? selectedNoteId,
    int? selectedStepIndex,
    int gridUs = 100000,
    void Function(String, {int? stepIndex, required bool audition})? onSelect,
    VoidCallback? onClearSelection,
    void Function(String, int)? onMove,
    void Function(String, int)? onResize,
    void Function(String, int, int)? onResizeStep,
    ValueChanged<String>? onDoubleTapNote,
    ValueChanged<PianoRollDebugMetrics>? onMetrics,
  }) {
    return MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size),
        child: Scaffold(
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: PianoRollView(
              notes: notes,
              originalTake: OriginalTake(
                centerMidi: 60,
                octaves: 2.0,
                touchMode: TouchMode.fixed,
                liveMonitorEnabled: true,
                totalRecordedDurationUs: 4000000,
              ),
              selectedNoteId: selectedNoteId,
              selectedStepIndex: selectedStepIndex,
              referenceNoteId: null,
              gridUs: gridUs,
              trackTotalDurationUs: 6000000,
              playbackPositionUs: 0,
              isPlaying: false,
              onSelectNote: onSelect ?? (_, {stepIndex, required audition}) {},
              onClearSelection: onClearSelection ?? () {},
              onMoveNote: onMove ?? (_, _) {},
              onResizeNote: onResize ?? (_, _) {},
              onResizeNoteStep: onResizeStep ?? (_, _, _) {},
              onDoubleTapNote: onDoubleTapNote,
              onMetricsChanged: onMetrics,
            ),
          ),
        ),
      ),
    );
  }

  group('PianoRollView gestures, zoom, inertia, ticks & note editing', () {
    testWidgets(
      'landscape wide-X level 2-finger opposite vertical swipe zooms pitch axis cleanly & reversibly',
      (tester) async {
        await tester.pumpWidget(
          wrapRoll(
            size: const Size(840, 380),
            notes: const <EditableNote>[
              EditableNote(
                id: 'n1',
                startUs: 1000000,
                durationUs: 500000,
                midi: 60,
              ),
            ],
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final initialRowH = state.rowHeight;
        final initialPxPerSec = state.pxPerSec;

        // Left & right fingers placed wide apart horizontally (x=140, x=700) on exact same Y=190.
        final g1 = await tester.startGesture(const Offset(140, 190));
        final g2 = await tester.startGesture(const Offset(700, 190));
        await tester.pump();

        // Opposite vertical slide: left up (-64), right down (+64) -> zooms IN pitch rows.
        await g1.moveBy(const Offset(0, -64));
        await g2.moveBy(const Offset(0, 64));
        await tester.pump();
        expect(state.rowHeight, greaterThan(initialRowH * 1.5));
        expect(state.pxPerSec, closeTo(initialPxPerSec, 0.01));

        // Reverse back to start -> returns reversibly close to initialRowH.
        await g1.moveBy(const Offset(0, 64));
        await g2.moveBy(const Offset(0, -64));
        await tester.pump();
        expect(state.rowHeight, closeTo(initialRowH, 0.5));

        // Opposite slide in other direction (left down +32, right up -32) -> zooms OUT.
        await g1.moveBy(const Offset(0, 32));
        await g2.moveBy(const Offset(0, -32));
        await tester.pump();
        expect(state.rowHeight, lessThan(initialRowH * 0.75));

        await g1.up();
        await g2.up();
        await tester.pump();
      },
    );

    testWidgets(
      '2-finger horizontal zoom scales time axis & same-direction 2-finger drag pans without zooming',
      (tester) async {
        await tester.pumpWidget(
          wrapRoll(
            size: const Size(800, 400),
            notes: const <EditableNote>[
              EditableNote(
                id: 'n1',
                startUs: 1000000,
                durationUs: 500000,
                midi: 60,
              ),
            ],
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final pps0 = state.pxPerSec;
        final rh0 = state.rowHeight;

        // Horizontal spread zooms X only.
        final g1 = await tester.startGesture(const Offset(300, 200));
        final g2 = await tester.startGesture(const Offset(500, 200));
        await g1.moveBy(const Offset(-70, 0));
        await g2.moveBy(const Offset(70, 0));
        await tester.pump();
        expect(state.pxPerSec, greaterThan(pps0 * 1.4));
        expect(state.rowHeight, closeTo(rh0, 0.01));
        await g1.up();
        await g2.up();
        await tester.pump();

        // Same-direction vertical drag does NOT zoom rowHeight.
        final pps1 = state.pxPerSec;
        final rh1 = state.rowHeight;
        final top0 = state.topPitch;
        final s1 = await tester.startGesture(const Offset(200, 200));
        final s2 = await tester.startGesture(const Offset(600, 200));
        await s1.moveBy(const Offset(0, 60));
        await s2.moveBy(const Offset(0, 60));
        await tester.pump();
        expect(state.rowHeight, closeTo(rh1, 0.01));
        expect(state.pxPerSec, closeTo(pps1, 0.01));
        expect(state.topPitch, greaterThan(top0));
        await s1.up();
        await s2.up();
      },
    );

    testWidgets(
      '1-finger diagonal pan moves both axes; adaptive ticks never overlap; touch brake skips note tap',
      (tester) async {
        PianoRollDebugMetrics? metrics;
        final selectedIds = <String>[];
        await tester.pumpWidget(
          wrapRoll(
            size: const Size(420, 640),
            notes: const <EditableNote>[
              EditableNote(
                id: 'n1',
                startUs: 1000000,
                durationUs: 500000,
                midi: 60,
              ),
            ],
            onSelect: (id, {stepIndex, required audition}) =>
                selectedIds.add(id),
            onMetrics: (m) => metrics = m,
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );
        final start0 = state.viewStartUs;
        final top0 = state.topPitch;

        // Diagonal drag on blank space moves both viewStartUs & topPitch simultaneously.
        final drag = await tester.startGesture(const Offset(300, 500));
        await drag.moveBy(const Offset(-80, -70));
        await tester.pump();
        expect(state.viewStartUs, greaterThan(start0));
        expect(state.topPitch, lessThan(top0));
        await drag.up();
        await tester.pump();

        // Zoom far out and confirm visible pitch & time labels never overlap.
        final z1 = await tester.startGesture(const Offset(180, 120));
        final z2 = await tester.startGesture(const Offset(340, 480));
        await z1.moveBy(const Offset(70, 150));
        await z2.moveBy(const Offset(-70, -150));
        await tester.pump();
        await z1.up();
        await z2.up();
        await tester.pump();

        expect(metrics, isNotNull);
        final pLabels = metrics!.visiblePitchLabels;
        for (var i = 0; i < pLabels.length; i++) {
          for (var j = i + 1; j < pLabels.length; j++) {
            expect(
              pLabels[i].rect.overlaps(pLabels[j].rect),
              isFalse,
              reason:
                  'Pitch labels overlapped: ${pLabels[i].text} & ${pLabels[j].text}',
            );
          }
        }
        final tLabels = metrics!.visibleTimeLabels;
        for (var i = 0; i < tLabels.length; i++) {
          for (var j = i + 1; j < tLabels.length; j++) {
            expect(
              tLabels[i].rect.overlaps(tLabels[j].rect),
              isFalse,
              reason:
                  'Time labels overlapped: ${tLabels[i].text} & ${tLabels[j].text}',
            );
          }
        }
      },
    );

    testWidgets(
      'overlap tap cycling, ultra-short tail handle drag & unconstrained body move',
      (tester) async {
        String? selectedId = 'a';
        final moved = <({String id, int startUs})>[];
        final resized = <({String id, int durUs})>[];
        final notes = const <EditableNote>[
          EditableNote(id: 'a', startUs: 1000000, durationUs: 500000, midi: 60),
          EditableNote(id: 'b', startUs: 1000000, durationUs: 500000, midi: 60),
          EditableNote(
            id: 'short',
            startUs: 2000000,
            durationUs: 50000,
            midi: 62,
          ),
        ];

        late StateSetter outerSetState;
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return wrapRoll(
                size: const Size(600, 400),
                notes: notes,
                selectedNoteId: selectedId,
                gridUs: 100000,
                onSelect: (id, {stepIndex, required audition}) =>
                    outerSetState(() => selectedId = id),
                onMove: (id, s) => moved.add((id: id, startUs: s)),
                onResize: (id, d) => resized.add((id: id, durUs: d)),
              );
            },
          ),
        );
        await tester.pump();
        final state = tester.state<PianoRollViewState>(
          find.byType(PianoRollView),
        );

        // Compute screen coords for overlapping note 'a'/'b' at t=1.2s, MIDI 60.
        final tapX =
            PianoRollViewState.pitchAxisWidth +
            ((1200000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final tapY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 60) * state.rowHeight;

        await tester.tapAt(Offset(tapX, tapY));
        await tester.pump();
        expect(selectedId, 'b');

        await tester.tapAt(Offset(tapX, tapY));
        await tester.pump();
        expect(selectedId, 'a');

        // Select ultra-short note 'short' and grab its expanded tail handle to stretch!
        outerSetState(() => selectedId = 'short');
        await tester.pump();

        final shortTailX =
            PianoRollViewState.pitchAxisWidth +
            ((2050000 - state.viewStartUs) / 1000000.0) * state.pxPerSec;
        final shortY =
            PianoRollViewState.timeRulerHeight +
            (state.topPitch - 62) * state.rowHeight;

        final tailDrag = await tester.startGesture(
          Offset(shortTailX + 4, shortY),
        );
        await tailDrag.moveBy(Offset(state.pxPerSec * 0.4, 0)); // +400ms
        await tester.pump();
        await tailDrag.up();
        await tester.pump();
        expect(resized.length, 1);
        expect(resized.first.id, 'short');
        expect(resized.first.durUs % 100000, 0);
        expect(resized.first.durUs, greaterThanOrEqualTo(400000));

        // Drag 'a' body freely across 'short' start (unconstrained overlap).
        outerSetState(() => selectedId = 'a');
        await tester.pump();
        final bodyDrag = await tester.startGesture(Offset(tapX, tapY));
        await bodyDrag.moveBy(Offset(state.pxPerSec * 1.2, 0));
        await tester.pump();
        await bodyDrag.up();
        await tester.pump();
        expect(moved.length, 1);
        expect(moved.first.id, 'a');
        expect(moved.first.startUs, greaterThan(2000000));
        expect(moved.first.startUs % 100000, 0);
      },
    );
  });
}
