import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_strings.dart';
import '../core/editor_controller.dart';
import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../core/step_pitch.dart';
import '../ui/app_language_scope.dart';

class PianoRollDebugMetrics {
  const PianoRollDebugMetrics({
    required this.pxPerSec,
    required this.rowHeight,
    required this.viewStartUs,
    required this.topPitch,
    required this.pitchLabelStep,
    required this.timeStepUs,
    required this.visiblePitchLabels,
    required this.visibleTimeLabels,
  });

  final double pxPerSec;
  final double rowHeight;
  final double viewStartUs;
  final double topPitch;
  final int pitchLabelStep;
  final int timeStepUs;
  final List<({String text, Rect rect})> visiblePitchLabels;
  final List<({String text, Rect rect})> visibleTimeLabels;
}

class PianoRollView extends StatefulWidget {
  const PianoRollView({
    super.key,
    required this.notes,
    required this.originalTake,
    required this.selectedNoteId,
    this.selectedStepIndex,
    required this.referenceNoteId,
    required this.gridUs,
    required this.trackTotalDurationUs,
    required this.playbackPositionUs,
    required this.isPlaying,
    required this.onSelectNote,
    required this.onClearSelection,
    required this.onMoveNote,
    this.onMoveNoteWithPitch,
    required this.onResizeNote,
    required this.onResizeNoteStep,
    this.onDoubleTapNote,
    this.onSeekTimeUs,
    this.insertPointUs,
    this.onPickInsertPointUs,
    this.onMetricsChanged,
  });

  final List<EditableNote> notes;
  final OriginalTake? originalTake;
  final String? selectedNoteId;
  final int? selectedStepIndex;
  final String? referenceNoteId;
  final int gridUs;
  final int trackTotalDurationUs;
  final int playbackPositionUs;
  final bool isPlaying;
  final void Function(String noteId, {int? stepIndex, required bool audition})
  onSelectNote;
  final VoidCallback onClearSelection;
  final void Function(String noteId, int snappedStartUs) onMoveNote;
  final void Function(
    String noteId,
    int snappedStartUs,
    int targetMidi, {
    int? stepIndex,
  })?
  onMoveNoteWithPitch;
  final void Function(String noteId, int snappedDurationUs) onResizeNote;
  final void Function(String noteId, int stepIndex, int snappedStepDurationUs)
  onResizeNoteStep;
  final ValueChanged<String>? onDoubleTapNote;
  final ValueChanged<int>? onSeekTimeUs;
  final int? insertPointUs;
  final ValueChanged<int>? onPickInsertPointUs;
  final ValueChanged<PianoRollDebugMetrics>? onMetricsChanged;

  @override
  State<PianoRollView> createState() => PianoRollViewState();
}

enum _DragMode {
  none,
  pan1F,
  zoomPan2F,
  moveNote,
  resizeTail,
  resizeStep,
  rulerZoom,
  pitchZoom,
}

class _VelSample {
  const _VelSample(this.timeUs, this.pos);
  final int timeUs;
  final Offset pos;
}

class _HitSegment {
  const _HitSegment({
    required this.note,
    required this.stepIndex,
    required this.stepWidthPx,
    required this.isSingleStep,
    required this.distanceSq,
  });

  final EditableNote note;
  final int stepIndex;
  final double stepWidthPx;
  final bool isSingleStep;
  final double distanceSq;
}

