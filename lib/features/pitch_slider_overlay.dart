import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import '../core/pitch_utils.dart';
import '../ui/app_language_scope.dart';

class PitchSliderOverlay extends StatefulWidget {
  const PitchSliderOverlay({
    super.key,
    required this.orientation,
    required this.currentMidi,
    required this.isReferenceNote,
    this.isGlideNote = false,
    required this.dismissMode,
    required this.onSlideStart,
    required this.onPitchChanged,
    required this.onSlideEnd,
    required this.onDismissRequest,
  });

  final Axis orientation;
  final int currentMidi;
  final bool isReferenceNote;
  final bool isGlideNote;
  final PitchSliderDismissMode dismissMode;
  final ValueChanged<int> onSlideStart;
  final ValueChanged<int> onPitchChanged;
  final VoidCallback onSlideEnd;
  final VoidCallback onDismissRequest;

  @override
  State<PitchSliderOverlay> createState() => _PitchSliderOverlayState();
}

class _PitchSliderOverlayState extends State<PitchSliderOverlay> {
  static const int _minMidi = kPianoMinMidi;
  static const int _maxMidi = kPianoMaxMidi;
  static const double _trackEndPad = 18.0;
  static const double _hysteresisSemitones = 0.60;

  late int _displayMidi;
  int? _activePointer;
  double _grabOffsetPx = 0.0;
  bool _hasDragged = false;

  @override
  void initState() {
    super.initState();
    _displayMidi = widget.currentMidi.clamp(_minMidi, _maxMidi);
  }

