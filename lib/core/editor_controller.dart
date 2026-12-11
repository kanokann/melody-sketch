import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'pitch_utils.dart';
import 'step_pitch.dart';
import 'store.dart';

class GridPreset {
  const GridPreset(this.us, this.label);
  final int us;
  final String label;
}

const List<GridPreset> kGridPresets = <GridPreset>[
  GridPreset(10000, '0.01s'),
  GridPreset(50000, '0.05s'),
  GridPreset(100000, '0.10s'),
  GridPreset(250000, '0.25s'),
  GridPreset(500000, '0.50s'),
];

class ContinuationInsertResult {
  const ContinuationInsertResult({
    required this.insertedCount,
    required this.tailShiftedCount,
    required this.tailShiftUs,
  });

  final int insertedCount;
  final int tailShiftedCount;
  final int tailShiftUs;
}

class TranspositionResult {
  const TranspositionResult._({
    required this.accepted,
    this.errorMessage,
    this.errorKind,
  });
  const TranspositionResult.accepted() : this._(accepted: true);
  const TranspositionResult.rejected(String msg, {TranspositionErrorKind? kind})
    : this._(accepted: false, errorMessage: msg, errorKind: kind);

  final bool accepted;
  final String? errorMessage;
  final TranspositionErrorKind? errorKind;
}

class PendingNoteDraft {
  PendingNoteDraft({
    required this.noteId,
    required this.originalNote,
    required this.draftNote,
    required List<EditableNote> previewAllNotes,
  }) : previewAllNotes = List<EditableNote>.unmodifiable(previewAllNotes);

  final String noteId;
  final EditableNote originalNote;
  final EditableNote draftNote;
  final List<EditableNote> previewAllNotes;
}

class _EditorSnapshot {
  const _EditorSnapshot({
    required this.notes,
    required this.referenceNoteId,
    required this.selectedNoteId,
    required this.selectedStepIndex,
  });

  final List<EditableNote> notes;
  final String? referenceNoteId;
  final String? selectedNoteId;
  final int? selectedStepIndex;
}

class _PitchSlideSession {
  _PitchSlideSession({
    required this.noteId,
    required this.beforeNotes,
    required this.beforeReferenceNoteId,
    required this.beforeSelectedNoteId,
    required this.beforeSelectedStepIndex,
  });

  final String noteId;
  final List<EditableNote> beforeNotes;
  final String? beforeReferenceNoteId;
  final String? beforeSelectedNoteId;
  final int? beforeSelectedStepIndex;
  bool hasChanged = false;
}

int snapToGridUs(int rawUs, int gridUs, {int minUs = 0}) {
  final safeGrid = gridUs < 10000 ? 10000 : gridUs;
  final snapped = ((rawUs / safeGrid).round()) * safeGrid;
  return snapped < minUs ? minUs : snapped;
}

int decimalsForGridUs(int gridUs) {
  if (gridUs % 100000 == 0) return 1;
  return 2;
}

String formatTimeForGrid(int timeUs, int gridUs) {
  final safeGrid = gridUs < 10000 ? 10000 : gridUs;
  final decimals = decimalsForGridUs(safeGrid);
  final isAligned = timeUs % safeGrid == 0;
  final displayUs = isAligned ? timeUs : snapToGridUs(timeUs, safeGrid);
  final secondsStr = (displayUs / 1000000.0).toStringAsFixed(decimals);
  return isAligned ? '${secondsStr}s' : '≈${secondsStr}s';
}

class EditorController extends ChangeNotifier {
  EditorController({
    required SketchProject project,
    this.store,
    String? initialSelectedNoteId,
  }) : _project = project, // ignore: prefer_initializing_formals
       _selectedNoteId = initialSelectedNoteId;

  SketchProject _project;
  final SketchStore? store;

  String? _selectedNoteId;
  int? _selectedStepIndex;
  bool _isLandscape = false;
  bool _isBigKeyboardOpen = false;
  bool _isFloatingToolsOpen = true;
  PendingNoteDraft? _pendingDraft;
  _PitchSlideSession? _pitchSlideSession;
  String? _lastNoticeMessage;
  TranspositionErrorKind? _lastNoticeErrorKind;

  final List<_EditorSnapshot> _undoStack = <_EditorSnapshot>[];
  final List<_EditorSnapshot> _redoStack = <_EditorSnapshot>[];
  int _copyCounter = 0;