class PianoRollViewState extends State<PianoRollView>
    with TickerProviderStateMixin {
  static const double pitchAxisWidth = 56.0;
  static const double timeRulerHeight = 30.0;
  static const double minPxPerSec = 24.0;
  static const double maxPxPerSec = 1200.0;
  static const double minRowHeight = 10.0;
  static const double maxRowHeight = 64.0;
  static const int defaultOutPadRows = 6;
  static const double _zoomDeadzonePx = 2.0;
  static const double _minRefSpanPx = 64.0;

  double _pxPerSec = 110.0;
  double _rowHeight = 26.0;
  double _viewStartUs = 0.0;
  double _topPitch = 72.5;
  bool _initialCentered = false;

  Size _lastCanvasSize = Size.zero;

  // Pointer & gesture state
  final Map<int, Offset> _activePointers = <int, Offset>{};
  _DragMode _dragMode = _DragMode.none;
  int? _primaryPointer;
  Offset? _downPos;
  Offset? _lastPos;
  bool _dragMoved = false;
  bool _consumedByInertiaBrake = false;
  bool _downOnSelectedWasWholeSelected = false;

  // Tap cycling & double-tap memory
  String? _lastOverlapTapKey;
  Offset? _lastTapPos;
  String? _lastTapNoteId;
  Timer? _doubleTapTimer;
  bool _firstTapWasWholeSelected = false;

  // 1-finger pan inertia state (monotonic clock)
  late final Ticker _inertiaTicker;
  late final Ticker _panClockTicker;
  int _panClockUs = 0;
  bool _inertiaActive = false;
  double _vxPxPerSec = 0.0;
  double _vyPxPerSec = 0.0;
  Duration _lastTickElapsed = Duration.zero;
  final List<_VelSample> _velHistory = <_VelSample>[];
  int _lastMoveClockUs = 0;

  // 2-finger zoom/pan anchor state
  int? _zoomLeftPtr;
  int? _zoomRightPtr;
  Offset _zoomLeft0 = Offset.zero;
  Offset _zoomRight0 = Offset.zero;
  double _zoomAnchorTimeUs = 0.0;
  double _zoomAnchorPitch = 60.0;
  double _zoomPxPerSec0 = 110.0;
  double _zoomRowHeight0 = 26.0;
  double _zoomRefSpanX = 64.0;
  double _zoomRefSpanY = 64.0;
  double _zoomYSign = 1.0;

  // Note move / tail / step resize preview state
  String? _editingNoteId;
  int? _editingStepIndex;
  int? _previewStartUs;
  int? _previewDurationUs;
  int? _previewStepDurationUs;
  int? _previewPitchMidi;
  int _origNoteStartUs = 0;
  int _origNoteDurationUs = 100000;
  int _origStepDurationUs = 100000;
  int _origEditMidi = 60;
  bool _canDragPitchIntoRange = false;
  int _frozenMaxTrackUs = 4000000;
  double _editDownTimeUs = 0.0;
  double _editDownY = 0.0;
  Timer? _edgeScrollTimer;

  double get pxPerSec => _pxPerSec;
  double get rowHeight => _rowHeight;
  double get viewStartUs => _viewStartUs;
  double get topPitch => _topPitch;

  Offset noteCenterInRoll(EditableNote note) {
    final x = pitchAxisWidth + _timeToX(note.startUs + note.durationUs ~/ 2);
    final y = timeRulerHeight + _pitchCenterY(displayPitchRow(note.midi));
    return Offset(x, y);
  }

  Offset noteTailInRoll(EditableNote note) {
    final x = pitchAxisWidth + _timeToX(note.endUs);
    final y = timeRulerHeight + _pitchCenterY(displayPitchRow(note.midi));
    return Offset(x, y);
  }

  void tutorialEnsureTopClearance({
    required int highestNoteMidi,
    double minClearanceRows = 4.0,
  }) {
    final desiredTop = highestNoteMidi + minClearanceRows;
    if (_topPitch < desiredTop) {
      setState(() {
        _topPitch = _clampTopPitch(desiredTop);
      });
    }
  }

  static double displayPitchRow(int midi) => midi.toDouble();

  ({int minRow, int maxRow}) _computeRowBounds([
    List<EditableNote>? sourceNotes,
  ]) {
    var minM = kPianoMinMidi - defaultOutPadRows;
    var maxM = kPianoMaxMidi + defaultOutPadRows;
    final list = sourceNotes ?? widget.notes;
    for (final n in list) {
      for (final s in resolveNotePitchSteps(n, widget.originalTake)) {
        if (s.midi - 2 < minM) minM = s.midi - 2;
        if (s.midi + 2 > maxM) maxM = s.midi + 2;
      }
    }
    return (
      minRow: minM.clamp(kMinUnboundedMidi, kPianoMinMidi - defaultOutPadRows),
      maxRow: maxM.clamp(kPianoMaxMidi + defaultOutPadRows, kMaxUnboundedMidi),
    );
  }

  @override
  void initState() {
    super.initState();
    _inertiaTicker = createTicker(_onInertiaTick);
    _panClockTicker = createTicker((elapsed) {
      _panClockUs = elapsed.inMicroseconds;
    });
  }

  @override
  void didUpdateWidget(covariant PianoRollView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying &&
        widget.playbackPositionUs != oldWidget.playbackPositionUs &&
        _dragMode == _DragMode.none &&
        !_inertiaActive) {
      _followPlayback();
    }
  }

  @override
  void dispose() {
    _stopInertia();
    _panClockTicker.dispose();
    _doubleTapTimer?.cancel();
    _edgeScrollTimer?.cancel();
    _inertiaTicker.dispose();
    super.dispose();
  }

  void _ensureInitialViewport(Size canvasSize) {
    if (_initialCentered || canvasSize.width <= 0 || canvasSize.height <= 0) {
      return;
    }
    _initialCentered = true;
    final bodyH = math.max(40.0, canvasSize.height - timeRulerHeight);
    final visibleRows = bodyH / _rowHeight;
    final bounds = _computeRowBounds();
    final notes = widget.notes;
    if (notes.isNotEmpty) {
      var minRow = bounds.maxRow.toDouble();
      var maxRow = bounds.minRow.toDouble();
      var minStart = notes.first.startUs;
      for (final n in notes) {
        final steps = resolveNotePitchSteps(n, widget.originalTake);
        for (final s in steps) {
          final r = displayPitchRow(s.midi);
          if (r < minRow) minRow = r;
          if (r > maxRow) maxRow = r;
        }
        if (n.startUs < minStart) minStart = n.startUs;
      }
      final midRow = (minRow + maxRow) / 2.0;
      _topPitch = _clampTopPitchValue(
        midRow + visibleRows / 2.0,
        bodyH: bodyH,
        rowHeight: _rowHeight,
        minRow: bounds.minRow,
        maxRow: bounds.maxRow,
      );
      _viewStartUs = math.max(0.0, minStart - 500000.0);
    } else {
      final center = displayPitchRow(
        widget.originalTake?.effectiveAnchorMidi ?? 60,
      );
      _topPitch = _clampTopPitchValue(
        center + visibleRows / 2.0,
        bodyH: bodyH,
        rowHeight: _rowHeight,
        minRow: bounds.minRow,
        maxRow: bounds.maxRow,
      );
      _viewStartUs = 0.0;
    }
  }

  void _followPlayback() {
    final bodyW = math.max(40.0, _lastCanvasSize.width - pitchAxisWidth);
    final playX = _timeToX(widget.playbackPositionUs);
    if (playX < 0 || playX > bodyW * 0.85) {
      final targetStart = math.max(
        0.0,
        widget.playbackPositionUs - (bodyW * 0.2 / _pxPerSec) * 1e6,
      );
      _viewStartUs = _clampViewStart(targetStart);
    }
  }

  double _bodyW() => math.max(40.0, _lastCanvasSize.width - pitchAxisWidth);
  double _bodyH() => math.max(40.0, _lastCanvasSize.height - timeRulerHeight);

  double _timeToX(int timeUs) {
    return ((timeUs - _viewStartUs) / 1000000.0) * _pxPerSec;
  }

  double _xToTimeUs(double x, {double? viewStartOverride, double? pxOverride}) {
    final vs = viewStartOverride ?? _viewStartUs;
    final pps = pxOverride ?? _pxPerSec;
    return vs + (x / pps) * 1000000.0;
  }

  double _pitchCenterY(
    num pitchRow, {
    double? topOverride,
    double? rowOverride,
  }) {
    final tp = topOverride ?? _topPitch;
    final rh = rowOverride ?? _rowHeight;
    return (tp - pitchRow) * rh;
  }

  double _clampViewStart(
    double candidate, {
    double? pxOverride,
    int? maxUsOverride,
  }) {
    final pps = pxOverride ?? _pxPerSec;
    final visibleUs = (_bodyW() / pps) * 1000000.0;
    final totalUs = (maxUsOverride ?? widget.trackTotalDurationUs).toDouble();
    final maxStart = math.max(0.0, totalUs - visibleUs * 0.5);
    return candidate.clamp(0.0, maxStart);
  }

  static double _clampTopPitchValue(
    double candidate, {
    required double bodyH,
    required double rowHeight,
    required int minRow,
    required int maxRow,
  }) {
    final visibleRows = bodyH / rowHeight;
    final maxTop = maxRow + 0.5;
    final minTop = math.min(
      maxTop,
      math.max(minRow + 0.5, (minRow - 0.5) + visibleRows),
    );
    return candidate.clamp(minTop, maxTop);
  }

  double _clampTopPitch(double candidate, {double? rowOverride}) {
    final bounds = _computeRowBounds();
    return _clampTopPitchValue(
      candidate,
      bodyH: _bodyH(),
      rowHeight: rowOverride ?? _rowHeight,
      minRow: bounds.minRow,
      maxRow: bounds.maxRow,
    );
  }

  bool _canSelectIndividualStep(double stepWidthPx) {
    return _rowHeight >= 18.0 &&
        _pxPerSec >= 85.0 &&
        (stepWidthPx >= 20.0 || _pxPerSec >= 500.0);
  }

  List<EditableNote> _displayNotesWithPreview() {
    if (_editingNoteId == null) return widget.notes;
    return widget.notes
        .map((n) {
          if (n.id != _editingNoteId) return n;
          var updated = n;
          if (_dragMode == _DragMode.resizeStep &&
              _editingStepIndex != null &&
              _previewStepDurationUs != null) {
            final steps = resolveNotePitchSteps(n, widget.originalTake);
            final k = _editingStepIndex!;
            if (steps.length > 1 && k >= 0 && k < steps.length) {
              final deltaDur = _previewStepDurationUs! - steps[k].durationUs;
              final newSteps = <PitchStepSegment>[];
              for (var i = 0; i < steps.length; i++) {
                final s = steps[i];
                if (i < k) {
                  newSteps.add(s);
                } else if (i == k) {
                  newSteps.add(
                    s.copyWith(
                      endOffsetUs: s.startOffsetUs + _previewStepDurationUs!,
                    ),
                  );
                } else {
                  newSteps.add(
                    PitchStepSegment(
                      startOffsetUs: s.startOffsetUs + deltaDur,
                      endOffsetUs: s.endOffsetUs + deltaDur,
                      midi: s.midi,
                    ),
                  );
                }
              }
              return updated.copyWith(
                durationUs: newSteps.last.endOffsetUs,
                customSteps: newSteps,
              );
            }
          }
          if (_dragMode == _DragMode.resizeTail && _previewDurationUs != null) {
            final steps = resolveNotePitchSteps(n, widget.originalTake);
            if (steps.length > 1) {
              final lastIdx = steps.length - 1;
              final newLastDur = math.max(
                widget.gridUs,
                _previewDurationUs! - steps[lastIdx].startOffsetUs,
              );
              final newSteps = List<PitchStepSegment>.from(steps);
              newSteps[lastIdx] = newSteps[lastIdx].copyWith(
                endOffsetUs: newSteps[lastIdx].startOffsetUs + newLastDur,
              );
              return updated.copyWith(
                durationUs: newSteps.last.endOffsetUs,
                customSteps: newSteps,
              );
            }
            return updated.copyWith(durationUs: _previewDurationUs!);
          }
          if (_dragMode == _DragMode.moveNote) {
            updated = updated.copyWith(startUs: _previewStartUs ?? n.startUs);
            if (_previewPitchMidi != null) {
              final pMidi = _previewPitchMidi!;
              final steps = resolveNotePitchSteps(updated, widget.originalTake);
              if (_editingStepIndex != null &&
                  steps.length > 1 &&
                  _editingStepIndex! >= 0 &&
                  _editingStepIndex! < steps.length) {
                final newSteps = List<PitchStepSegment>.from(steps);
                newSteps[_editingStepIndex!] = newSteps[_editingStepIndex!]
                    .copyWith(midi: pMidi);
                updated = updated.copyWith(
                  midi: newSteps.first.midi,
                  customSteps: newSteps,
                );
              } else {
                final delta = pMidi - updated.midi;
                updated = updated.copyWith(
                  midi: pMidi,
                  customSteps: steps
                      .map(
                        (s) => s.copyWith(
                          midi: (s.midi + delta).clamp(
                            kMinUnboundedMidi,
                            kMaxUnboundedMidi,
                          ),
                        ),
                      )
                      .toList(growable: false),
                );
              }
            }
            return updated;
          }
          return updated.copyWith(
            startUs: _previewStartUs ?? n.startUs,
            durationUs: _previewDurationUs ?? n.durationUs,
          );
        })
        .toList(growable: false);
  }

  List<_HitSegment> _hitTestNoteSegments(Offset bodyPos) {
    final notes = _displayNotesWithPreview();
    final hits = <_HitSegment>[];
    final yHalf = math.max(
      9.0,
      _rowHeight * 0.5 + math.min(6.0, _rowHeight * 0.2),
    );

    for (final note in notes) {
      final steps = resolveNotePitchSteps(note, widget.originalTake);
      final isSingle = steps.length == 1;
      _HitSegment? bestForNote;

      for (var i = 0; i < steps.length; i++) {
        final seg = steps[i];
        final sx0 = _timeToX(note.startUs + seg.startOffsetUs);
        final sx1 = _timeToX(note.startUs + seg.endOffsetUs);
        final drawW = math.max(4.0, sx1 - sx0);
        final xMin = sx0 - 4.0;
        final xMax = isSingle
            ? math.max(sx0 + 16.0, sx0 + drawW + 4.0)
            : (sx0 + drawW + 4.0);
        final yc = _pitchCenterY(displayPitchRow(seg.midi));
        final yTop = yc - yHalf;
        final yBot = yc + yHalf;

        if (bodyPos.dx >= xMin &&
            bodyPos.dx <= xMax &&
            bodyPos.dy >= yTop &&
            bodyPos.dy <= yBot) {
          final clampedX = bodyPos.dx.clamp(sx0, sx0 + drawW);
          final dx = bodyPos.dx - clampedX;
          final dy = bodyPos.dy - yc;
          final d2 = dx * dx + dy * dy;
          if (bestForNote == null || d2 < bestForNote.distanceSq) {
            bestForNote = _HitSegment(
              note: note,
              stepIndex: i,
              stepWidthPx: drawW,
              isSingleStep: isSingle,
              distanceSq: d2,
            );
          }
        }
      }

      // Check narrow vertical step connector lines between adjacent glide steps.
      if (bestForNote == null && steps.length > 1) {
        for (var i = 1; i < steps.length; i++) {
          final sx0 = _timeToX(note.startUs + steps[i].startOffsetUs);
          if ((bodyPos.dx - sx0).abs() <= 5.0) {
            final prevYc = _pitchCenterY(displayPitchRow(steps[i - 1].midi));
            final curYc = _pitchCenterY(displayPitchRow(steps[i].midi));
            final minY = math.min(prevYc, curYc) - 3.0;
            final maxY = math.max(prevYc, curYc) + 3.0;
            if (bodyPos.dy >= minY && bodyPos.dy <= maxY) {
              final dPrev = (bodyPos.dy - prevYc).abs();
              final dCur = (bodyPos.dy - curYc).abs();
              final chosenIdx = dCur <= dPrev ? i : i - 1;
              final seg = steps[chosenIdx];
              final segW = math.max(
                4.0,
                _timeToX(note.startUs + seg.endOffsetUs) -
                    _timeToX(note.startUs + seg.startOffsetUs),
              );
              final dx = bodyPos.dx - sx0;
              final dy = math.min(dPrev, dCur);
              bestForNote = _HitSegment(
                note: note,
                stepIndex: chosenIdx,
                stepWidthPx: segW,
                isSingleStep: false,
                distanceSq: dx * dx + dy * dy,
              );
              break;
            }
          }
        }
      }

      if (bestForNote != null) {
        hits.add(bestForNote);
      }
    }
    return hits;
  }

  ({int stepIndex, int stepDurationUs, int stepMidi})? _hitSelectedTailHandle(
    Offset bodyPos,
    EditableNote sel,
  ) {
    final steps = resolveNotePitchSteps(sel, widget.originalTake);
    final idx =
        (widget.selectedStepIndex != null &&
            widget.selectedStepIndex! >= 0 &&
            widget.selectedStepIndex! < steps.length)
        ? widget.selectedStepIndex!
        : (steps.length - 1);
    final targetSeg = steps[idx];
    final hx = _timeToX(sel.startUs + targetSeg.endOffsetUs);
    final hy = _pitchCenterY(displayPitchRow(targetSeg.midi));
    final halfY = math.max(16.0, _rowHeight * 0.62);
    if (bodyPos.dx >= hx - 10.0 &&
        bodyPos.dx <= hx + 18.0 &&
        bodyPos.dy >= hy - halfY &&
        bodyPos.dy <= hy + halfY) {
      return (
        stepIndex: idx,
        stepDurationUs: targetSeg.durationUs,
        stepMidi: targetSeg.midi,
      );
    }
    return null;
  }

  void _stopInertia() {
    if (_inertiaActive) {
      _inertiaActive = false;
      _inertiaTicker.stop();
    }
    _vxPxPerSec = 0.0;
    _vyPxPerSec = 0.0;
  }

  void _startPanClockIfNeeded() {
    _panClockUs = 0;
    if (!_panClockTicker.isActive) {
      _panClockTicker.start();
    }
  }

  void _stopPanClock() {
    if (_panClockTicker.isActive) {
      _panClockTicker.stop();
    }
  }

  int _monotonicEventUs(Duration eventTimeStamp) {
    if (eventTimeStamp != Duration.zero) {
      return eventTimeStamp.inMicroseconds;
    }
    return _panClockUs;
  }

  void _startInertiaIfEligible(Duration upTimeStamp) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return;
    }
    final nowUs = _monotonicEventUs(upTimeStamp);
    if (nowUs - _lastMoveClockUs > 65000) {
      return;
    }
    final recent = _velHistory
        .where((s) => nowUs - s.timeUs <= 90000)
        .toList(growable: false);
    if (recent.length < 2) return;
    final dtSec = (recent.last.timeUs - recent.first.timeUs) / 1000000.0;
    if (dtSec <= 0.008) return;
    final delta = recent.last.pos - recent.first.pos;
    final vx = (delta.dx / dtSec).clamp(-2600.0, 2600.0);
    final vy = (delta.dy / dtSec).clamp(-2600.0, 2600.0);
    if (math.sqrt(vx * vx + vy * vy) < 180.0) return;

    _vxPxPerSec = vx;
    _vyPxPerSec = vy;
    _lastTickElapsed = Duration.zero;
    _inertiaActive = true;
    _inertiaTicker.start();
  }

  void _onInertiaTick(Duration elapsed) {
    if (!_inertiaActive) return;
    final dt = _lastTickElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastTickElapsed).inMicroseconds / 1000000.0;
    _lastTickElapsed = elapsed;
    if (dt <= 0) return;

    const decay = 5.5;
    final factor = math.exp(-decay * dt);
    final nextVx = _vxPxPerSec * factor;
    final nextVy = _vyPxPerSec * factor;

    final avgVx = (_vxPxPerSec + nextVx) * 0.5;
    final avgVy = (_vyPxPerSec + nextVy) * 0.5;

    final prevStart = _viewStartUs;
    final prevTop = _topPitch;
    setState(() {
      _viewStartUs = _clampViewStart(
        _viewStartUs - (avgVx / _pxPerSec) * 1000000.0 * dt,
      );
      _topPitch = _clampTopPitch(_topPitch + (avgVy / _rowHeight) * dt);
    });

    _vxPxPerSec = nextVx;
    _vyPxPerSec = nextVy;
    final movedX = (_viewStartUs - prevStart).abs() > 1.0;
    final movedY = (_topPitch - prevTop).abs() > 0.0005;
    if (math.sqrt(_vxPxPerSec * _vxPxPerSec + _vyPxPerSec * _vyPxPerSec) <
            20.0 ||
        (!movedX && !movedY)) {
      _stopInertia();
    }
  }

  void _initTwoFingerZoom(
    int p1,
    Offset o1,
    int p2,
    Offset o2,
    _DragMode mode,
  ) {
    _stopInertia();
    _edgeScrollTimer?.cancel();
    _editingNoteId = null;
    _editingStepIndex = null;
    _previewStartUs = null;
    _previewDurationUs = null;
    _previewStepDurationUs = null;
    _previewPitchMidi = null;

    if (o1.dx <= o2.dx) {
      _zoomLeftPtr = p1;
      _zoomRightPtr = p2;
      _zoomLeft0 = o1;
      _zoomRight0 = o2;
    } else {
      _zoomLeftPtr = p2;
      _zoomRightPtr = p1;
      _zoomLeft0 = o2;
      _zoomRight0 = o1;
    }
    final midBody = Offset(
      ((_zoomLeft0.dx + _zoomRight0.dx) * 0.5) - pitchAxisWidth,
      ((_zoomLeft0.dy + _zoomRight0.dy) * 0.5) - timeRulerHeight,
    );
    _zoomAnchorTimeUs = _xToTimeUs(midBody.dx);
    _zoomAnchorPitch = _topPitch - midBody.dy / _rowHeight;
    _zoomPxPerSec0 = _pxPerSec;
    _zoomRowHeight0 = _rowHeight;
    _zoomRefSpanX = math.max(
      _minRefSpanPx,
      (_zoomRight0.dx - _zoomLeft0.dx).abs(),
    );
    _zoomRefSpanY = math.max(
      _minRefSpanPx,
      (_zoomRight0.dy - _zoomLeft0.dy).abs(),
    );
    final dyInit = _zoomRight0.dy - _zoomLeft0.dy;
    _zoomYSign = dyInit.abs() < 1.0 ? 1.0 : (dyInit > 0 ? 1.0 : -1.0);
    _dragMode = mode;
  }

  void _updateTwoFingerZoom() {
    final lPtr = _zoomLeftPtr;
    final rPtr = _zoomRightPtr;
    if (lPtr == null || rPtr == null) return;
    final curL = _activePointers[lPtr];
    final curR = _activePointers[rPtr];
    if (curL == null || curR == null) return;

    final dxL = curL.dx - _zoomLeft0.dx;
    final dxR = curR.dx - _zoomRight0.dx;
    final dyL = curL.dy - _zoomLeft0.dy;
    final dyR = curR.dy - _zoomRight0.dy;

    var nextPxPerSec = _zoomPxPerSec0;
    if (_dragMode != _DragMode.pitchZoom &&
        dxL * dxR < 0 &&
        (dxR - dxL).abs() > _zoomDeadzonePx) {
      final scaleX = math.pow(2.0, (dxR - dxL) / _zoomRefSpanX).toDouble();
      nextPxPerSec = (_zoomPxPerSec0 * scaleX).clamp(minPxPerSec, maxPxPerSec);
    }

    var nextRowHeight = _zoomRowHeight0;
    if (_dragMode != _DragMode.rulerZoom &&
        dyL * dyR < 0 &&
        (dyR - dyL).abs() > _zoomDeadzonePx) {
      final signedSpreadY = (dyR - dyL) * _zoomYSign;
      final scaleY = math.pow(2.0, signedSpreadY / _zoomRefSpanY).toDouble();
      nextRowHeight = (_zoomRowHeight0 * scaleY).clamp(
        minRowHeight,
        maxRowHeight,
      );
    }

    final midBodyX = ((curL.dx + curR.dx) * 0.5) - pitchAxisWidth;
    final midBodyY = ((curL.dy + curR.dy) * 0.5) - timeRulerHeight;

    setState(() {
      _pxPerSec = nextPxPerSec;
      _rowHeight = nextRowHeight;
      if (_dragMode != _DragMode.pitchZoom) {
        _viewStartUs = _clampViewStart(
          _zoomAnchorTimeUs - (midBodyX / nextPxPerSec) * 1000000.0,
          pxOverride: nextPxPerSec,
        );
      }
      if (_dragMode != _DragMode.rulerZoom) {
        _topPitch = _clampTopPitch(
          _zoomAnchorPitch + midBodyY / nextRowHeight,
          rowOverride: nextRowHeight,
        );
      }
    });
  }

  void _onPointerDown(PointerDownEvent event) {
    final wasCoasting = _inertiaActive;
    _stopInertia();
    _activePointers[event.pointer] = event.localPosition;

    if (_activePointers.length >= 2 &&
        _dragMode != _DragMode.moveNote &&
        _dragMode != _DragMode.resizeTail &&
        _dragMode != _DragMode.resizeStep) {
      final keys = _activePointers.keys.toList(growable: false);
      final p1 = keys[0];
      final p2 = keys[1];
      final o1 = _activePointers[p1]!;
      final o2 = _activePointers[p2]!;
      final bothInRuler = o1.dy < timeRulerHeight && o2.dy < timeRulerHeight;
      final bothInPitch = o1.dx < pitchAxisWidth && o2.dx < pitchAxisWidth;
      final mode = bothInRuler
          ? _DragMode.rulerZoom
          : (bothInPitch ? _DragMode.pitchZoom : _DragMode.zoomPan2F);
      _initTwoFingerZoom(p1, o1, p2, o2, mode);
      return;
    }

    if (_activePointers.length > 1) return;

    _primaryPointer = event.pointer;
    _downPos = event.localPosition;
    _lastPos = event.localPosition;
    _dragMoved = false;
    _consumedByInertiaBrake = wasCoasting;
    _downOnSelectedWasWholeSelected = false;
    _startPanClockIfNeeded();
    _velHistory.clear();
    _lastMoveClockUs = _monotonicEventUs(event.timeStamp);
    _velHistory.add(_VelSample(_lastMoveClockUs, event.localPosition));

    if (wasCoasting) {
      _dragMode = _DragMode.pan1F;
      return;
    }

    final pos = event.localPosition;
    if (widget.insertPointUs != null ||
        pos.dx < pitchAxisWidth ||
        pos.dy < timeRulerHeight) {
      _dragMode = _DragMode.pan1F;
      return;
    }

    final bodyPos = Offset(pos.dx - pitchAxisWidth, pos.dy - timeRulerHeight);
    EditableNote? selected;
    for (final n in widget.notes) {
      if (n.id == widget.selectedNoteId) {
        selected = n;
        break;
      }
    }

    if (selected != null) {
      final tailHit = _hitSelectedTailHandle(bodyPos, selected);
      if (tailHit != null) {
        final steps = resolveNotePitchSteps(selected, widget.originalTake);
        final isStepMode = widget.selectedStepIndex != null && steps.length > 1;
        _dragMode = isStepMode ? _DragMode.resizeStep : _DragMode.resizeTail;
        _editingNoteId = selected.id;
        _editingStepIndex = isStepMode ? tailHit.stepIndex : null;
        _origNoteStartUs = selected.startUs;
        _origNoteDurationUs = selected.durationUs;
        _origStepDurationUs = tailHit.stepDurationUs;
        _previewStartUs = selected.startUs;
        _previewDurationUs = selected.durationUs;
        _previewStepDurationUs = tailHit.stepDurationUs;
        _previewPitchMidi = null;
        _frozenMaxTrackUs = widget.trackTotalDurationUs;
        _editDownTimeUs = _xToTimeUs(bodyPos.dx);
        return;
      }

      final hits = _hitTestNoteSegments(bodyPos);
      _HitSegment? hitSel;
      for (final h in hits) {
        if (h.note.id == selected.id) {
          hitSel = h;
          break;
        }
      }
      if (hitSel != null) {
        _downOnSelectedWasWholeSelected = widget.selectedStepIndex == null;
        final steps = resolveNotePitchSteps(selected, widget.originalTake);
        final selStep =
            (widget.selectedStepIndex != null &&
                widget.selectedStepIndex! >= 0 &&
                widget.selectedStepIndex! < steps.length)
            ? widget.selectedStepIndex!
            : null;
        final editMidi = selStep != null
            ? steps[selStep].midi
            : (steps.any((s) => isOutOfPianoRange(s.midi))
                  ? steps.firstWhere((s) => isOutOfPianoRange(s.midi)).midi
                  : selected.midi);

        _dragMode = _DragMode.moveNote;
        _editingNoteId = selected.id;
        _editingStepIndex = selStep;
        _origNoteStartUs = selected.startUs;
        _origNoteDurationUs = selected.durationUs;
        _origEditMidi = editMidi;
        _canDragPitchIntoRange = isOutOfPianoRange(editMidi);
        _previewStartUs = selected.startUs;
        _previewDurationUs = selected.durationUs;
        _previewPitchMidi = null;
        _frozenMaxTrackUs = widget.trackTotalDurationUs;
        _editDownTimeUs = _xToTimeUs(bodyPos.dx);
        _editDownY = bodyPos.dy;
        return;
      }
    }

    _dragMode = _DragMode.pan1F;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.localPosition;

    if (_dragMode == _DragMode.zoomPan2F ||
        _dragMode == _DragMode.rulerZoom ||
        _dragMode == _DragMode.pitchZoom) {
      _updateTwoFingerZoom();
      return;
    }

    if (event.pointer != _primaryPointer) return;
    final pos = event.localPosition;
    final prev = _lastPos ?? pos;
    final delta = pos - prev;
    if (delta.distance < 0.01) return;

    if (!_dragMoved && (_downPos != null && (pos - _downPos!).distance > 6.0)) {
      _dragMoved = true;
    }

    if (_dragMode == _DragMode.moveNote ||
        _dragMode == _DragMode.resizeTail ||
        _dragMode == _DragMode.resizeStep) {
      _updateNoteDragAt(pos);
      _manageEdgeAutoScroll(pos);
      _lastPos = pos;
      return;
    }

    if (_dragMode == _DragMode.pan1F) {
      final nowUs = _monotonicEventUs(event.timeStamp);
      if (delta.distance > 1.0) {
        _lastMoveClockUs = nowUs;
      }
      _velHistory.add(_VelSample(nowUs, pos));
      if (_velHistory.length > 10) {
        _velHistory.removeAt(0);
      }

      setState(() {
        _viewStartUs = _clampViewStart(
          _viewStartUs - (delta.dx / _pxPerSec) * 1000000.0,
        );
        _topPitch = _clampTopPitch(_topPitch + delta.dy / _rowHeight);
      });
      _lastPos = pos;
    }
  }

  void _updateNoteDragAt(Offset localPos) {
    final bodyX = localPos.dx - pitchAxisWidth;
    final bodyY = localPos.dy - timeRulerHeight;
    final curTimeUs = _xToTimeUs(bodyX);
    final dtUs = (curTimeUs - _editDownTimeUs).round();
    if (_dragMode == _DragMode.moveNote) {
      final nextStart = snapToGridUs(
        _origNoteStartUs + dtUs,
        widget.gridUs,
        minUs: 0,
      );
      int? nextPitch = _previewPitchMidi;
      if (_canDragPitchIntoRange &&
          (bodyY - _editDownY).abs() > _rowHeight * 0.65) {
        final targetRow = (_topPitch - bodyY / _rowHeight).round();
        if (targetRow >= kPianoMinMidi && targetRow <= kPianoMaxMidi) {
          nextPitch = targetRow;
        } else {
          nextPitch = null;
        }
      }
      if (nextStart != _previewStartUs || nextPitch != _previewPitchMidi) {
        setState(() {
          _previewStartUs = nextStart;
          _previewPitchMidi = nextPitch;
        });
      }
    } else if (_dragMode == _DragMode.resizeTail) {
      final nextDur = snapToGridUs(
        _origNoteDurationUs + dtUs,
        widget.gridUs,
        minUs: widget.gridUs,
      );
      if (nextDur != _previewDurationUs) {
        setState(() => _previewDurationUs = nextDur);
      }
    } else if (_dragMode == _DragMode.resizeStep) {
      final nextStepDur = snapToGridUs(
        _origStepDurationUs + dtUs,
        widget.gridUs,
        minUs: widget.gridUs,
      );
      if (nextStepDur != _previewStepDurationUs) {
        setState(() => _previewStepDurationUs = nextStepDur);
      }
    }
  }

  void _manageEdgeAutoScroll(Offset localPos) {
    final bodyX = localPos.dx - pitchAxisWidth;
    final bw = _bodyW();
    final nearLeft = bodyX < 36.0 && _viewStartUs > 0;
    final nearRight = bodyX > bw - 36.0;
    if (!nearLeft && !nearRight) {
      _edgeScrollTimer?.cancel();
      _edgeScrollTimer = null;
      return;
    }
    _edgeScrollTimer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted ||
          (_dragMode != _DragMode.moveNote &&
              _dragMode != _DragMode.resizeTail &&
              _dragMode != _DragMode.resizeStep)) {
        _edgeScrollTimer?.cancel();
        _edgeScrollTimer = null;
        return;
      }
      final curPos = _lastPos;
      if (curPos == null) return;
      final bx = curPos.dx - pitchAxisWidth;
      double stepPx = 0.0;
      if (bx < 36.0) {
        stepPx = -((36.0 - bx).clamp(4.0, 28.0) * 0.45);
      } else if (bx > _bodyW() - 36.0) {
        stepPx = ((bx - (_bodyW() - 36.0)).clamp(4.0, 28.0) * 0.45);
      }
      if (stepPx.abs() > 0.1) {
        setState(() {
          _viewStartUs = _clampViewStart(
            _viewStartUs + (stepPx / _pxPerSec) * 1000000.0,
            maxUsOverride: math.max(
              _frozenMaxTrackUs,
              (_previewStartUs ?? 0) + (_previewDurationUs ?? 0) + 2000000,
            ),
          );
        });
        _updateNoteDragAt(curPos);
      }
    });
  }

  void _onPointerUp(PointerUpEvent event) {
    _activePointers.remove(event.pointer);
    _edgeScrollTimer?.cancel();
    _edgeScrollTimer = null;
    if (_activePointers.isEmpty) {
      _stopPanClock();
    }

    if (_dragMode == _DragMode.zoomPan2F ||
        _dragMode == _DragMode.rulerZoom ||
        _dragMode == _DragMode.pitchZoom) {
      if (_activePointers.isEmpty) {
        _dragMode = _DragMode.none;
        _primaryPointer = null;
      }
      return;
    }

    if (event.pointer != _primaryPointer) return;

    if (_dragMode == _DragMode.moveNote ||
        _dragMode == _DragMode.resizeTail ||
        _dragMode == _DragMode.resizeStep) {
      final noteId = _editingNoteId;
      final stepIdx = _editingStepIndex;
      final pStart = _previewStartUs;
      final pDur = _previewDurationUs;
      final pStepDur = _previewStepDurationUs;
      final pMidi = _previewPitchMidi;
      final wasDrag = _dragMoved;
      final mode = _dragMode;

      setState(() {
        _editingNoteId = null;
        _editingStepIndex = null;
        _previewStartUs = null;
        _previewDurationUs = null;
        _previewStepDurationUs = null;
        _previewPitchMidi = null;
        _dragMode = _DragMode.none;
        _primaryPointer = null;
      });

      if (noteId != null) {
        if (!wasDrag) {
          if (mode == _DragMode.moveNote) {
            _handleTapAt(
              event.localPosition,
              wasWholeSelectedOnDown: _downOnSelectedWasWholeSelected,
            );
          } else {
            widget.onSelectNote(
              noteId,
              stepIndex: mode == _DragMode.resizeStep ? stepIdx : null,
              audition: true,
            );
          }
        } else if (mode == _DragMode.moveNote && pStart != null) {
          if (pMidi != null &&
              pMidi != _origEditMidi &&
              widget.onMoveNoteWithPitch != null) {
            widget.onMoveNoteWithPitch!(
              noteId,
              pStart,
              pMidi,
              stepIndex: stepIdx,
            );
          } else {
            widget.onMoveNote(noteId, pStart);
          }
        } else if (mode == _DragMode.resizeStep &&
            stepIdx != null &&
            pStepDur != null) {
          widget.onResizeNoteStep(noteId, stepIdx, pStepDur);
        } else if (mode == _DragMode.resizeTail && pDur != null) {
          widget.onResizeNote(noteId, pDur);
        }
      }
      return;
    }

    if (_dragMode == _DragMode.pan1F) {
      final wasBrake = _consumedByInertiaBrake;
      final moved = _dragMoved;
      _dragMode = _DragMode.none;
      _primaryPointer = null;
      _consumedByInertiaBrake = false;
      if (!moved && !wasBrake) {
        _handleTapAt(event.localPosition, wasWholeSelectedOnDown: false);
      } else if (moved) {
        _startInertiaIfEligible(event.timeStamp);
      }
      return;
    }

    _dragMode = _DragMode.none;
    _primaryPointer = null;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.isEmpty) {
      _stopPanClock();
    }
    _edgeScrollTimer?.cancel();
    _edgeScrollTimer = null;
    if (_editingNoteId != null || _dragMode != _DragMode.none) {
      setState(() {
        _editingNoteId = null;
        _editingStepIndex = null;
        _previewStartUs = null;
        _previewDurationUs = null;
        _previewStepDurationUs = null;
        _previewPitchMidi = null;
        if (_activePointers.isEmpty) {
          _dragMode = _DragMode.none;
          _primaryPointer = null;
        }
      });
    }
  }

  void _clearTapMemory() {
    _doubleTapTimer?.cancel();
    _doubleTapTimer = null;
    _lastTapNoteId = null;
    _lastTapPos = null;
    _lastOverlapTapKey = null;
    _firstTapWasWholeSelected = false;
  }

  ({int? maxHigh, int? minLow}) _outOfRangeExtremes() {
    int? maxHigh;
    int? minLow;
    for (final n in widget.notes) {
      for (final s in resolveNotePitchSteps(n, widget.originalTake)) {
        if (isHighOutOfPianoRange(s.midi) &&
            (maxHigh == null || s.midi > maxHigh)) {
          maxHigh = s.midi;
        }
        if (isLowOutOfPianoRange(s.midi) &&
            (minLow == null || s.midi < minLow)) {
          minLow = s.midi;
        }
      }
    }
    return (maxHigh: maxHigh, minLow: minLow);
  }

  void _handleTapAt(Offset localPos, {required bool wasWholeSelectedOnDown}) {
    // Allow tapping top/bottom out-of-range badge in left pitch column to jump to out-of-range rows.
    if (localPos.dx < pitchAxisWidth && localPos.dy >= timeRulerHeight) {
      final extremes = _outOfRangeExtremes();
      if (extremes.maxHigh != null && localPos.dy <= timeRulerHeight + 28.0) {
        setState(() {
          _topPitch = _clampTopPitch(extremes.maxHigh! + 2.0);
        });
      } else if (extremes.minLow != null &&
          localPos.dy >= _lastCanvasSize.height - 28.0) {
        setState(() {
          final visibleRows = _bodyH() / _rowHeight;
          _topPitch = _clampTopPitch((extremes.minLow! - 2.0) + visibleRows);
        });
      }
      return;
    }

    if (widget.insertPointUs != null) {
      if (localPos.dx >= pitchAxisWidth) {
        final rawUs = _xToTimeUs(localPos.dx - pitchAxisWidth).round();
        final snappedUs = snapToGridUs(rawUs, widget.gridUs, minUs: 0);
        widget.onPickInsertPointUs?.call(snappedUs);
      }
      return;
    }

    if (localPos.dx >= pitchAxisWidth && localPos.dy < timeRulerHeight) {
      final rawUs = _xToTimeUs(localPos.dx - pitchAxisWidth).round();
      final snappedUs = snapToGridUs(rawUs, widget.gridUs, minUs: 0);
      widget.onSeekTimeUs?.call(snappedUs);
      return;
    }

    if (localPos.dx < pitchAxisWidth || localPos.dy < timeRulerHeight) return;

    final bodyPos = Offset(
      localPos.dx - pitchAxisWidth,
      localPos.dy - timeRulerHeight,
    );
    final hits = _hitTestNoteSegments(bodyPos);
    if (hits.isEmpty) {
      _clearTapMemory();
      widget.onClearSelection();
      return;
    }

    final overlapKey = hits.map((h) => h.note.id).join('|');
    _HitSegment chosen;
    var cycledDifferentOverlap = false;
    if (hits.length == 1) {
      chosen = hits.first;
    } else {
      final selectedIdx = hits.indexWhere(
        (h) => h.note.id == widget.selectedNoteId,
      );
      final sameSpot =
          _lastOverlapTapKey == overlapKey &&
          _lastTapPos != null &&
          (localPos - _lastTapPos!).distance <= 20.0;
      if (selectedIdx >= 0 && (sameSpot || selectedIdx < hits.length)) {
        final nextIdx = (selectedIdx + 1) % hits.length;
        chosen = hits[nextIdx];
        cycledDifferentOverlap = chosen.note.id != widget.selectedNoteId;
      } else {
        chosen = hits.last;
      }
    }

    final isDoubleTap =
        !cycledDifferentOverlap &&
        _lastTapNoteId == chosen.note.id &&
        _doubleTapTimer != null &&
        _lastTapPos != null &&
        (localPos - _lastTapPos!).distance <= 28.0;

    _lastOverlapTapKey = overlapKey;

    if (isDoubleTap) {
      if (_firstTapWasWholeSelected && widget.onDoubleTapNote != null) {
        // Double-tapping an already whole-selected single note or whole-selected glide opens pitch slider.
        _clearTapMemory();
        widget.onDoubleTapNote!(chosen.note.id);
        return;
      } else if (!chosen.isSingleStep) {
        // Double-tapping a glide segment from unselected/step-selected state selects the whole glide.
        _clearTapMemory();
        widget.onSelectNote(chosen.note.id, stepIndex: null, audition: true);
        return;
      }
    }

    _doubleTapTimer?.cancel();
    _lastTapNoteId = chosen.note.id;
    _lastTapPos = localPos;
    _firstTapWasWholeSelected =
        wasWholeSelectedOnDown ||
        (widget.selectedNoteId == chosen.note.id &&
            widget.selectedStepIndex == null);
    _doubleTapTimer = Timer(const Duration(milliseconds: 350), () {
      _doubleTapTimer = null;
      _lastTapNoteId = null;
    });

    int? stepIdxToSelect;
    if (!chosen.isSingleStep) {
      stepIdxToSelect = _canSelectIndividualStep(chosen.stepWidthPx)
          ? chosen.stepIndex
          : null;
    }
    widget.onSelectNote(
      chosen.note.id,
      stepIndex: stepIdxToSelect,
      audition: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textScaler = MediaQuery.textScalerOf(context);
    final strings = AppLanguageScope.stringsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _lastCanvasSize = size;
        _ensureInitialViewport(size);
        final displayNotes = _displayNotesWithPreview();
        final bounds = _computeRowBounds(displayNotes);
        final extremes = _outOfRangeExtremes();
        final painter = _PianoRollPainter(
          notes: displayNotes,
          originalTake: widget.originalTake,
          selectedNoteId: widget.selectedNoteId,
          selectedStepIndex: widget.selectedStepIndex,
          referenceNoteId: widget.referenceNoteId,
          viewStartUs: _viewStartUs,
          topPitch: _topPitch,
          pxPerSec: _pxPerSec,
          rowHeight: _rowHeight,
          minRow: bounds.minRow,
          maxRow: bounds.maxRow,
          maxHighOutMidi: extremes.maxHigh,
          minLowOutMidi: extremes.minLow,
          playbackPositionUs: widget.playbackPositionUs,
          isPlaying: widget.isPlaying,
          insertPointUs: widget.insertPointUs,
          gridUs: widget.gridUs,
          scheme: scheme,
          strings: strings,
          textScaler: textScaler,
          onMetricsComputed: widget.onMetricsChanged,
        );
        return Listener(
          key: const ValueKey<String>('piano_roll_listener'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: ClipRect(
            child: CustomPaint(
              key: const ValueKey<String>('piano_roll_canvas'),
              size: size,
              painter: painter,
            ),
          ),
        );
      },
    );
  }
}