  @override
  void didUpdateWidget(covariant PitchSliderOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_activePointer == null && widget.currentMidi != oldWidget.currentMidi) {
      _displayMidi = widget.currentMidi.clamp(_minMidi, _maxMidi);
    }
  }

  double _midiToAxisPos(num midi, double trackExtent) {
    final usable = math.max(1.0, trackExtent - _trackEndPad * 2);
    final t = (midi - _minMidi) / (_maxMidi - _minMidi);
    if (widget.orientation == Axis.vertical) {
      // High pitch at top, low pitch at bottom.
      return _trackEndPad + (1.0 - t) * usable;
    } else {
      // Low pitch at left, high pitch at right.
      return _trackEndPad + t * usable;
    }
  }

  double _axisPosToContMidi(double axisPos, double trackExtent) {
    final usable = math.max(1.0, trackExtent - _trackEndPad * 2);
    final clamped = (axisPos - _trackEndPad).clamp(0.0, usable);
    final ratio = clamped / usable;
    final t = widget.orientation == Axis.vertical ? (1.0 - ratio) : ratio;
    return _minMidi + t * (_maxMidi - _minMidi);
  }

  void _onPointerDown(PointerDownEvent e, double trackExtent) {
    if (_activePointer != null) return;
    _activePointer = e.pointer;
    _hasDragged = false;
    final axisPos = widget.orientation == Axis.vertical
        ? e.localPosition.dy
        : e.localPosition.dx;
    final thumbPos = _midiToAxisPos(_displayMidi, trackExtent);
    if ((axisPos - thumbPos).abs() <= 28.0) {
      _grabOffsetPx = axisPos - thumbPos;
      widget.onSlideStart(_displayMidi);
    } else {
      _grabOffsetPx = 0.0;
      final jumpedMidi = _axisPosToContMidi(
        axisPos,
        trackExtent,
      ).round().clamp(_minMidi, _maxMidi);
      setState(() => _displayMidi = jumpedMidi);
      widget.onSlideStart(jumpedMidi);
      widget.onPitchChanged(jumpedMidi);
    }
  }

  void _onPointerMove(PointerMoveEvent e, double trackExtent) {
    if (e.pointer != _activePointer) return;
    _hasDragged = true;
    final rawAxisPos = widget.orientation == Axis.vertical
        ? e.localPosition.dy
        : e.localPosition.dx;
    final contMidi = _axisPosToContMidi(
      rawAxisPos - _grabOffsetPx,
      trackExtent,
    );

    int nextMidi = _displayMidi;
    if (contMidi >= _displayMidi + _hysteresisSemitones) {
      nextMidi = contMidi.round().clamp(_minMidi, _maxMidi);
    } else if (contMidi <= _displayMidi - _hysteresisSemitones) {
      nextMidi = contMidi.round().clamp(_minMidi, _maxMidi);
    }
    if (nextMidi != _displayMidi) {
      setState(() => _displayMidi = nextMidi);
      widget.onPitchChanged(nextMidi);
    }
  }

  void _onPointerUpOrCancel(int pointer) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    _grabOffsetPx = 0.0;
    widget.onSlideEnd();
    if (widget.dismissMode == PitchSliderDismissMode.onRelease && _hasDragged) {
      widget.onDismissRequest();
    } else if (widget.dismissMode == PitchSliderDismissMode.onRelease) {
      widget.onDismissRequest();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isVertical = widget.orientation == Axis.vertical;

    return Positioned.fill(
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey<String>('pitch_slider_backdrop'),
              behavior: HitTestBehavior.translucent,
              onTap: widget.onDismissRequest,
              child: const SizedBox.expand(),
            ),
          ),
          if (isVertical)
            Positioned(
              top: 8,
              bottom: 8,
              right: 10,
              child: _buildTrackBody(context, scheme, isVertical: true),
            )
          else
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: _buildTrackBody(context, scheme, isVertical: false),
            ),
        ],
      ),
    );
  }

  Widget _buildTrackBody(
    BuildContext context,
    ColorScheme scheme, {
    required bool isVertical,
  }) {
    const double railThickness = 58.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final s = AppLanguageScope.stringsOf(context);
        final trackExtent = isVertical
            ? math.max(180.0, constraints.maxHeight)
            : math.max(220.0, constraints.maxWidth);
        final thumbPos = _midiToAxisPos(_displayMidi, trackExtent);
        final labelText = s.pitchSliderLabel(
          _displayMidi,
          isRef: widget.isReferenceNote,
          isGlide: widget.isGlideNote,
        );

        return SizedBox(
          key: ValueKey<String>(
            isVertical
                ? 'pitch_slider_vertical_track'
                : 'pitch_slider_horizontal_track',
          ),
          width: isVertical ? railThickness + 116 : trackExtent,
          height: isVertical ? trackExtent : railThickness + 64,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              // Floating non-occluded pitch bubble beside the thumb
              Positioned(
                right: isVertical ? railThickness + 10 : null,
                top: isVertical
                    ? (thumbPos - 20).clamp(4.0, trackExtent - 44.0)
                    : null,
                left: isVertical
                    ? null
                    : (thumbPos - 44).clamp(4.0, trackExtent - 96.0),
                bottom: isVertical ? null : railThickness + 10,
                child: IgnorePointer(
                  child: Material(
                    elevation: 6,
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        labelText,
                        key: const ValueKey<String>('pitch_slider_bubble_text'),
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Main interactive rail
              Positioned(
                right: isVertical ? 0 : null,
                top: isVertical ? 0 : null,
                bottom: 0,
                left: isVertical ? null : 0,
                width: isVertical ? railThickness : trackExtent,
                height: isVertical ? null : railThickness,
                child: Listener(
                  key: const ValueKey<String>('pitch_slider_rail_listener'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => _onPointerDown(e, trackExtent),
                  onPointerMove: (e) => _onPointerMove(e, trackExtent),
                  onPointerUp: (e) => _onPointerUpOrCancel(e.pointer),
                  onPointerCancel: (e) => _onPointerUpOrCancel(e.pointer),
                  child: Material(
                    elevation: 8,
                    color: scheme.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(color: scheme.primary, width: 1.5),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CustomPaint(
                      size: isVertical
                          ? Size(railThickness, trackExtent)
                          : Size(trackExtent, railThickness),
                      painter: _PitchSliderPainter(
                        orientation: widget.orientation,
                        selectedMidi: _displayMidi,
                        thumbPos: thumbPos,
                        trackEndPad: _trackEndPad,
                        scheme: scheme,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PitchSliderPainter extends CustomPainter {
  _PitchSliderPainter({
    required this.orientation,
    required this.selectedMidi,
    required this.thumbPos,
    required this.trackEndPad,
    required this.scheme,
  });

  final Axis orientation;
  final int selectedMidi;
  final double thumbPos;
  final double trackEndPad;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final isVertical = orientation == Axis.vertical;
    final extent = isVertical ? size.height : size.width;
    final usable = math.max(1.0, extent - trackEndPad * 2);

    for (var m = kPianoMinMidi; m <= kPianoMaxMidi; m++) {
      final t = (m - kPianoMinMidi) / (kPianoMaxMidi - kPianoMinMidi);
      final pos = trackEndPad + (isVertical ? (1.0 - t) : t) * usable;
      final isC = m % 12 == 0;
      final isBlack = isBlackKeyMidi(m);
      final isA0 = m == kPianoMinMidi;

      final paint = Paint()
        ..color = isC
            ? scheme.primary.withValues(alpha: 0.75)
            : (isBlack
                  ? scheme.outlineVariant.withValues(alpha: 0.5)
                  : scheme.outline.withValues(alpha: 0.25))
        ..strokeWidth = isC ? 1.5 : 0.8;

      if (isVertical) {
        final tickLen = isC ? 16.0 : (isBlack ? 8.0 : 11.0);
        canvas.drawLine(
          Offset(size.width - tickLen, pos),
          Offset(size.width, pos),
          paint,
        );
        if (isC || isA0) {
          final tp = TextPainter(
            text: TextSpan(
              text: midiToName(m),
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: isC ? FontWeight.w700 : FontWeight.w500,
                color: isC ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(6, pos - tp.height * 0.5));
        }
      } else {
        final tickLen = isC ? 16.0 : (isBlack ? 8.0 : 11.0);
        canvas.drawLine(
          Offset(pos, size.height - tickLen),
          Offset(pos, size.height),
          paint,
        );
        if (isC || isA0) {
          final tp = TextPainter(
            text: TextSpan(
              text: midiToName(m),
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: isC ? FontWeight.w700 : FontWeight.w500,
                color: isC ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(pos - tp.width * 0.5, 5));
        }
      }
    }

    // Active highlight band & thumb
    final thumbRect = isVertical
        ? RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(size.width * 0.5, thumbPos),
              width: size.width - 8,
              height: 16,
            ),
            const Radius.circular(8),
          )
        : RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(thumbPos, size.height * 0.5),
              width: 16,
              height: size.height - 8,
            ),
            const Radius.circular(8),
          );
    canvas.drawRRect(
      thumbRect,
      Paint()..color = scheme.primary.withValues(alpha: 0.90),
    );
    canvas.drawRRect(
      thumbRect,
      Paint()
        ..color = scheme.onPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _PitchSliderPainter oldDelegate) {
    return oldDelegate.selectedMidi != selectedMidi ||
        oldDelegate.thumbPos != thumbPos ||
        oldDelegate.orientation != orientation ||
        oldDelegate.scheme != scheme;
  }
}
