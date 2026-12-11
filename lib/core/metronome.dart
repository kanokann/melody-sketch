import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'platform_bridge.dart';
import 'recorder.dart';

class MetronomeController extends ChangeNotifier {
  MetronomeController({
    required this.bridge,
    int initialBpm = 120,
    MetronomePattern initialPattern = MetronomePattern.fourFour,
    double initialVolume = 0.75,
    MonotonicClock? clock,
  }) : _bpm = initialBpm.clamp(minBpm, maxBpm),
       _pattern = initialPattern,
       _volume = initialVolume.clamp(0.0, 1.0),
       _clock = clock ?? StopwatchMonotonicClock();

  static const int minBpm = 40;
  static const int maxBpm = 240;

  final MelodyPlatformBridge bridge;
  final MonotonicClock _clock;

  bool _isRunning = false;
  int _bpm;
  MetronomePattern _pattern;
  double _volume;
  int _beatIndex = -1;
  int _expectedNextTickUs = 0;
  Timer? _timer;

  bool get isRunning => _isRunning;
  int get bpm => _bpm;
  MetronomePattern get pattern => _pattern;
  double get volume => _volume;
  int get currentBeatIndex => _beatIndex;
  int get beatIntervalUs => (60000000 / _bpm).round();

  void start() {
    if (_isRunning) return;
    _isRunning = true;
    _beatIndex = 0;
    bridge.metronomeClick(accent: true, volume: _volume);
    final interval = beatIntervalUs;
    _expectedNextTickUs = _clock.nowUs() + interval;
    _timer?.cancel();
    _timer = Timer(Duration(microseconds: interval), _onTick);
    notifyListeners();
  }

  void _onTick() {
    if (!_isRunning) return;
    _beatIndex = (_beatIndex + 1) % _pattern.beatsPerBar;
    bridge.metronomeClick(accent: _beatIndex == 0, volume: _volume);

    final nowUs = _clock.nowUs();
    final interval = beatIntervalUs;
    final int delayUs;
    if (nowUs >= _expectedNextTickUs - 10000) {
      _expectedNextTickUs += interval;
      if (_expectedNextTickUs <= nowUs) {
        _expectedNextTickUs = nowUs + interval;
      }
      delayUs = math.max(1000, _expectedNextTickUs - nowUs);
    } else {
      _expectedNextTickUs = nowUs + interval;
      delayUs = interval;
    }
    _timer = Timer(Duration(microseconds: delayUs), _onTick);
    notifyListeners();
  }

  void stop() {
    if (!_isRunning && _beatIndex == -1) return;
    _timer?.cancel();
    _timer = null;
    _isRunning = false;
    _beatIndex = -1;
    notifyListeners();
  }

  void toggle() {
    if (_isRunning) {
      stop();
    } else {
      start();
    }
  }

  void setBpm(int nextBpm) {
    final clamped = nextBpm.clamp(minBpm, maxBpm);
    if (clamped == _bpm) return;
    _bpm = clamped;
    if (_isRunning) {
      _timer?.cancel();
      final interval = beatIntervalUs;
      _expectedNextTickUs = _clock.nowUs() + interval;
      _timer = Timer(Duration(microseconds: interval), _onTick);
    }
    notifyListeners();
  }

  void setPattern(MetronomePattern nextPattern) {
    if (nextPattern == _pattern) return;
    _pattern = nextPattern;
    if (_isRunning && _beatIndex >= _pattern.beatsPerBar) {
      _beatIndex = _beatIndex % _pattern.beatsPerBar;
    }
    notifyListeners();
  }

  void setVolume(double nextVolume) {
    final clamped = nextVolume.clamp(0.0, 1.0);
    if ((clamped - _volume).abs() < 1e-6) return;
    _volume = clamped;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _isRunning = false;
    super.dispose();
  }
}