  SketchProject get project => _project;
  String? get selectedNoteId => _selectedNoteId;
  int? get selectedStepIndex => _selectedStepIndex;
  bool get isLandscape => _isLandscape;
  bool get isBigKeyboardOpen => _isBigKeyboardOpen;
  bool get isFloatingToolsOpen => _isFloatingToolsOpen;
  PendingNoteDraft? get pendingDraft => _pendingDraft;
  bool get hasPendingDraft => _pendingDraft != null;
  String? get lastNoticeMessage => _lastNoticeMessage;
  TranspositionErrorKind? get lastNoticeErrorKind => _lastNoticeErrorKind;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  int get gridUs => _project.gridUs;
  String? get referenceNoteId => _project.referenceNoteId;

  List<EditableNote> get displayedNotes {
    final draft = _pendingDraft;
    if (draft != null) return draft.previewAllNotes;
    return _project.notes;
  }

  EditableNote? get selectedNote {
    final id = _selectedNoteId;
    if (id == null) return null;
    for (final note in displayedNotes) {
      if (note.id == id) return note;
    }
    return null;
  }

  EditableNote? get committedSelectedNote {
    final id = _selectedNoteId;
    if (id == null) return null;
    for (final note in _project.notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  PitchStepSegment? get selectedStep {
    final note = selectedNote;
    final stepIdx = _selectedStepIndex;
    if (note == null || stepIdx == null) return null;
    final steps = resolveNotePitchSteps(note, _project.originalTake);
    if (stepIdx < 0 || stepIdx >= steps.length) return null;
    return steps[stepIdx];
  }

  int get trackTotalDurationUs {
    var maxEnd =
        _project.originalTake.totalRecordedDurationUs + kLeadingSilenceUs;
    for (final note in displayedNotes) {
      if (note.endUs > maxEnd) maxEnd = note.endUs;
    }
    return math.max(maxEnd + 1000000, 4000000);
  }

  void clearNotice() {
    _lastNoticeMessage = null;
    _lastNoticeErrorKind = null;
  }

  void selectNote(String? noteId, {int? stepIndex}) {
    if (noteId == null) {
      if (_selectedNoteId == null &&
          _selectedStepIndex == null &&
          _pendingDraft == null) {
        return;
      }
      _pendingDraft = null;
      _selectedNoteId = null;
      _selectedStepIndex = null;
      notifyListeners();
      return;
    }
    if (_selectedNoteId == noteId && _selectedStepIndex == stepIndex) return;
    if (_pendingDraft != null && _pendingDraft!.noteId != noteId) {
      _pendingDraft = null;
    }
    _selectedNoteId = noteId;
    _selectedStepIndex = stepIndex;
    notifyListeners();
  }

  void clearSelection() {
    selectNote(null);
  }

  void resetForTutorial(
    List<EditableNote> nextNotes, {
    String? selectedNoteId,
  }) {
    _pendingDraft = null;
    _pitchSlideSession = null;
    _undoStack.clear();
    _redoStack.clear();
    _selectedNoteId = selectedNoteId;
    _selectedStepIndex = null;
    _project = _project.copyWith(
      notes: nextNotes,
      clearReferenceNoteId: true,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
  }

  void setLandscapeMode(bool landscape) {
    if (_isLandscape == landscape) return;
    _isLandscape = landscape;
    if (!landscape) {
      _isBigKeyboardOpen = false;
      _pendingDraft = null;
    } else {
      _isFloatingToolsOpen = true;
    }
    notifyListeners();
  }

  void setFloatingToolsOpen(bool open) {
    if (_isFloatingToolsOpen == open) return;
    _isFloatingToolsOpen = open;
    notifyListeners();
  }

  void openBigKeyboard() {
    if (!_isLandscape) return;
    _isBigKeyboardOpen = true;
    // Collapsing floating panel when big keyboard expands; user can re-open it above keyboard.
    _isFloatingToolsOpen = false;
    notifyListeners();
  }

  void closeBigKeyboard() {
    if (!_isBigKeyboardOpen && _pendingDraft == null) return;
    _isBigKeyboardOpen = false;
    _pendingDraft = null;
    notifyListeners();
  }

  void discardPendingDraft() {
    if (_pendingDraft == null) return;
    _pendingDraft = null;
    notifyListeners();
  }

  void setGridUs(int newGridUs) {
    final clamped = newGridUs.clamp(10000, 2000000);
    if (_project.gridUs == clamped) return;
    // Non-destructive: only updates project grid setting without modifying note timestamps.
    _project = _project.copyWith(
      gridUs: clamped,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
  }

  void toggleReferenceNote(String noteId) {
    _pendingDraft = null;
    if (!_project.notes.any((n) => n.id == noteId)) return;
    _pushUndo();
    if (_project.referenceNoteId == noteId) {
      _project = _project.copyWith(
        clearReferenceNoteId: true,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    } else {
      _project = _project.copyWith(
        referenceNoteId: noteId,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
    _saveProject();
    notifyListeners();
  }

  TranspositionResult applyPitchChange(
    String noteId,
    int targetMidi, {
    int? stepIndex,
    bool forceCommit = false,
  }) {
    if (targetMidi < kPianoMinMidi || targetMidi > kPianoMaxMidi) {
      const rejected = TranspositionResult.rejected(
        '目标音高超出钢琴音域 A0–C8',
        kind: TranspositionErrorKind.outOfPianoRange,
      );
      _lastNoticeMessage = rejected.errorMessage;
      _lastNoticeErrorKind = rejected.errorKind;
      notifyListeners();
      return rejected;
    }
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return const TranspositionResult.accepted();

    final baseNote = baseNotes[idx];
    final effectiveStepIndex =
        stepIndex ?? (_selectedNoteId == noteId ? _selectedStepIndex : null);
    final nextNotesRes = _computeNotesWithPitchChange(
      baseNotes: baseNotes,
      noteId: noteId,
      targetMidi: targetMidi,
      stepIndex: effectiveStepIndex,
    );
    if (nextNotesRes.error != null) {
      _lastNoticeMessage = nextNotesRes.error!.errorMessage;
      _lastNoticeErrorKind = nextNotesRes.error!.errorKind;
      notifyListeners();
      return nextNotesRes.error!;
    }
    var nextNotes = nextNotesRes.notes!;

    if (!forceCommit && _isLandscape && _isBigKeyboardOpen) {
      final existingDraft = _pendingDraft;
      if (existingDraft != null && existingDraft.noteId == noteId) {
        final dNote = existingDraft.draftNote;
        nextNotes = nextNotes
            .map((n) {
              if (n.id == noteId) {
                return n.copyWith(
                  startUs: dNote.startUs,
                  durationUs: dNote.durationUs,
                  timeEdited: dNote.timeEdited,
                  customSteps: dNote.customSteps != null
                      ? resolveNotePitchSteps(
                          n.copyWith(
                            durationUs: dNote.durationUs,
                            customSteps: dNote.customSteps,
                          ),
                          _project.originalTake,
                        )
                      : null,
                );
              }
              return n;
            })
            .toList(growable: false);
      }
      final updatedDraftNote = nextNotes[idx];
      _pendingDraft = PendingNoteDraft(
        noteId: noteId,
        originalNote: baseNote,
        draftNote: updatedDraftNote,
        previewAllNotes: nextNotes,
      );
      notifyListeners();
      return const TranspositionResult.accepted();
    }

    _pushUndo();
    _project = _project.copyWith(
      notes: nextNotes,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
    return const TranspositionResult.accepted();
  }

  ({List<EditableNote>? notes, TranspositionResult? error})
  _computeNotesWithPitchChange({
    required List<EditableNote> baseNotes,
    required String noteId,
    required int targetMidi,
    int? stepIndex,
  }) {
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return (notes: baseNotes, error: null);
    final baseNote = baseNotes[idx];
    final baseSteps = resolveNotePitchSteps(baseNote, _project.originalTake);
    final validStepIdx =
        (stepIndex != null &&
            baseSteps.length > 1 &&
            stepIndex >= 0 &&
            stepIndex < baseSteps.length)
        ? stepIndex
        : null;
    final isRef = _project.referenceNoteId == noteId;

    if (isRef) {
      final anchorMidi = validStepIdx != null
          ? baseSteps[validStepIdx].midi
          : baseNote.midi;
      final delta = targetMidi - anchorMidi;
      final boundsCheck = _validateWholeTrackShift(baseNotes, delta);
      if (!boundsCheck.accepted) {
        return (notes: null, error: boundsCheck);
      }
      final shifted = baseNotes
          .map(
            (n) => _shiftEditableNoteByDelta(
              n,
              delta,
              confirmPitch: n.id == noteId,
            ),
          )
          .toList(growable: false);
      return (notes: shifted, error: null);
    }

    final nextNotes = List<EditableNote>.from(baseNotes);
    if (validStepIdx != null) {
      final updatedSteps = List<PitchStepSegment>.from(baseSteps);
      updatedSteps[validStepIdx] = updatedSteps[validStepIdx].copyWith(
        midi: targetMidi,
      );
      nextNotes[idx] = baseNote.copyWith(
        midi: updatedSteps.first.midi,
        pitchConfirmed: true,
        customSteps: updatedSteps,
      );
    } else {
      final delta = targetMidi - baseNote.midi;
      nextNotes[idx] = _shiftEditableNoteByDelta(
        baseNote,
        delta,
        confirmPitch: true,
      );
    }
    return (notes: nextNotes, error: null);
  }

  EditableNote _shiftEditableNoteByDelta(
    EditableNote note,
    int delta, {
    bool confirmPitch = false,
  }) {
    final shiftedMidi = (note.midi + delta).clamp(
      kMinUnboundedMidi,
      kMaxUnboundedMidi,
    );
    List<PitchStepSegment>? shiftedCustom;
    if (note.customSteps != null && note.customSteps!.isNotEmpty) {
      shiftedCustom = note.customSteps!
          .map(
            (s) => s.copyWith(
              midi: (s.midi + delta).clamp(
                kMinUnboundedMidi,
                kMaxUnboundedMidi,
              ),
            ),
          )
          .toList(growable: false);
    }
    return note.copyWith(
      midi: shiftedMidi,
      pitchConfirmed: confirmPitch ? true : note.pitchConfirmed,
      customSteps: shiftedCustom,
    );
  }

  void beginPitchSlide(String noteId) {
    if (_pendingDraft != null) {
      _pendingDraft = null;
    }
    _pitchSlideSession = _PitchSlideSession(
      noteId: noteId,
      beforeNotes: _project.notes,
      beforeReferenceNoteId: _project.referenceNoteId,
      beforeSelectedNoteId: _selectedNoteId,
      beforeSelectedStepIndex: _selectedStepIndex,
    );
  }

  TranspositionResult updatePitchSlide(String noteId, int targetMidi) {
    if (targetMidi < kPianoMinMidi || targetMidi > kPianoMaxMidi) {
      return const TranspositionResult.rejected(
        '目标音高超出钢琴音域 A0–C8',
        kind: TranspositionErrorKind.outOfPianoRange,
      );
    }
    final res = _computeNotesWithPitchChange(
      baseNotes: _project.notes,
      noteId: noteId,
      targetMidi: targetMidi,
      stepIndex: _selectedStepIndex,
    );
    if (res.error != null) {
      _lastNoticeMessage = res.error!.errorMessage;
      _lastNoticeErrorKind = res.error!.errorKind;
      notifyListeners();
      return res.error!;
    }
    _pitchSlideSession?.hasChanged = true;
    _project = _project.copyWith(
      notes: res.notes!,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    return const TranspositionResult.accepted();
  }

  void endPitchSlide() {
    final session = _pitchSlideSession;
    _pitchSlideSession = null;
    if (session == null || !session.hasChanged) return;
    if (listEquals(session.beforeNotes, _project.notes)) return;

    _undoStack.add(
      _EditorSnapshot(
        notes: session.beforeNotes,
        referenceNoteId: session.beforeReferenceNoteId,
        selectedNoteId: session.beforeSelectedNoteId,
        selectedStepIndex: session.beforeSelectedStepIndex,
      ),
    );
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _saveProject();
    notifyListeners();
  }

  void commitOrPreviewMove(String noteId, int rawStartUs) {
    final snappedStart = snapToGridUs(rawStartUs, _project.gridUs, minUs: 0);
    _applyTimeEdit(
      noteId: noteId,
      newStartUs: snappedStart,
      newDurationUs: null,
    );
  }

  void commitOrPreviewMoveWithPitch(
    String noteId,
    int rawStartUs,
    int targetMidi, {
    int? stepIndex,
  }) {
    final snappedStart = snapToGridUs(rawStartUs, _project.gridUs, minUs: 0);
    if (targetMidi < kPianoMinMidi || targetMidi > kPianoMaxMidi) {
      commitOrPreviewMove(noteId, snappedStart);
      return;
    }
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;

    final pitchRes = _computeNotesWithPitchChange(
      baseNotes: baseNotes,
      noteId: noteId,
      targetMidi: targetMidi,
      stepIndex: stepIndex,
    );
    if (pitchRes.error != null) {
      _lastNoticeMessage = pitchRes.error!.errorMessage;
      _lastNoticeErrorKind = pitchRes.error!.errorKind;
      notifyListeners();
      return;
    }
    final updatedNotes = List<EditableNote>.from(pitchRes.notes!);
    updatedNotes[idx] = updatedNotes[idx].copyWith(
      startUs: snappedStart,
      timeEdited: true,
    );

    _pendingDraft = null;
    _pushUndo();
    _project = _project.copyWith(
      notes: updatedNotes,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
  }

  void commitOrPreviewResize(String noteId, int rawDurationUs) {
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;
    final current = _pendingDraft?.noteId == noteId
        ? _pendingDraft!.draftNote
        : baseNotes[idx];
    final steps = resolveNotePitchSteps(current, _project.originalTake);
    if (steps.length > 1) {
      // Resize only the last transition step so preceding glide steps stay intact.
      final lastStart = steps.last.startOffsetUs;
      final newLastDur = snapToGridUs(
        rawDurationUs - lastStart,
        _project.gridUs,
        minUs: _project.gridUs,
      );
      commitOrPreviewResizeStep(noteId, steps.length - 1, newLastDur);
      return;
    }

    final snappedDuration = snapToGridUs(
      rawDurationUs,
      _project.gridUs,
      minUs: _project.gridUs,
    );
    _applyTimeEdit(
      noteId: noteId,
      newStartUs: null,
      newDurationUs: snappedDuration,
    );
  }

  void commitOrPreviewResizeStep(
    String noteId,
    int stepIndex,
    int rawStepDurationUs, {
    bool forceCommit = false,
  }) {
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;

    final inDraftMode = !forceCommit && _isLandscape && _isBigKeyboardOpen;
    final currentList = (inDraftMode && _pendingDraft?.noteId == noteId)
        ? List<EditableNote>.from(_pendingDraft!.previewAllNotes)
        : List<EditableNote>.from(baseNotes);
    final currentNote = currentList[idx];
    final steps = resolveNotePitchSteps(currentNote, _project.originalTake);
    if (steps.length <= 1 || stepIndex < 0 || stepIndex >= steps.length) {
      final snapped = snapToGridUs(
        rawStepDurationUs,
        _project.gridUs,
        minUs: _project.gridUs,
      );
      _applyTimeEdit(
        noteId: noteId,
        newStartUs: null,
        newDurationUs: snapped,
        forceCommit: forceCommit,
      );
      return;
    }

    final newStepDur = snapToGridUs(
      rawStepDurationUs,
      _project.gridUs,
      minUs: _project.gridUs,
    );
    final oldStepDur = steps[stepIndex].durationUs;
    final deltaDur = newStepDur - oldStepDur;
    if (deltaDur == 0 && currentNote.customSteps != null) {
      return;
    }

    final updatedSteps = <PitchStepSegment>[];
    for (var i = 0; i < steps.length; i++) {
      final s = steps[i];
      if (i < stepIndex) {
        updatedSteps.add(s);
      } else if (i == stepIndex) {
        updatedSteps.add(
          PitchStepSegment(
            startOffsetUs: s.startOffsetUs,
            endOffsetUs: s.startOffsetUs + newStepDur,
            midi: s.midi,
          ),
        );
      } else {
        updatedSteps.add(
          PitchStepSegment(
            startOffsetUs: s.startOffsetUs + deltaDur,
            endOffsetUs: s.endOffsetUs + deltaDur,
            midi: s.midi,
          ),
        );
      }
    }
    final nextTotalDur = updatedSteps.last.endOffsetUs;
    final updatedNote = currentNote.copyWith(
      durationUs: nextTotalDur,
      customSteps: updatedSteps,
      timeEdited: true,
    );

    if (inDraftMode) {
      currentList[idx] = updatedNote;
      _pendingDraft = PendingNoteDraft(
        noteId: noteId,
        originalNote: baseNotes[idx],
        draftNote: updatedNote,
        previewAllNotes: currentList,
      );
      notifyListeners();
      return;
    }

    _pendingDraft = null;
    _pushUndo();
    currentList[idx] = updatedNote;
    _project = _project.copyWith(
      notes: currentList,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
  }

  void commitExactTimeEdit(
    String noteId,
    int startUs,
    int durationUs, {
    int? stepIndex,
  }) {
    final safeStart = snapToGridUs(startUs, _project.gridUs, minUs: 0);
    final safeDuration = snapToGridUs(
      durationUs,
      _project.gridUs,
      minUs: _project.gridUs,
    );
    if (stepIndex != null) {
      final baseNotes = _project.notes;
      final idx = baseNotes.indexWhere((n) => n.id == noteId);
      if (idx < 0) return;
      final baseNote = baseNotes[idx];
      final steps = resolveNotePitchSteps(baseNote, _project.originalTake);
      if (steps.length > 1 && stepIndex >= 0 && stepIndex < steps.length) {
        final deltaDur = safeDuration - steps[stepIndex].durationUs;
        final updatedSteps = <PitchStepSegment>[];
        for (var i = 0; i < steps.length; i++) {
          final s = steps[i];
          if (i < stepIndex) {
            updatedSteps.add(s);
          } else if (i == stepIndex) {
            updatedSteps.add(
              PitchStepSegment(
                startOffsetUs: s.startOffsetUs,
                endOffsetUs: s.startOffsetUs + safeDuration,
                midi: s.midi,
              ),
            );
          } else {
            updatedSteps.add(
              PitchStepSegment(
                startOffsetUs: s.startOffsetUs + deltaDur,
                endOffsetUs: s.endOffsetUs + deltaDur,
                midi: s.midi,
              ),
            );
          }
        }
        _pendingDraft = null;
        _pushUndo();
        final nextNotes = List<EditableNote>.from(baseNotes);
        nextNotes[idx] = baseNote.copyWith(
          startUs: safeStart,
          durationUs: updatedSteps.last.endOffsetUs,
          customSteps: updatedSteps,
          timeEdited: true,
        );
        _project = _project.copyWith(
          notes: nextNotes,
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        _saveProject();
        notifyListeners();
        return;
      }
    }
    _applyTimeEdit(
      noteId: noteId,
      newStartUs: safeStart,
      newDurationUs: safeDuration,
      forceCommit: true,
    );
  }

  void _applyTimeEdit({
    required String noteId,
    required int? newStartUs,
    required int? newDurationUs,
    bool forceCommit = false,
  }) {
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;

    if (!forceCommit && _isLandscape && _isBigKeyboardOpen) {
      final currentList = _pendingDraft?.noteId == noteId
          ? List<EditableNote>.from(_pendingDraft!.previewAllNotes)
          : List<EditableNote>.from(baseNotes);
      final currentNote = currentList[idx];
      final updated = currentNote.copyWith(
        startUs: newStartUs ?? currentNote.startUs,
        durationUs: newDurationUs ?? currentNote.durationUs,
        timeEdited: true,
      );
      currentList[idx] = updated;
      _pendingDraft = PendingNoteDraft(
        noteId: noteId,
        originalNote: baseNotes[idx],
        draftNote: updated,
        previewAllNotes: currentList,
      );
      notifyListeners();
      return;
    }

    final currentNote = baseNotes[idx];
    final targetStart = newStartUs ?? currentNote.startUs;
    final targetDuration = newDurationUs ?? currentNote.durationUs;
    if (targetStart == currentNote.startUs &&
        targetDuration == currentNote.durationUs) {
      return;
    }

    _pendingDraft = null;
    _pushUndo();
    final nextNotes = List<EditableNote>.from(baseNotes);
    nextNotes[idx] = currentNote.copyWith(
      startUs: targetStart,
      durationUs: targetDuration,
      timeEdited: true,
    );
    _project = _project.copyWith(
      notes: nextNotes,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
  }

  bool confirmPendingDraft() {
    final draft = _pendingDraft;
    if (draft == null) return false;
    _pushUndo();
    _project = _project.copyWith(
      notes: draft.previewAllNotes,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _pendingDraft = null;
    _saveProject();
    // Big keyboard intentionally remains open for fast sequential note confirmation.
    notifyListeners();
    return true;
  }

  void duplicateNote(String noteId) {
    _pendingDraft = null;
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;
    final src = baseNotes[idx];
    _pushUndo();
    _copyCounter++;
    final newId =
        '${src.id}_copy_${DateTime.now().microsecondsSinceEpoch}_$_copyCounter';
    final copy = src.copyWith(
      id: newId,
      startUs: src.startUs + _project.gridUs,
      timeEdited: true,
    );
    final nextNotes = List<EditableNote>.from(baseNotes)..add(copy);
    _project = _project.copyWith(
      notes: nextNotes,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _selectedNoteId = copy.id;
    _saveProject();
    notifyListeners();
  }

  void deleteNote(String noteId) {
    _pendingDraft = null;
    final baseNotes = _project.notes;
    final idx = baseNotes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return;
    _pushUndo();
    final nextNotes = List<EditableNote>.from(baseNotes)..removeAt(idx);
    final clearRef = _project.referenceNoteId == noteId;
    if (_selectedNoteId == noteId) {
      _selectedStepIndex = null;
      if (nextNotes.isEmpty) {
        _selectedNoteId = null;
      } else if (idx < nextNotes.length) {
        _selectedNoteId = nextNotes[idx].id;
      } else {
        _selectedNoteId = nextNotes.last.id;
      }
    }
    _project = _project.copyWith(
      notes: nextNotes,
      clearReferenceNoteId: clearRef,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _pendingDraft = null;
    _redoStack.add(
      _EditorSnapshot(
        notes: _project.notes,
        referenceNoteId: _project.referenceNoteId,
        selectedNoteId: _selectedNoteId,
        selectedStepIndex: _selectedStepIndex,
      ),
    );
    final prev = _undoStack.removeLast();
    _project = _project.copyWith(
      notes: prev.notes,
      referenceNoteId: prev.referenceNoteId,
      clearReferenceNoteId: prev.referenceNoteId == null,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _selectedNoteId = prev.selectedNoteId;
    _selectedStepIndex = prev.selectedStepIndex;
    _saveProject();
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _pendingDraft = null;
    _undoStack.add(
      _EditorSnapshot(
        notes: _project.notes,
        referenceNoteId: _project.referenceNoteId,
        selectedNoteId: _selectedNoteId,
        selectedStepIndex: _selectedStepIndex,
      ),
    );
    final next = _redoStack.removeLast();
    _project = _project.copyWith(
      notes: next.notes,
      referenceNoteId: next.referenceNoteId,
      clearReferenceNoteId: next.referenceNoteId == null,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _selectedNoteId = next.selectedNoteId;
    _selectedStepIndex = next.selectedStepIndex;
    _saveProject();
    notifyListeners();
  }

  ContinuationInsertResult insertRecordedTake({
    required int insertPointUs,
    required OriginalTake recordedTake,
  }) {
    if (recordedTake.notes.isEmpty) {
      return const ContinuationInsertResult(
        insertedCount: 0,
        tailShiftedCount: 0,
        tailShiftUs: 0,
      );
    }

    final safeInsertUs = insertPointUs < 0 ? 0 : insertPointUs;
    final nowMicros = DateTime.now().microsecondsSinceEpoch;
    final baseRawStartUs = recordedTake.notes
        .map((n) => n.rawStartUs)
        .reduce(math.min);

    final insertedNotes = <EditableNote>[];
    for (final raw in recordedTake.notes) {
      final rawDur = raw.rawDurationUs < 1000 ? 1000 : raw.rawDurationUs;
      final startUs = safeInsertUs + (raw.rawStartUs - baseRawStartUs);
      final List<PitchStepSegment> steps;
      if (recordedTake.touchMode == TouchMode.glide &&
          raw.pitchCurve.isNotEmpty) {
        steps = computeRawStepSegments(
          rawNote: raw,
          centerMidi: recordedTake.effectiveAnchorMidi,
          rangeSemitones: recordedTake.rangeSemitones,
          anchorNormalizedY: recordedTake.anchorNormalizedY,
          includeBlackKeys: recordedTake.includeBlackKeys,
        );
      } else {
        steps = <PitchStepSegment>[
          PitchStepSegment(
            startOffsetUs: 0,
            endOffsetUs: rawDur,
            midi: raw.initialEstimatedMidi,
          ),
        ];
      }
      final noteDur = math.max(1000, steps.last.endOffsetUs);
      _copyCounter++;
      insertedNotes.add(
        EditableNote(
          id: 'cont_${nowMicros}_${_copyCounter}_${raw.id}',
          sourceRawId: null,
          startUs: startUs,
          durationUs: noteDur,
          midi: steps.first.midi,
          pitchConfirmed: false,
          timeEdited: true,
          customSteps: steps.length > 1 ? steps : null,
        ),
      );
    }

    final newMelodyEndUs = insertedNotes.map((n) => n.endUs).reduce(math.max);
    final headNotes = <EditableNote>[];
    final tailNotes = <EditableNote>[];

    for (final note in _project.notes) {
      if (note.endUs <= safeInsertUs) {
        headNotes.add(note);
      } else if (note.startUs >= safeInsertUs) {
        tailNotes.add(note);
      } else {
        // Note straddles safeInsertUs -> split into head [start, safeInsertUs]
        // and tail [safeInsertUs, end], materializing glide steps independently.
        final cutOffsetUs = safeInsertUs - note.startUs;
        final steps = resolveNotePitchSteps(note, _project.originalTake);

        final headSteps = <PitchStepSegment>[];
        final tailSteps = <PitchStepSegment>[];
        for (final s in steps) {
          if (s.startOffsetUs < cutOffsetUs) {
            final end = math.min(s.endOffsetUs, cutOffsetUs);
            if (end > s.startOffsetUs) {
              headSteps.add(
                PitchStepSegment(
                  startOffsetUs: s.startOffsetUs,
                  endOffsetUs: end,
                  midi: s.midi,
                ),
              );
            }
          }
          if (s.endOffsetUs > cutOffsetUs) {
            final st = math.max(s.startOffsetUs, cutOffsetUs) - cutOffsetUs;
            final en = s.endOffsetUs - cutOffsetUs;
            if (en > st) {
              tailSteps.add(
                PitchStepSegment(
                  startOffsetUs: st,
                  endOffsetUs: en,
                  midi: s.midi,
                ),
              );
            }
          }
        }

        if (headSteps.isNotEmpty && cutOffsetUs >= 1000) {
          headNotes.add(
            EditableNote(
              id: note.id,
              sourceRawId: null,
              startUs: note.startUs,
              durationUs: cutOffsetUs,
              midi: headSteps.first.midi,
              pitchConfirmed: note.pitchConfirmed,
              timeEdited: true,
              customSteps: headSteps.length > 1 ? headSteps : null,
            ),
          );
        }

        final tailDurUs = note.endUs - safeInsertUs;
        if (tailSteps.isNotEmpty && tailDurUs >= 1000) {
          _copyCounter++;
          tailNotes.add(
            EditableNote(
              id: '${note.id}_split_${nowMicros}_$_copyCounter',
              sourceRawId: null,
              startUs: safeInsertUs,
              durationUs: tailDurUs,
              midi: tailSteps.first.midi,
              pitchConfirmed: note.pitchConfirmed,
              timeEdited: true,
              customSteps: tailSteps.length > 1 ? tailSteps : null,
            ),
          );
        }
      }
    }

    var tailShiftUs = 0;
    var shiftedTailNotes = const <EditableNote>[];
    if (tailNotes.isNotEmpty) {
      final earliestTailStartUs = tailNotes
          .map((n) => n.startUs)
          .reduce(math.min);
      final desiredTailStartUs = newMelodyEndUs + kContinuationGapUs;
      tailShiftUs = math.max(0, desiredTailStartUs - earliestTailStartUs);
      shiftedTailNotes = tailNotes
          .map(
            (n) => tailShiftUs > 0
                ? n.copyWith(startUs: n.startUs + tailShiftUs, timeEdited: true)
                : n,
          )
          .toList(growable: false);
    }

    final merged = <EditableNote>[
      ...headNotes,
      ...insertedNotes,
      ...shiftedTailNotes,
    ]..sort((a, b) => a.startUs.compareTo(b.startUs));

    _pendingDraft = null;
    _pushUndo();
    _selectedNoteId = null;
    _selectedStepIndex = null;
    _project = _project.copyWith(
      notes: merged,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _saveProject();
    notifyListeners();

    return ContinuationInsertResult(
      insertedCount: insertedNotes.length,
      tailShiftedCount: tailShiftUs > 0 ? shiftedTailNotes.length : 0,
      tailShiftUs: tailShiftUs,
    );
  }

  TranspositionResult _validateWholeTrackShift(
    List<EditableNote> notes,
    int delta,
  ) {
    if (delta == 0) return const TranspositionResult.accepted();
    for (final note in notes) {
      final bounds = resolveNotePitchBounds(note, _project.originalTake);
      if (bounds.minMidi + delta < kMinUnboundedMidi ||
          bounds.maxMidi + delta > kMaxUnboundedMidi) {
        return const TranspositionResult.rejected(
          '基准音移调后部分音符超出可表示范围，已拒绝整次移调',
          kind: TranspositionErrorKind.wholeTrackOutOfBounds,
        );
      }
    }
    return const TranspositionResult.accepted();
  }

  void _pushUndo() {
    _undoStack.add(
      _EditorSnapshot(
        notes: _project.notes,
        referenceNoteId: _project.referenceNoteId,
        selectedNoteId: _selectedNoteId,
        selectedStepIndex: _selectedStepIndex,
      ),
    );
    if (_undoStack.length > 100) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _saveProject() {
    if (_project.isRecordingIncomplete) {
      _project = _project.copyWith(isRecordingIncomplete: false);
    }
    final s = store;
    if (s != null) {
      unawaited(s.saveProject(_project));
    }
  }
}
