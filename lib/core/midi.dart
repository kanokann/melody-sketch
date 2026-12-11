import 'dart:typed_data';

import 'model.dart';
import 'pitch_utils.dart';
import 'step_pitch.dart';

class MidiNoteSpan {
  const MidiNoteSpan({
    required this.startTick,
    required this.endTick,
    required this.midi,
    required this.trackIndex,
    required this.channel,
  });

  final int startTick;
  final int endTick;
  final int midi;
  final int trackIndex;
  final int channel;
}

class _RawMidiEvent {
  const _RawMidiEvent({
    required this.tick,
    required this.isNoteOn,
    required this.channel,
    required this.midi,
    required this.velocity,
  });

  final int tick;
  final bool isNoteOn;
  final int channel;
  final int midi;
  final int velocity;
}

class MidiEncoder {
  static const int ppq = 960;
  static const int bpm = 120;
  static const int tempoUsPerQuarter = 500000; // 60,000,000 / 120
  static const List<int> melodicChannels = <int>[
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    10,
    11,
    12,
    13,
    14,
    15,
  ]; // Channel 9 (GM percussion) skipped

  static int usToTicks(int timeUs) {
    if (timeUs <= 0) return 0;
    return ((timeUs * ppq * bpm) / 60000000.0).round();
  }

  static Uint8List encodeProject(SketchProject project) {
    final spans = <({int startTick, int endTick, int midi})>[];
    for (final note in project.notes) {
      final steps = resolveNotePitchSteps(note, project.originalTake);
      for (final seg in steps) {
        if (isOutOfPianoRange(seg.midi)) continue;
        final sTick = usToTicks(note.startUs + seg.startOffsetUs);
        final rawEnd = usToTicks(note.startUs + seg.endOffsetUs);
        final eTick = rawEnd <= sTick ? sTick + 1 : rawEnd;
        spans.add((startTick: sTick, endTick: eTick, midi: seg.midi));
      }
    }

    spans.sort((a, b) {
      final s = a.startTick.compareTo(b.startTick);
      if (s != 0) return s;
      final m = a.midi.compareTo(b.midi);
      if (m != 0) return m;
      return a.endTick.compareTo(b.endTick);
    });

    // Allocate (portIndex, channel) avoiding active same-pitch collision on the same channel.
    // Track active endTick per (port, ch, midi).
    final activeEndBySlot = <int, Map<int, int>>{};
    final eventsByPort = <int, List<_RawMidiEvent>>{0: <_RawMidiEvent>[]};

    for (final span in spans) {
      var placed = false;
      var port = 0;
      while (!placed) {
        for (final ch in melodicChannels) {
          final key = (port << 4) | ch;
          final pitchMap = activeEndBySlot.putIfAbsent(key, () => <int, int>{});
          final activeUntil = pitchMap[span.midi] ?? -1;
          if (activeUntil <= span.startTick) {
            pitchMap[span.midi] = span.endTick;
            final list = eventsByPort.putIfAbsent(
              port,
              () => <_RawMidiEvent>[],
            );
            list.add(
              _RawMidiEvent(
                tick: span.startTick,
                isNoteOn: true,
                channel: ch,
                midi: span.midi,
                velocity: 96,
              ),
            );
            list.add(
              _RawMidiEvent(
                tick: span.endTick,
                isNoteOn: false,
                channel: ch,
                midi: span.midi,
                velocity: 0,
              ),
            );
            placed = true;
            break;
          }
        }
        if (!placed) {
          port++;
        }
      }
    }

    final portCount = eventsByPort.keys.length;
    final format = portCount > 1 ? 1 : 0;
    final out = BytesBuilder();

    // MThd header (6 bytes payload)
    out.add(<int>[0x4D, 0x54, 0x68, 0x64]);
    out.add(_u32(6));
    out.add(_u16(format));
    out.add(_u16(portCount));
    out.add(_u16(ppq));

    final sortedPorts = eventsByPort.keys.toList()..sort();
    for (final port in sortedPorts) {
      final trackBytes = BytesBuilder();
      if (port == 0) {
        // Tempo Meta Event at tick 0: FF 51 03 07 A1 20
        trackBytes.add(encodeVlq(0));
        trackBytes.add(<int>[0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]);
      }
      if (portCount > 1) {
        // MIDI Port Meta Event: FF 21 01 <port>
        trackBytes.add(encodeVlq(0));
        trackBytes.add(<int>[0xFF, 0x21, 0x01, port & 0x7F]);
      }

      final evs = eventsByPort[port]!;
      evs.sort((a, b) {
        final t = a.tick.compareTo(b.tick);
        if (t != 0) return t;
        // CRITICAL: Note Off strictly before Note On at equal ticks.
        if (a.isNoteOn != b.isNoteOn) {
          return a.isNoteOn ? 1 : -1;
        }
        final chCmp = a.channel.compareTo(b.channel);
        if (chCmp != 0) return chCmp;
        return a.midi.compareTo(b.midi);
      });

      var prevTick = 0;
      for (final ev in evs) {
        final delta = ev.tick - prevTick;
        prevTick = ev.tick;
        trackBytes.add(encodeVlq(delta));
        final status = (ev.isNoteOn ? 0x90 : 0x80) | (ev.channel & 0x0F);
        trackBytes.add(<int>[status, ev.midi & 0x7F, ev.velocity & 0x7F]);
      }

      // End of Track: FF 2F 00
      trackBytes.add(encodeVlq(0));
      trackBytes.add(<int>[0xFF, 0x2F, 0x00]);

      final payload = trackBytes.toBytes();
      out.add(<int>[0x4D, 0x54, 0x72, 0x6B]);
      out.add(_u32(payload.length));
      out.add(payload);
    }

    return out.toBytes();
  }

