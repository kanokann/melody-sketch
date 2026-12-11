import 'dart:io';

import 'package:melody_sketch_md3/core/midi.dart';
import 'package:melody_sketch_md3/core/model.dart';

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args.first : 'build/verify_fixture.mid';
  double uForMidi(double midi) => 0.5 + (midi - 60.0) / 24.0;

  final take = OriginalTake(
    centerMidi: 60,
    octaves: 2.0,
    touchMode: TouchMode.glide,
    liveMonitorEnabled: true,
    totalRecordedDurationUs: 2000000,
    notes: <RawRecordedNote>[
      RawRecordedNote(
        id: 'g1',
        rawStartUs: 0,
        rawDurationUs: 900000,
        rawNormalizedY: uForMidi(60),
        initialEstimatedMidi: 60,
        pitchCurve: <PitchCurvePoint>[
          PitchCurvePoint(offsetUs: 0, normalizedY: uForMidi(60)),
          PitchCurvePoint(offsetUs: 300000, normalizedY: uForMidi(62)),
          PitchCurvePoint(offsetUs: 600000, normalizedY: uForMidi(64)),
        ],
      ),
    ],
  );

  final project = SketchProject(
    id: 'jvm_verify',
    title: 'JVM MIDI Verify',
    createdAtMs: 1,
    updatedAtMs: 2,
    originalTake: take,
    notes: const <EditableNote>[
      EditableNote(
        id: 'n1',
        sourceRawId: 'g1',
        startUs: 1000000,
        durationUs: 900000,
        midi: 60,
      ),
      // Overlapping identical MIDI 60 note ending before first note finishes
      EditableNote(
        id: 'n2',
        startUs: 1050000,
        durationUs: 200000,
        midi: 60,
      ),
      EditableNote(
        id: 'n3',
        startUs: 2000000,
        durationUs: 400000,
        midi: 67,
      ),
    ],
  );

  final bytes = MidiEncoder.encodeProject(project);
  MidiVerifier.parseAndVerify(bytes);
  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsBytesSync(bytes);
  stdout.writeln('Wrote ${bytes.length} MIDI bytes to $outPath');
}