class _PianoRollPainter extends CustomPainter {
  _PianoRollPainter({
    required this.notes,
    required this.originalTake,
    required this.selectedNoteId,
    required this.selectedStepIndex,
    required this.referenceNoteId,
    required this.viewStartUs,
    required this.topPitch,
    required this.pxPerSec,
    required this.rowHeight,
    required this.minRow,
    required this.maxRow,
    required this.maxHighOutMidi,
    required this.minLowOutMidi,
    required this.playbackPositionUs,
    required this.isPlaying,
    this.insertPointUs,
    required this.gridUs,
    required this.scheme,
    required this.strings,
    required this.textScaler,
    this.onMetricsComputed,
  });

  final List<EditableNote> notes;
  final OriginalTake? originalTake;
  final String? selectedNoteId;
  final int? selectedStepIndex;
  final String? referenceNoteId;
  final double viewStartUs;
  final double topPitch;
  final double pxPerSec;
  final double rowHeight;
  final int minRow;
  final int maxRow;
  final int? maxHighOutMidi;
  final int? minLowOutMidi;
  final int playbackPositionUs;
  final bool isPlaying;
  final int? insertPointUs;
  final int gridUs;
  final ColorScheme scheme;
  final AppStrings strings;
  final TextScaler textScaler;
  final ValueChanged<PianoRollDebugMetrics>? onMetricsComputed;