  static List<int> encodeVlq(int value) {
    if (value < 0) throw ArgumentError('Negative VLQ: $value');
    var v = value;
    final bytes = <int>[v & 0x7F];
    v >>= 7;
    while (v > 0) {
      bytes.add((v & 0x7F) | 0x80);
      v >>= 7;
    }
    return bytes.reversed.toList(growable: false);
  }

  static List<int> _u16(int v) => <int>[(v >> 8) & 0xFF, v & 0xFF];
  static List<int> _u32(int v) => <int>[
    (v >> 24) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 8) & 0xFF,
    v & 0xFF,
  ];
}

class MidiVerificationResult {
  const MidiVerificationResult({
    required this.format,
    required this.trackCount,
    required this.ppq,
    required this.spans,
  });

  final int format;
  final int trackCount;
  final int ppq;
  final List<MidiNoteSpan> spans;
}

/// Independent SMF binary parser verifying structural integrity and 100% NoteOn/NoteOff pairing.
class MidiVerifier {
  static MidiVerificationResult parseAndVerify(Uint8List data) {
    if (data.length < 14) {
      throw const FormatException('MIDI 文件长度不足');
    }
    if (data[0] != 0x4D ||
        data[1] != 0x54 ||
        data[2] != 0x68 ||
        data[3] != 0x64) {
      throw const FormatException('缺少 MThd 头');
    }
    final hdrLen = _readU32(data, 4);
    if (hdrLen != 6) throw FormatException('MThd 长度异常: $hdrLen');
    final format = _readU16(data, 8);
    final ntrks = _readU16(data, 10);
    final ppq = _readU16(data, 12);

    var pos = 8 + hdrLen;
    final spans = <MidiNoteSpan>[];

    for (var track = 0; track < ntrks; track++) {
      if (pos + 8 > data.length) throw const FormatException('轨道头截断');
      if (data[pos] != 0x4D ||
          data[pos + 1] != 0x54 ||
          data[pos + 2] != 0x72 ||
          data[pos + 3] != 0x6B) {
        throw FormatException('第 $track 轨缺少 MTrk');
      }
      final trkLen = _readU32(data, pos + 4);
      final trkStart = pos + 8;
      final trkEnd = trkStart + trkLen;
      if (trkEnd > data.length) throw const FormatException('MTrk 越界');

      var p = trkStart;
      var absTick = 0;
      var runningStatus = 0;
      var sawEndOfTrack = false;
      final openNotes = <int, int>{}; // (ch << 8 | midi) -> startTick

      while (p < trkEnd) {
        final vlq = _readVlq(data, p, trkEnd);
        absTick += vlq.value;
        p = vlq.nextPos;
        if (p >= trkEnd) throw const FormatException('MIDI 事件截断');

        var status = data[p];
        if ((status & 0x80) != 0) {
          p++;
          if (status < 0xF0) runningStatus = status;
        } else {
          if (runningStatus == 0) {
            throw const FormatException('无 Running Status');
          }
          status = runningStatus;
        }

        if (status == 0xFF) {
          final metaType = data[p++];
          final lenRes = _readVlq(data, p, trkEnd);
          p = lenRes.nextPos + lenRes.value;
          if (metaType == 0x2F) {
            sawEndOfTrack = true;
          }
        } else if (status == 0xF0 || status == 0xF7) {
          final lenRes = _readVlq(data, p, trkEnd);
          p = lenRes.nextPos + lenRes.value;
        } else {
          final msgType = status & 0xF0;
          final channel = status & 0x0F;
          final data1 = data[p++];
          final hasTwoDataBytes = msgType != 0xC0 && msgType != 0xD0;
          final data2 = hasTwoDataBytes ? data[p++] : 0;

          if (msgType == 0x90 && data2 > 0) {
            if (channel == 9) {
              throw const FormatException('严禁使用 GM 打击乐通道 10 (index 9)');
            }
            final key = (channel << 8) | data1;
            if (openNotes.containsKey(key)) {
              throw FormatException(
                '同通道同音高并发重入未闭合: ch=$channel midi=$data1 tick=$absTick',
              );
            }
            openNotes[key] = absTick;
          } else if (msgType == 0x80 || (msgType == 0x90 && data2 == 0)) {
            final key = (channel << 8) | data1;
            final startTick = openNotes.remove(key);
            if (startTick == null) {
              throw FormatException(
                '孤立 NoteOff 无匹配 NoteOn: ch=$channel midi=$data1 tick=$absTick',
              );
            }
            spans.add(
              MidiNoteSpan(
                startTick: startTick,
                endTick: absTick,
                midi: data1,
                trackIndex: track,
                channel: channel,
              ),
            );
          }
        }
      }

      if (!sawEndOfTrack) throw FormatException('第 $track 轨缺少 End of Track');
      if (openNotes.isNotEmpty) {
        throw FormatException('第 $track 轨存在未闭合音符: ${openNotes.keys}');
      }
      pos = trkEnd;
    }

    return MidiVerificationResult(
      format: format,
      trackCount: ntrks,
      ppq: ppq,
      spans: spans,
    );
  }

  static int _readU16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
  static int _readU32(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static ({int value, int nextPos}) _readVlq(Uint8List b, int o, int limit) {
    var val = 0;
    var p = o;
    for (var i = 0; i < 4; i++) {
      if (p >= limit) throw const FormatException('VLQ 越界');
      final byte = b[p++];
      val = (val << 7) | (byte & 0x7F);
      if ((byte & 0x80) == 0) {
        return (value: val, nextPos: p);
      }
    }
    throw const FormatException('VLQ 超过 4 字节');
  }
}
