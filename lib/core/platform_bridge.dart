import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

enum MidiExportStatus { saved, cancelled }

class MidiExportResult {
  const MidiExportResult({required this.status, this.uri});
  final MidiExportStatus status;
  final String? uri;
}

abstract class MelodyPlatformBridge {
  Future<String> getStorageDir();
  Future<void> setKeepScreenOn(bool enabled);
  Future<void> noteOn(int voiceId, int midi, {double velocity = 0.9});
  Future<void> switchVoice(int voiceId, int midi, {double velocity = 0.9});
  Future<void> beepOn(int voiceId);
  Future<void> metronomeClick({required bool accent, double volume = 0.75});
  Future<void> noteOff(int voiceId);
  Future<void> hardStop();
  Future<MidiExportResult> exportMidi({
    required String suggestedName,
    required Uint8List bytes,
  });
  Stream<void> get onAudioFocusLost;
}

class MethodChannelPlatformBridge implements MelodyPlatformBridge {
  MethodChannelPlatformBridge() {
    _channel.setMethodCallHandler(_handleCall);
  }

  static const MethodChannel _channel = MethodChannel(
    'dev.melodysketch.md3/platform',
  );
  final StreamController<void> _focusLostController =
      StreamController<void>.broadcast();

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method == 'onAudioFocusLost') {
      if (!_focusLostController.isClosed) {
        _focusLostController.add(null);
      }
    }
    return null;
  }

  @override
  Stream<void> get onAudioFocusLost => _focusLostController.stream;

  @override
  Future<String> getStorageDir() async {
    try {
      final path = await _channel.invokeMethod<String>('getStorageDir');
      if (path != null && path.isNotEmpty) return path;
    } on MissingPluginException {
      // Fallback for headless/desktop test environments.
    }
    final fallback = Directory(
      '${Directory.systemTemp.path}/melody_sketch_md3',
    );
    if (!fallback.existsSync()) fallback.createSync(recursive: true);
    return fallback.path;
  }

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', <String, Object?>{
        'enabled': enabled,
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> noteOn(int voiceId, int midi, {double velocity = 0.9}) async {
    try {
      await _channel.invokeMethod<void>('noteOn', <String, Object?>{
        'voiceId': voiceId,
        'midi': midi,
        'velocity': velocity,
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> switchVoice(
    int voiceId,
    int midi, {
    double velocity = 0.9,
  }) async {
    try {
      await _channel.invokeMethod<void>('switchVoice', <String, Object?>{
        'voiceId': voiceId,
        'midi': midi,
        'velocity': velocity,
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> beepOn(int voiceId) async {
    try {
      await _channel.invokeMethod<void>('beepOn', <String, Object?>{
        'voiceId': voiceId,
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> metronomeClick({
    required bool accent,
    double volume = 0.75,
  }) async {
    try {
      await _channel.invokeMethod<void>('metronomeClick', <String, Object?>{
        'accent': accent,
        'volume': volume.clamp(0.0, 1.0),
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> noteOff(int voiceId) async {
    try {
      await _channel.invokeMethod<void>('noteOff', <String, Object?>{
        'voiceId': voiceId,
      });
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<void> hardStop() async {
    try {
      await _channel.invokeMethod<void>('hardStop');
    } on MissingPluginException {
      // No-op outside Android embedder.
    }
  }

  @override
  Future<MidiExportResult> exportMidi({
    required String suggestedName,
    required Uint8List bytes,
  }) async {
    final map = await _channel.invokeMapMethod<String, Object?>(
      'exportMidi',
      <String, Object?>{'suggestedName': suggestedName, 'bytes': bytes},
    );
    if (map == null || map['status'] == 'cancelled') {
      return const MidiExportResult(status: MidiExportStatus.cancelled);
    }
    return MidiExportResult(
      status: MidiExportStatus.saved,
      uri: map['uri'] as String?,
    );
  }
}

class AudioCommandRecord {
  const AudioCommandRecord(this.type, this.voiceId, [this.midi]);
  final String type;
  final int voiceId;
  final int? midi;

  @override
  bool operator ==(Object other) =>
      other is AudioCommandRecord &&
      other.type == type &&
      other.voiceId == voiceId &&
      other.midi == midi;

  @override
  int get hashCode => Object.hash(type, voiceId, midi);

  @override
  String toString() => '$type(v=$voiceId, m=$midi)';
}

class FakePlatformBridge implements MelodyPlatformBridge {
  FakePlatformBridge({this.storageDir = '/tmp/melody_sketch_fake'});

  String storageDir;
  bool keepScreenOn = false;
  final List<AudioCommandRecord> audioLog = <AudioCommandRecord>[];
  final List<({bool accent, double volume})> metronomeLog =
      <({bool accent, double volume})>[];
  final List<({int voiceId, int midi, double velocity})> noteOnVelocityLog =
      <({int voiceId, int midi, double velocity})>[];
  MidiExportResult nextExportResult = const MidiExportResult(
    status: MidiExportStatus.saved,
    uri: 'content://mock/melody.mid',
  );
  Uint8List? lastExportedBytes;
  String? lastExportedName;
  final StreamController<void> _focusController =
      StreamController<void>.broadcast();

  void emitFocusLost() {
    _focusController.add(null);
  }

  @override
  Stream<void> get onAudioFocusLost => _focusController.stream;

  @override
  Future<String> getStorageDir() async => storageDir;

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    keepScreenOn = enabled;
  }

  @override
  Future<void> noteOn(int voiceId, int midi, {double velocity = 0.9}) async {
    audioLog.add(AudioCommandRecord('noteOn', voiceId, midi));
    noteOnVelocityLog.add((voiceId: voiceId, midi: midi, velocity: velocity));
  }

  @override
  Future<void> switchVoice(
    int voiceId,
    int midi, {
    double velocity = 0.9,
  }) async {
    audioLog.add(AudioCommandRecord('switchVoice', voiceId, midi));
  }

  @override
  Future<void> beepOn(int voiceId) async {
    audioLog.add(AudioCommandRecord('beepOn', voiceId));
  }

  @override
  Future<void> metronomeClick({
    required bool accent,
    double volume = 0.75,
  }) async {
    audioLog.add(AudioCommandRecord('metronomeClick', -2, accent ? 1 : 0));
    metronomeLog.add((accent: accent, volume: volume));
  }

  @override
  Future<void> noteOff(int voiceId) async {
    audioLog.add(AudioCommandRecord('noteOff', voiceId));
  }

  @override
  Future<void> hardStop() async {
    audioLog.add(const AudioCommandRecord('hardStop', -1));
  }

  @override
  Future<MidiExportResult> exportMidi({
    required String suggestedName,
    required Uint8List bytes,
  }) async {
    lastExportedName = suggestedName;
    lastExportedBytes = Uint8List.fromList(bytes);
    return nextExportResult;
  }
}
