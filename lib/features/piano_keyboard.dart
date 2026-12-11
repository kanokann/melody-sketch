import 'package:material_ui/material_ui.dart';

import '../core/pitch_utils.dart';

class PianoKeyboard extends StatefulWidget {
  const PianoKeyboard({
    super.key,
    required this.selectedMidi,
    required this.onKeyTap,
    this.onKeyDown,
    this.onKeyUp,
    this.minMidi = 21,
    this.maxMidi = 108,
    this.whiteKeyWidth = 44.0,
    this.height = 136.0,
    this.compact = false,
  });

  final int? selectedMidi;
  final ValueChanged<int> onKeyTap;
  final ValueChanged<int>? onKeyDown;
  final VoidCallback? onKeyUp;
  final int minMidi;
  final int maxMidi;
  final double whiteKeyWidth;
  final double height;
  final bool compact;

  @override
  State<PianoKeyboard> createState() => _PianoKeyboardState();
}

class _PianoKeyboardState extends State<PianoKeyboard> {
  late final ScrollController _scrollController;
  late List<int> _whiteKeys;
  late Map<int, int> _whiteIndexBeforeBlack;
  int? _pressedMidi;
  int? _lastCenteredMidi;

  @override
  void initState() {
    super.initState();
    _rebuildKeyLayout();
    final initialOffset = _offsetForMidi(widget.selectedMidi ?? 60);
    _scrollController = ScrollController(initialScrollOffset: initialOffset);
    _lastCenteredMidi = widget.selectedMidi;
  }

  @override
  void didUpdateWidget(covariant PianoKeyboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minMidi != widget.minMidi ||
        oldWidget.maxMidi != widget.maxMidi) {
      _rebuildKeyLayout();
    }
    if (widget.selectedMidi != null &&
        widget.selectedMidi != _lastCenteredMidi) {
      _lastCenteredMidi = widget.selectedMidi;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final pos = _scrollController.position;
        final target = _offsetForMidi(
          widget.selectedMidi!,
          viewportWidth: pos.viewportDimension,
        ).clamp(0.0, pos.maxScrollExtent);
        if ((pos.pixels - target).abs() > pos.viewportDimension * 0.32) {
          _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  void _rebuildKeyLayout() {
    _whiteKeys = <int>[];
    _whiteIndexBeforeBlack = <int, int>{};
    for (var m = widget.minMidi; m <= widget.maxMidi; m++) {
      if (isBlackKeyMidi(m)) {
        _whiteIndexBeforeBlack[m] = _whiteKeys.length - 1;
      } else {
        _whiteKeys.add(m);
      }
    }
  }

  double _offsetForMidi(int midi, {double viewportWidth = 320.0}) {
    var whiteIdx = _whiteKeys.indexOf(midi);
    if (whiteIdx < 0) {
      whiteIdx = _whiteIndexBeforeBlack[midi] ?? (_whiteKeys.length ~/ 2);
    }
    final centerX = (whiteIdx + 0.5) * widget.whiteKeyWidth;
    return (centerX - viewportWidth * 0.5).clamp(0.0, double.infinity);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _handleKeyPress(int midi) {
    setState(() => _pressedMidi = midi);
    widget.onKeyDown?.call(midi);
    widget.onKeyTap(midi);
  }

  void _handleKeyRelease() {
    if (_pressedMidi != null) {
      setState(() => _pressedMidi = null);
      widget.onKeyUp?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final totalWidth = _whiteKeys.length * widget.whiteKeyWidth;
    final blackWidth = widget.whiteKeyWidth * 0.62;
    final blackHeight = widget.height * 0.60;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: totalWidth,
            height: widget.height,
            child: Stack(
              children: <Widget>[
                Row(
                  children: <Widget>[
                    for (final midi in _whiteKeys)
                      _buildWhiteKey(context, midi),
                  ],
                ),
                for (final entry in _whiteIndexBeforeBlack.entries)
                  if (entry.value >= 0)
                    Positioned(
                      left:
                          (entry.value + 1) * widget.whiteKeyWidth -
                          blackWidth / 2,
                      top: 0,
                      width: blackWidth,
                      height: blackHeight,
                      child: _buildBlackKey(context, entry.key),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWhiteKey(BuildContext context, int midi) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = widget.selectedMidi == midi;
    final isPressed = _pressedMidi == midi;
    final isC = midi % 12 == 0;
    final bg = isSelected
        ? scheme.primaryContainer
        : (isPressed ? scheme.secondaryContainer : Colors.white);

    return GestureDetector(
      key: ValueKey<String>('piano_key_$midi'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _handleKeyPress(midi),
      onTapUp: (_) => _handleKeyRelease(),
      onTapCancel: _handleKeyRelease,
      child: Container(
        width: widget.whiteKeyWidth,
        height: widget.height,
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            right: BorderSide(color: scheme.outlineVariant, width: 1),
            bottom: BorderSide(
              color: isSelected ? scheme.primary : scheme.outlineVariant,
              width: isSelected ? 3 : 1,
            ),
          ),
        ),
        padding: const EdgeInsets.only(bottom: 6),
        alignment: Alignment.bottomCenter,
        child: Text(
          midiToName(midi),
          style: TextStyle(
            fontSize: widget.compact ? 10 : 11,
            fontWeight: isSelected || isC ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? scheme.onPrimaryContainer
                : (isC ? scheme.primary : const Color(0xFF424242)),
          ),
        ),
      ),
    );
  }

  Widget _buildBlackKey(BuildContext context, int midi) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = widget.selectedMidi == midi;
    final isPressed = _pressedMidi == midi;
    final bg = isSelected
        ? scheme.primary
        : (isPressed ? scheme.secondary : const Color(0xFF232629));

    return GestureDetector(
      key: ValueKey<String>('piano_key_$midi'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _handleKeyPress(midi),
      onTapUp: (_) => _handleKeyRelease(),
      onTapCancel: _handleKeyRelease,
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(5)),
          border: Border.all(
            color: isSelected ? scheme.onPrimary : const Color(0xFF101214),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x38000000),
              blurRadius: 3,
              offset: Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.only(bottom: 5),
        alignment: Alignment.bottomCenter,
        child: Text(
          midiToName(midi),
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(
            fontSize: widget.compact ? 8 : 9,
            fontWeight: FontWeight.w600,
            color: isSelected ? scheme.onPrimary : Colors.white,
          ),
        ),
      ),
    );
  }
}
