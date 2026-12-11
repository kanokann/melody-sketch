import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melody_sketch_md3/core/model.dart';
import 'package:melody_sketch_md3/core/store.dart';

void main() {
  group('Atomic persistence, preferences isolation & corruption handling', () {
    late Directory tmpDir;
    late SketchStore store;

    setUp(() async {
      tmpDir = await Directory.systemTemp.createTemp('melody_store_test_');
      store = await SketchStore.open(directory: tmpDir);
    });

    tearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test('changing GlobalPreferences never alters existing projects', () async {
      final take = OriginalTake(
        centerMidi: 60,
        octaves: 3.0,
        touchMode: TouchMode.glide,
        liveMonitorEnabled: false,
        totalRecordedDurationUs: 500000,
        notes: <RawRecordedNote>[
          RawRecordedNote(
            id: '1',
            rawStartUs: 0,
            rawDurationUs: 500000,
            rawNormalizedY: 0.5,
            initialEstimatedMidi: 60,
          ),
        ],
      );
      final proj = SketchProject.fromTake(
        id: 'existing',
        title: 'Existing',
        createdAtMs: 1000,
        updatedAtMs: 2000,
        take: take,
      );
      await store.saveProject(proj);

      await store.savePreferences(
        const GlobalPreferences(
          defaultOctaves: 1.5,
          defaultTouchMode: TouchMode.fixed,
          defaultLiveMonitor: true,
        ),
      );

      final loaded = await store.listProjects();
      expect(loaded.projects.length, 1);
      expect(loaded.projects.first.originalTake.octaves, 3.0);
      expect(loaded.projects.first.originalTake.touchMode, TouchMode.glide);
      expect(loaded.projects.first.originalTake.liveMonitorEnabled, isFalse);
    });

    test('corrupted JSON and incompatible schema files are reported without deletion', () async {
      final validTake = OriginalTake(
        centerMidi: 60,
        octaves: 2.0,
        touchMode: TouchMode.fixed,
        liveMonitorEnabled: true,
        totalRecordedDurationUs: 200000,
        notes: const <RawRecordedNote>[],
      );
      await store.saveProject(
        SketchProject.fromTake(
          id: 'good',
          title: 'Good',
          createdAtMs: 1000,
          updatedAtMs: 2000,
          take: validTake,
        ),
      );

      final broken = File('${tmpDir.path}/sketch_broken.json');
      await broken.writeAsString('{invalid json');

      final futureSchema = File('${tmpDir.path}/sketch_future.json');
      await futureSchema.writeAsString('{"schemaVersion": 999, "id": "f"}');

      final res = await store.listProjects();
      expect(res.projects.length, 1);
      expect(res.projects.first.id, 'good');
      expect(res.corruptedFiles.length, 2);
      expect(await broken.exists(), isTrue);
      expect(await futureSchema.exists(), isTrue);
    });

    test(
      'originalTake remains immutable after editor edits and reloads',
      () async {
        final take = OriginalTake(
          centerMidi: 60,
          octaves: 2.0,
          touchMode: TouchMode.fixed,
          liveMonitorEnabled: true,
          totalRecordedDurationUs: 400000,
          notes: <RawRecordedNote>[
            RawRecordedNote(
              id: 'r1',
              rawStartUs: 0,
              rawDurationUs: 300000,
              rawNormalizedY: 0.5,
              initialEstimatedMidi: 60,
            ),
          ],
        );
        final proj = SketchProject.fromTake(
          id: 'keep_raw',
          title: 'Keep Raw',
          createdAtMs: 100,
          updatedAtMs: 200,
          take: take,
        );
        final edited = proj.copyWith(
          notes: <EditableNote>[
            proj.notes.first.copyWith(
              startUs: 2500000,
              durationUs: 800000,
              midi: 67,
              pitchConfirmed: true,
              timeEdited: true,
            ),
          ],
        );
        await store.saveProject(edited);

        final reloaded = (await store.listProjects()).projects.first;
        expect(reloaded.originalTake.notes.first.rawStartUs, 0);
        expect(reloaded.originalTake.notes.first.rawDurationUs, 300000);
        expect(reloaded.originalTake.notes.first.initialEstimatedMidi, 60);
        expect(reloaded.notes.first.startUs, 2500000);
        expect(reloaded.notes.first.midi, 67);
      },
    );
  });
}
