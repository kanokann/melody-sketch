const int kPianoMinMidi = 21;
const int kPianoMaxMidi = 108;
const int kMinUnboundedMidi = -240;
const int kMaxUnboundedMidi = 360;

const List<String> _noteNames = <String>[
  'C',
  'C♯',
  'D',
  'D♯',
  'E',
  'F',
  'F♯',
  'G',
  'G♯',
  'A',
  'A♯',
  'B',
];

bool isOutOfPianoRange(int midi) =>
    midi < kPianoMinMidi || midi > kPianoMaxMidi;

bool isHighOutOfPianoRange(int midi) => midi > kPianoMaxMidi;

bool isLowOutOfPianoRange(int midi) => midi < kPianoMinMidi;

String formatNotePitchLabel(int midi, {bool english = false}) {
  if (midi > kPianoMaxMidi) {
    return english
        ? 'Out+${midi - kPianoMaxMidi}'
        : '超出+${midi - kPianoMaxMidi}';
  }
  if (midi < kPianoMinMidi) {
    return english
        ? 'Out-${kPianoMinMidi - midi}'
        : '超出-${kPianoMinMidi - midi}';
  }
  return midiToName(midi);
}

double normalizedHeight(double y, double height) {
  if (height <= 0) return 0.5;
  return (1.0 - y / height).clamp(0.0, 1.0);
}

double continuousMidi(
  double normalizedY, {
  required int centerMidi,
  required int rangeSemitones,
  double anchorNormalizedY = 0.5,
}) {
  return centerMidi + (normalizedY - anchorNormalizedY) * rangeSemitones;
}

int snapToNearestWhiteMidi(num contMidi) {
  final rounded = contMidi.round();
  if (!isBlackKeyMidi(rounded)) {
    return rounded.clamp(kMinUnboundedMidi, kMaxUnboundedMidi);
  }
  final lower = rounded - 1;
  final upper = rounded + 1;
  final chosen = (contMidi - lower).abs() <= (upper - contMidi).abs()
      ? lower
      : upper;
  return chosen.clamp(kMinUnboundedMidi, kMaxUnboundedMidi);
}

int nextWhiteMidiUp(int midi) {
  var next = midi + 1;
  if (isBlackKeyMidi(next)) {
    next += 1;
  }
  return next.clamp(kMinUnboundedMidi, kMaxUnboundedMidi);
}

int nextWhiteMidiDown(int midi) {
  var prev = midi - 1;
  if (isBlackKeyMidi(prev)) {
    prev -= 1;
  }
  return prev.clamp(kMinUnboundedMidi, kMaxUnboundedMidi);
}

int estimateMidi(
  double normalizedY, {
  required int centerMidi,
  required int rangeSemitones,
  double anchorNormalizedY = 0.5,
  bool includeBlackKeys = true,
}) {
  final cont = continuousMidi(
    normalizedY,
    centerMidi: centerMidi,
    rangeSemitones: rangeSemitones,
    anchorNormalizedY: anchorNormalizedY,
  );
  if (includeBlackKeys) {
    return cont.round().clamp(kMinUnboundedMidi, kMaxUnboundedMidi);
  }
  return snapToNearestWhiteMidi(cont);
}

double normalizedYForMidi(
  num midi, {
  required int centerMidi,
  required int rangeSemitones,
  double anchorNormalizedY = 0.5,
}) {
  if (rangeSemitones <= 0) return anchorNormalizedY;
  return (anchorNormalizedY + (midi - centerMidi) / rangeSemitones).clamp(
    0.0,
    1.0,
  );
}

String midiToName(int midi) {
  final clamped = midi.clamp(0, 127);
  final name = _noteNames[clamped % 12];
  final octave = (clamped ~/ 12) - 1;
  return '$name$octave';
}

bool isBlackKeyMidi(int midi) {
  switch (((midi % 12) + 12) % 12) {
    case 1:
    case 3:
    case 6:
    case 8:
    case 10:
      return true;
    default:
      return false;
  }
}