  static const double pitchAxisWidth = PianoRollViewState.pitchAxisWidth;
  static const double timeRulerHeight = PianoRollViewState.timeRulerHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final bodyRect = Rect.fromLTWH(
      pitchAxisWidth,
      timeRulerHeight,
      math.max(1.0, size.width - pitchAxisWidth),
      math.max(1.0, size.height - timeRulerHeight),
    );
    final rulerRect = Rect.fromLTWH(
      pitchAxisWidth,
      0,
      bodyRect.width,
      timeRulerHeight,
    );
    final pitchColRect = Rect.fromLTWH(
      0,
      timeRulerHeight,
      pitchAxisWidth,
      bodyRect.height,
    );

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = scheme.surfaceContainerLowest,
    );

    // 1. Track Body (clipped strictly to bodyRect)
    canvas.save();
    canvas.clipRect(bodyRect);
    _drawBodyRowsAndGrid(canvas, bodyRect);
    final timeStepUs = _computeTimeStepUs();
    _drawTimeGridLines(canvas, bodyRect, timeStepUs);
    _drawNotes(canvas, bodyRect);
    _drawPlayhead(canvas, bodyRect);
    if (insertPointUs != null) {
      _drawInsertPointOverlay(canvas, bodyRect, insertPointUs!);
    }
    canvas.restore();

    // 2. Left Pitch Column (clipped strictly to pitchColRect)
    final pitchResult = _drawPitchColumn(canvas, pitchColRect);

    // 3. Top Time Ruler (clipped strictly to rulerRect)
    final timeLabels = _drawTimeRuler(canvas, rulerRect, timeStepUs);

    // 4. Top-left Corner Cap & Dividers
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, pitchAxisWidth, timeRulerHeight),
      Paint()..color = scheme.surfaceContainerLow,
    );
    final borderPaint = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, timeRulerHeight),
      Offset(size.width, timeRulerHeight),
      borderPaint,
    );
    canvas.drawLine(
      Offset(pitchAxisWidth, 0),
      Offset(pitchAxisWidth, size.height),
      borderPaint,
    );

    if (onMetricsComputed != null) {
      onMetricsComputed!(
        PianoRollDebugMetrics(
          pxPerSec: pxPerSec,
          rowHeight: rowHeight,
          viewStartUs: viewStartUs,
          topPitch: topPitch,
          pitchLabelStep: pitchResult.step,
          timeStepUs: timeStepUs,
          visiblePitchLabels: pitchResult.labels,
          visibleTimeLabels: timeLabels,
        ),
      );
    }
  }

  void _drawBodyRowsAndGrid(Canvas canvas, Rect bodyRect) {
    final topRow = (topPitch + 1).ceil().clamp(minRow, maxRow);
    final botRow = (topPitch - bodyRect.height / rowHeight - 1).floor().clamp(
      minRow,
      maxRow,
    );
    final blackRowPaint = Paint()
      ..color = scheme.surfaceContainer.withValues(alpha: 0.45);
    final outRowPaint = Paint()
      ..color = scheme.errorContainer.withValues(alpha: 0.16);
    final outDividerPaint = Paint()
      ..color = scheme.error.withValues(alpha: 0.65)
      ..strokeWidth = 1.4;
    final octaveLinePaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.9)
      ..strokeWidth = 1.0;
    final rowLinePaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.28)
      ..strokeWidth = 0.7;

    for (var r = botRow; r <= topRow; r++) {
      final yc = bodyRect.top + (topPitch - r) * rowHeight;
      final yTop = yc - rowHeight * 0.5;
      final isOutRow = r > kPianoMaxMidi || r < kPianoMinMidi;
      if (isOutRow) {
        canvas.drawRect(
          Rect.fromLTWH(bodyRect.left, yTop, bodyRect.width, rowHeight),
          outRowPaint,
        );
      } else if (isBlackKeyMidi(r)) {
        canvas.drawRect(
          Rect.fromLTWH(bodyRect.left, yTop, bodyRect.width, rowHeight),
          blackRowPaint,
        );
      }

      if (r == kPianoMaxMidi) {
        // Upper piano boundary (top edge of C8 = 108.5)
        canvas.drawLine(
          Offset(bodyRect.left, yTop),
          Offset(bodyRect.right, yTop),
          outDividerPaint,
        );
      }
      if (r == kPianoMinMidi) {
        // Lower piano boundary (bottom edge of A0 = 20.5)
        canvas.drawLine(
          Offset(bodyRect.left, yTop + rowHeight),
          Offset(bodyRect.right, yTop + rowHeight),
          outDividerPaint,
        );
      } else if (rowHeight >= 11.0 || r % 12 == 0) {
        canvas.drawLine(
          Offset(bodyRect.left, yTop + rowHeight),
          Offset(bodyRect.right, yTop + rowHeight),
          (!isOutRow && r % 12 == 0) ? octaveLinePaint : rowLinePaint,
        );
      }
    }
  }

  int _computeTimeStepUs() {
    final samplePainter = TextPainter(
      text: TextSpan(
        text: '12.50s',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final minSpacingPx = samplePainter.width + 16.0;
    const candidates = <int>[
      50000,
      100000,
      200000,
      250000,
      500000,
      1000000,
      2000000,
      5000000,
      10000000,
      15000000,
      30000000,
    ];
    for (final step in candidates) {
      if ((step / 1000000.0) * pxPerSec >= minSpacingPx) {
        return step;
      }
    }
    return candidates.last;
  }

  void _drawTimeGridLines(Canvas canvas, Rect bodyRect, int stepUs) {
    final visibleEndUs = viewStartUs + (bodyRect.width / pxPerSec) * 1000000.0;
    final firstTick = (viewStartUs / stepUs).floor() * stepUs;
    final majorPaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.7)
      ..strokeWidth = 1.0;
    final minorPaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.3)
      ..strokeWidth = 0.7;

    for (var t = firstTick; t <= visibleEndUs + stepUs; t += stepUs) {
      if (t < 0) continue;
      final x = bodyRect.left + ((t - viewStartUs) / 1000000.0) * pxPerSec;
      if (x < bodyRect.left - 1 || x > bodyRect.right + 1) continue;
      final isWholeSec = t % 1000000 == 0;
      canvas.drawLine(
        Offset(x, bodyRect.top),
        Offset(x, bodyRect.bottom),
        isWholeSec ? majorPaint : minorPaint,
      );
    }
  }

  void _drawNotes(Canvas canvas, Rect bodyRect) {
    EditableNote? selected;
    for (final note in notes) {
      if (note.id == selectedNoteId) {
        selected = note;
      } else {
        _drawSingleNote(canvas, bodyRect, note, isSelected: false);
      }
    }
    if (selected != null) {
      _drawSingleNote(canvas, bodyRect, selected, isSelected: true);
    }
  }

  void _drawSingleNote(
    Canvas canvas,
    Rect bodyRect,
    EditableNote note, {
    required bool isSelected,
  }) {
    final steps = resolveNotePitchSteps(note, originalTake);
    final isRef = note.id == referenceNoteId;
    final x0 =
        bodyRect.left + ((note.startUs - viewStartUs) / 1000000.0) * pxPerSec;
    final x1 =
        bodyRect.left + ((note.endUs - viewStartUs) / 1000000.0) * pxPerSec;
    if (x1 < bodyRect.left - 24 || x0 > bodyRect.right + 24) return;

    final noteBarH = math.max(8.0, rowHeight - 2.0);
    final activeStepIdx =
        (isSelected &&
            selectedStepIndex != null &&
            steps.length > 1 &&
            selectedStepIndex! >= 0 &&
            selectedStepIndex! < steps.length)
        ? selectedStepIndex
        : null;

    // Draw connector lines first so step pills sit cleanly on top.
    for (var i = 1; i < steps.length; i++) {
      final sx0 =
          bodyRect.left +
          ((note.startUs + steps[i].startOffsetUs - viewStartUs) / 1000000.0) *
              pxPerSec;
      final prevYc =
          bodyRect.top +
          (topPitch - PianoRollViewState.displayPitchRow(steps[i - 1].midi)) *
              rowHeight;
      final curYc =
          bodyRect.top +
          (topPitch - PianoRollViewState.displayPitchRow(steps[i].midi)) *
              rowHeight;
      canvas.drawLine(
        Offset(sx0, prevYc),
        Offset(sx0, curYc),
        Paint()
          ..color = isSelected ? scheme.primary : scheme.outline
          ..strokeWidth = isSelected ? 2.2 : 1.6,
      );
    }

    for (var i = 0; i < steps.length; i++) {
      final seg = steps[i];
      final sx0 =
          bodyRect.left +
          ((note.startUs + seg.startOffsetUs - viewStartUs) / 1000000.0) *
              pxPerSec;
      final sx1 =
          bodyRect.left +
          ((note.startUs + seg.endOffsetUs - viewStartUs) / 1000000.0) *
              pxPerSec;
      final w = math.max(4.0, sx1 - sx0);
      final yc =
          bodyRect.top +
          (topPitch - PianoRollViewState.displayPitchRow(seg.midi)) * rowHeight;
      final rawRect = Rect.fromLTWH(sx0, yc - noteBarH * 0.5, w, noteBarH);
      final rect = RRect.fromRectAndRadius(rawRect, const Radius.circular(5));

      final isOut = isOutOfPianoRange(seg.midi);
      final isSegDirectlySelected =
          isSelected && (activeStepIdx == null || activeStepIdx == i);
      final isSiblingOfSelectedStep =
          isSelected && activeStepIdx != null && activeStepIdx != i;

      final Color fillColor;
      final Color borderColor;
      final double strokeW;

      if (isSegDirectlySelected) {
        fillColor = isOut ? scheme.error : scheme.primary;
        borderColor = isOut
            ? scheme.onError
            : (scheme.brightness == Brightness.dark
                  ? const Color(0xFFFFFFFF)
                  : scheme.onPrimaryContainer);
        strokeW = 2.2;
      } else if (isSiblingOfSelectedStep) {
        fillColor = isOut ? scheme.errorContainer : scheme.primaryContainer;
        borderColor = isOut ? scheme.error : scheme.primary;
        strokeW = 1.5;
      } else if (isOut) {
        fillColor = scheme.errorContainer;
        borderColor = scheme.error;
        strokeW = 1.2;
      } else {
        fillColor = isRef
            ? scheme.tertiaryContainer
            : scheme.secondaryContainer;
        borderColor = isRef ? scheme.tertiary : scheme.outline;
        strokeW = 1.0;
      }

      if (isSegDirectlySelected) {
        final glowRRect = RRect.fromRectAndRadius(
          rawRect.inflate(3.5),
          const Radius.circular(7.5),
        );
        canvas.drawRRect(
          glowRRect,
          Paint()
            ..color = (isOut ? scheme.error : scheme.primary).withValues(
              alpha: 0.30,
            ),
        );
      }

      canvas.drawRRect(rect, Paint()..color = fillColor);
      canvas.drawRRect(
        rect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW,
      );

      final textColor = isSegDirectlySelected
          ? (isOut ? scheme.onError : scheme.onPrimary)
          : (isOut
                ? scheme.onErrorContainer
                : (isSiblingOfSelectedStep
                      ? scheme.onPrimaryContainer
                      : (isRef
                            ? scheme.onTertiaryContainer
                            : scheme.onSecondaryContainer)));

      if (w >= 28.0 && noteBarH >= 13.0) {
        final label = (i == 0 && isRef)
            ? strings.noteBarRefLabel(seg.midi)
            : formatNotePitchLabel(seg.midi, english: strings.isEn);
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          maxLines: 1,
          ellipsis: '…',
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: math.max(1.0, w - 8.0));
        tp.paint(canvas, Offset(sx0 + 4.0, yc - tp.height * 0.5));
      }
    }

    // High-contrast resize handle on selected note (either selected glide step or note tail).
    if (isSelected) {
      final handleIdx = activeStepIdx ?? (steps.length - 1);
      final handleSeg = steps[handleIdx];
      final hx =
          bodyRect.left +
          ((note.startUs + handleSeg.endOffsetUs - viewStartUs) / 1000000.0) *
              pxPerSec;
      final hy =
          bodyRect.top +
          (topPitch - PianoRollViewState.displayPitchRow(handleSeg.midi)) *
              rowHeight;
      final handleRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(hx, hy),
          width: 10.0,
          height: math.max(16.0, noteBarH + 4.0),
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(handleRect, Paint()..color = scheme.tertiary);
      canvas.drawRRect(
        handleRect,
        Paint()
          ..color = scheme.onTertiary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _drawPlayhead(Canvas canvas, Rect bodyRect) {
    final x =
        bodyRect.left +
        ((playbackPositionUs - viewStartUs) / 1000000.0) * pxPerSec;
    if (x < bodyRect.left - 2 || x > bodyRect.right + 2) return;
    canvas.drawLine(
      Offset(x, bodyRect.top),
      Offset(x, bodyRect.bottom),
      Paint()
        ..color = isPlaying
            ? scheme.error
            : scheme.primary.withValues(alpha: 0.7)
        ..strokeWidth = isPlaying ? 2.2 : 1.5,
    );
  }

  void _drawInsertPointOverlay(
    Canvas canvas,
    Rect bodyRect,
    int targetInsertUs,
  ) {
    final x =
        bodyRect.left + ((targetInsertUs - viewStartUs) / 1000000.0) * pxPerSec;
    final hasTailToPush = notes.any((n) => n.endUs > targetInsertUs);
    if (hasTailToPush && x < bodyRect.right) {
      final shadeLeft = x.clamp(bodyRect.left, bodyRect.right);
      canvas.drawRect(
        Rect.fromLTRB(shadeLeft, bodyRect.top, bodyRect.right, bodyRect.bottom),
        Paint()..color = scheme.tertiaryContainer.withValues(alpha: 0.14),
      );
    }
    if (x >= bodyRect.left - 2 && x <= bodyRect.right + 2) {
      canvas.drawLine(
        Offset(x, bodyRect.top),
        Offset(x, bodyRect.bottom),
        Paint()
          ..color = scheme.tertiary
          ..strokeWidth = 2.5,
      );
    }
  }

  ({int step, List<({String text, Rect rect})> labels}) _drawPitchColumn(
    Canvas canvas,
    Rect pitchColRect,
  ) {
    canvas.save();
    canvas.clipRect(pitchColRect);
    canvas.drawRect(pitchColRect, Paint()..color = scheme.surfaceContainerLow);

    final samplePainter = TextPainter(
      text: TextSpan(
        text: 'C♯8',
        style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final minVerticalPitchPx = samplePainter.height + 6.0;

    const stepCandidates = <int>[1, 2, 3, 4, 6, 12, 24];
    var step = 24;
    for (final candidate in stepCandidates) {
      if (candidate * rowHeight >= minVerticalPitchPx) {
        step = candidate;
        break;
      }
    }

    final drawnLabels = <({String text, Rect rect})>[];

    void tryDrawRegionLabel(double centerY, String text) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: scheme.error,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final pos = Offset(
        pitchColRect.right - tp.width - 8.0,
        centerY - tp.height * 0.5,
      );
      final rect = pos & tp.size;
      if (rect.top < pitchColRect.top + 1 ||
          rect.bottom > pitchColRect.bottom - 1) {
        return;
      }
      if (drawnLabels.any((other) => other.rect.overlaps(rect.inflate(1.0)))) {
        return;
      }
      tp.paint(canvas, pos);
      drawnLabels.add((text: text, rect: rect));
    }

    // Draw standard 88-key piano labels first (A0..C8)
    final topMidi = (topPitch + 1).ceil().clamp(kPianoMinMidi, kPianoMaxMidi);
    final botMidi = (topPitch - pitchColRect.height / rowHeight - 1)
        .floor()
        .clamp(kPianoMinMidi, kPianoMaxMidi);

    for (var m = botMidi; m <= topMidi; m++) {
      if (m % step != 0) continue;
      final yc = pitchColRect.top + (topPitch - m) * rowHeight;
      final isOctaveC = m % 12 == 0;
      final tp = TextPainter(
        text: TextSpan(
          text: midiToName(m),
          style: TextStyle(
            fontSize: 11,
            fontWeight: isOctaveC ? FontWeight.w700 : FontWeight.w500,
            color: isOctaveC ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final pos = Offset(
        pitchColRect.right - tp.width - 8.0,
        yc - tp.height * 0.5,
      );
      final rect = pos & tp.size;
      if (rect.top < pitchColRect.top + 1 ||
          rect.bottom > pitchColRect.bottom - 1) {
        continue;
      }
      if (drawnLabels.any((other) => other.rect.overlaps(rect.inflate(1.0)))) {
        continue;
      }
      tp.paint(canvas, pos);
      drawnLabels.add((text: midiToName(m), rect: rect));
    }

    // Draw "超出↑" / "超出↓" labels inside visible out-of-range zones
    final highBoundaryY =
        pitchColRect.top + (topPitch - (kPianoMaxMidi + 0.5)) * rowHeight;
    if (highBoundaryY > pitchColRect.top + 14.0) {
      final zoneTop = pitchColRect.top;
      final zoneBot = math.min(pitchColRect.bottom, highBoundaryY);
      canvas.drawRect(
        Rect.fromLTRB(pitchColRect.left, zoneTop, pitchColRect.right, zoneBot),
        Paint()..color = scheme.errorContainer.withValues(alpha: 0.16),
      );
      tryDrawRegionLabel((zoneTop + zoneBot) * 0.5, strings.rollOutHighZone);
    }

    final lowBoundaryY =
        pitchColRect.top + (topPitch - (kPianoMinMidi - 0.5)) * rowHeight;
    if (lowBoundaryY < pitchColRect.bottom - 14.0) {
      final zoneTop = math.max(pitchColRect.top, lowBoundaryY);
      final zoneBot = pitchColRect.bottom;
      canvas.drawRect(
        Rect.fromLTRB(pitchColRect.left, zoneTop, pitchColRect.right, zoneBot),
        Paint()..color = scheme.errorContainer.withValues(alpha: 0.16),
      );
      tryDrawRegionLabel((zoneTop + zoneBot) * 0.5, strings.rollOutLowZone);
    }

    // Off-screen indicator badges when out-of-range notes lie above or below viewport.
    if (maxHighOutMidi != null) {
      final highY = pitchColRect.top + (topPitch - maxHighOutMidi!) * rowHeight;
      if (highY < pitchColRect.top + 4.0) {
        _drawEdgeBadge(
          canvas,
          pitchColRect,
          isTop: true,
          text: strings.rollOutHighEdge,
        );
      }
    }
    if (minLowOutMidi != null) {
      final lowY = pitchColRect.top + (topPitch - minLowOutMidi!) * rowHeight;
      if (lowY > pitchColRect.bottom - 4.0) {
        _drawEdgeBadge(
          canvas,
          pitchColRect,
          isTop: false,
          text: strings.rollOutLowEdge,
        );
      }
    }

    canvas.restore();
    return (step: step, labels: drawnLabels);
  }

  void _drawEdgeBadge(
    Canvas canvas,
    Rect pitchColRect, {
    required bool isTop,
    required String text,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: scheme.onErrorContainer,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final pillW = math.min(pitchColRect.width - 6, tp.width + 8);
    final pillH = tp.height + 4;
    final y = isTop ? pitchColRect.top + 3 : pitchColRect.bottom - pillH - 3;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pitchColRect.left + 3, y, pillW, pillH),
      const Radius.circular(6),
    );
    canvas.drawRRect(rect, Paint()..color = scheme.errorContainer);
    tp.paint(canvas, Offset(pitchColRect.left + 7, y + 2));
  }

  List<({String text, Rect rect})> _drawTimeRuler(
    Canvas canvas,
    Rect rulerRect,
    int stepUs,
  ) {
    canvas.save();
    canvas.clipRect(rulerRect);
    canvas.drawRect(rulerRect, Paint()..color = scheme.surfaceContainerLow);

    final visibleEndUs = viewStartUs + (rulerRect.width / pxPerSec) * 1000000.0;
    final firstTick = (viewStartUs / stepUs).floor() * stepUs;
    final decimals = stepUs % 1000000 == 0 ? 0 : (stepUs % 100000 == 0 ? 1 : 2);
    final drawnLabels = <({String text, Rect rect})>[];

    for (var t = firstTick; t <= visibleEndUs + stepUs; t += stepUs) {
      if (t < 0) continue;
      final x = rulerRect.left + ((t - viewStartUs) / 1000000.0) * pxPerSec;
      if (x < rulerRect.left - 10 || x > rulerRect.right + 10) continue;
      final text = '${(t / 1000000.0).toStringAsFixed(decimals)}s';
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final pos = Offset(x + 4.0, (rulerRect.height - tp.height) * 0.5);
      final rect = pos & tp.size;
      if (rect.left < rulerRect.left + 1 || rect.right > rulerRect.right - 2) {
        continue;
      }
      if (drawnLabels.any((other) => other.rect.overlaps(rect.inflate(2.0)))) {
        continue;
      }
      canvas.drawLine(
        Offset(x, rulerRect.bottom - 6),
        Offset(x, rulerRect.bottom),
        Paint()..color = scheme.outlineVariant,
      );
      tp.paint(canvas, pos);
      drawnLabels.add((text: text, rect: rect));
    }

    if (insertPointUs != null) {
      final targetUs = insertPointUs!;
      final rawX =
          rulerRect.left + ((targetUs - viewStartUs) / 1000000.0) * pxPerSec;
      final labelText = rawX < rulerRect.left + 4
          ? strings.rollRulerInsertLeft()
          : (rawX > rulerRect.right - 4
                ? strings.rollRulerInsertRight()
                : strings.rollRulerInsertAt(
                    formatTimeForGrid(targetUs, gridUs),
                  ));
      final tp = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: scheme.onTertiary,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();
      final pillW = tp.width + 12.0;
      final pillH = tp.height + 6.0;
      final double pillLeft = (rawX - pillW * 0.5)
          .clamp(
            rulerRect.left + 2.0,
            math.max(rulerRect.left + 2.0, rulerRect.right - pillW - 2.0),
          )
          .toDouble();
      final pillTop = (rulerRect.height - pillH) * 0.5;
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(pillLeft, pillTop, pillW, pillH),
        const Radius.circular(8),
      );
      canvas.drawRRect(pillRect, Paint()..color = scheme.tertiary);
      tp.paint(canvas, Offset(pillLeft + 6.0, pillTop + 3.0));
    }

    canvas.restore();
    return drawnLabels;
  }

  @override
  bool shouldRepaint(covariant _PianoRollPainter oldDelegate) {
    return oldDelegate.notes != notes ||
        oldDelegate.selectedNoteId != selectedNoteId ||
        oldDelegate.selectedStepIndex != selectedStepIndex ||
        oldDelegate.referenceNoteId != referenceNoteId ||
        oldDelegate.viewStartUs != viewStartUs ||
        oldDelegate.topPitch != topPitch ||
        oldDelegate.pxPerSec != pxPerSec ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.minRow != minRow ||
        oldDelegate.maxRow != maxRow ||
        oldDelegate.maxHighOutMidi != maxHighOutMidi ||
        oldDelegate.minLowOutMidi != minLowOutMidi ||
        oldDelegate.playbackPositionUs != playbackPositionUs ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.insertPointUs != insertPointUs ||
        oldDelegate.gridUs != gridUs ||
        oldDelegate.strings.language != strings.language ||
        oldDelegate.scheme != scheme;
  }
}
