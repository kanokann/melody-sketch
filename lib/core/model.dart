import 'pitch_utils.dart';

const int kCurrentSchemaVersion = 1;
const int kLeadingSilenceUs = 1000000;
const int kContinuationGapUs = 500000;
const int kDefaultCenterMidi = 60;
const int kDefaultGridUs = 100000; // 0.10s

const bool kEnableTutorialFeature = bool.fromEnvironment(
  'ENABLE_TUTORIAL',
  defaultValue: true,
);
const int kCurrentTutorialRevision = 3;

enum TranspositionErrorKind { outOfPianoRange, wholeTrackOutOfBounds }

enum AppLanguage {
  zh('zh', '简体中文'),
  en('en', 'English');

  const AppLanguage(this.wire, this.nativeLabel);
  final String wire;
  final String nativeLabel;

  bool get isEn => this == AppLanguage.en;

  static AppLanguage fromWire(String? value) {
    return AppLanguage.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => AppLanguage.zh,
    );
  }
}

enum AppThemeMode {
  system('system', '跟随系统'),
  light('light', '浅色'),
  dark('dark', '深色');

  const AppThemeMode(this.wire, this.label);
  final String wire;
  final String label;

  static AppThemeMode fromWire(String? value) {
    return AppThemeMode.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => AppThemeMode.system,
    );
  }
}

enum MetronomePattern {
  twoFour('2/4', '2/4', 2),
  threeFour('3/4', '3/4', 3),
  fourFour('4/4', '4/4', 4),
  fiveFour('5/4', '5/4', 5),
  sixEight('6/8', '6/8', 6);

  const MetronomePattern(this.wire, this.label, this.beatsPerBar);
  final String wire;
  final String label;
  final int beatsPerBar;

  static MetronomePattern fromWire(String? value) {
    return MetronomePattern.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => MetronomePattern.fourFour,
    );
  }
}

enum TouchMode {
  fixed('fixed', '固定音高'),
  glide('glide', '动态滑音');

  const TouchMode(this.wire, this.label);
  final String wire;
  final String label;

  static TouchMode fromWire(String? value) {
    return TouchMode.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => TouchMode.fixed,
    );
  }
}

enum GlideAuditionMode {
  full('full', '完整播放'),
  firstNoteOnly('first_only', '只播放第一个音');

  const GlideAuditionMode(this.wire, this.label);
  final String wire;
  final String label;

  static GlideAuditionMode fromWire(String? value) {
    return GlideAuditionMode.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => GlideAuditionMode.full,
    );
  }
}

enum PitchSliderDismissMode {
  onRelease('on_release', '松手自动收起'),
  onTapBlank('on_tap_blank', '点击空白处收起');

  const PitchSliderDismissMode(this.wire, this.label);
  final String wire;
  final String label;

  static PitchSliderDismissMode fromWire(String? value) {
    return PitchSliderDismissMode.values.firstWhere(
      (e) => e.wire == value,
      orElse: () => PitchSliderDismissMode.onRelease,
    );
  }
}

class GlobalPreferences {
  const GlobalPreferences({
    this.defaultOctaves = 2.0,
    this.defaultTouchMode = TouchMode.fixed,
    this.defaultLiveMonitor = true,
    this.defaultIncludeBlackKeys = true,
    this.glideAuditionMode = GlideAuditionMode.full,
    this.pitchSliderDismissMode = PitchSliderDismissMode.onRelease,
    this.touchLineExtendSpeed = 1200.0,
    this.touchLineRetractSpeed = 1200.0,
    this.themeMode = AppThemeMode.system,
    this.metronomeBpm = 120,
    this.metronomePattern = MetronomePattern.fourFour,
    this.metronomeVolume = 0.75,
    this.tutorialCompleted = false,
    this.tutorialRevision = 0,
    this.language = AppLanguage.zh,
    this.languageSelected = false,
  });

  final double defaultOctaves;
  final TouchMode defaultTouchMode;
  final bool defaultLiveMonitor;
  final bool defaultIncludeBlackKeys;
  final GlideAuditionMode glideAuditionMode;
  final PitchSliderDismissMode pitchSliderDismissMode;
  final double touchLineExtendSpeed;
  final double touchLineRetractSpeed;
  final AppThemeMode themeMode;
  final int metronomeBpm;
  final MetronomePattern metronomePattern;
  final double metronomeVolume;
  final bool tutorialCompleted;
  final int tutorialRevision;
  final AppLanguage language;
  final bool languageSelected;

  GlobalPreferences copyWith({
    double? defaultOctaves,
    TouchMode? defaultTouchMode,
    bool? defaultLiveMonitor,
    bool? defaultIncludeBlackKeys,
    GlideAuditionMode? glideAuditionMode,
    PitchSliderDismissMode? pitchSliderDismissMode,
    double? touchLineExtendSpeed,
    double? touchLineRetractSpeed,
    AppThemeMode? themeMode,
    int? metronomeBpm,
    MetronomePattern? metronomePattern,
    double? metronomeVolume,
    bool? tutorialCompleted,
    int? tutorialRevision,
    AppLanguage? language,
    bool? languageSelected,
  }) {
    return GlobalPreferences(
      defaultOctaves: defaultOctaves ?? this.defaultOctaves,
      defaultTouchMode: defaultTouchMode ?? this.defaultTouchMode,
      defaultLiveMonitor: defaultLiveMonitor ?? this.defaultLiveMonitor,
      defaultIncludeBlackKeys:
          defaultIncludeBlackKeys ?? this.defaultIncludeBlackKeys,
      glideAuditionMode: glideAuditionMode ?? this.glideAuditionMode,
      pitchSliderDismissMode:
          pitchSliderDismissMode ?? this.pitchSliderDismissMode,
      touchLineExtendSpeed: touchLineExtendSpeed ?? this.touchLineExtendSpeed,
      touchLineRetractSpeed:
          touchLineRetractSpeed ?? this.touchLineRetractSpeed,
      themeMode: themeMode ?? this.themeMode,
      metronomeBpm: metronomeBpm ?? this.metronomeBpm,
      metronomePattern: metronomePattern ?? this.metronomePattern,
      metronomeVolume: metronomeVolume ?? this.metronomeVolume,
      tutorialCompleted: tutorialCompleted ?? this.tutorialCompleted,
      tutorialRevision: tutorialRevision ?? this.tutorialRevision,
      language: language ?? this.language,
      languageSelected: languageSelected ?? this.languageSelected,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': kCurrentSchemaVersion,
    'defaultOctaves': defaultOctaves,
    'defaultTouchMode': defaultTouchMode.wire,
    'defaultLiveMonitor': defaultLiveMonitor,
    'defaultIncludeBlackKeys': defaultIncludeBlackKeys,
    'glideAuditionMode': glideAuditionMode.wire,
    'pitchSliderDismissMode': pitchSliderDismissMode.wire,
    'touchLineExtendSpeed': touchLineExtendSpeed,
    'touchLineRetractSpeed': touchLineRetractSpeed,
    'themeMode': themeMode.wire,
    'metronomeBpm': metronomeBpm,
    'metronomePattern': metronomePattern.wire,
    'metronomeVolume': metronomeVolume,
    'tutorialCompleted': tutorialCompleted,
    'tutorialRevision': tutorialRevision,
    'language': language.wire,
    'languageSelected': languageSelected,
  };

  factory GlobalPreferences.fromJson(Map<String, Object?> json) {
    final octRaw = (json['defaultOctaves'] as num?)?.toDouble() ?? 2.0;
    final octClamped = (octRaw * 2).round().clamp(2, 8) / 2.0;
    final extSpeed =
        ((json['touchLineExtendSpeed'] as num?)?.toDouble() ?? 1200.0).clamp(
          200.0,
          3000.0,
        );
    final retSpeed =
        ((json['touchLineRetractSpeed'] as num?)?.toDouble() ?? 1200.0).clamp(
          200.0,
          3000.0,
        );
    final bpm = ((json['metronomeBpm'] as num?)?.toInt() ?? 120).clamp(40, 240);
    final metVol = ((json['metronomeVolume'] as num?)?.toDouble() ?? 0.75)
        .clamp(0.0, 1.0);
    return GlobalPreferences(
      defaultOctaves: octClamped,
      defaultTouchMode: TouchMode.fromWire(json['defaultTouchMode'] as String?),
      defaultLiveMonitor: json['defaultLiveMonitor'] as bool? ?? true,
      defaultIncludeBlackKeys: json['defaultIncludeBlackKeys'] as bool? ?? true,
      glideAuditionMode: GlideAuditionMode.fromWire(
        json['glideAuditionMode'] as String?,
      ),
      pitchSliderDismissMode: PitchSliderDismissMode.fromWire(
        json['pitchSliderDismissMode'] as String?,
      ),
      touchLineExtendSpeed: extSpeed,
      touchLineRetractSpeed: retSpeed,
      themeMode: AppThemeMode.fromWire(json['themeMode'] as String?),
      metronomeBpm: bpm,
      metronomePattern: MetronomePattern.fromWire(
        json['metronomePattern'] as String?,
      ),
      metronomeVolume: metVol,
      tutorialCompleted: json['tutorialCompleted'] as bool? ?? false,
      tutorialRevision: ((json['tutorialRevision'] as num?)?.toInt() ?? 0)
          .clamp(0, 1000000),
      language: AppLanguage.fromWire(json['language'] as String?),
      languageSelected: json['languageSelected'] as bool? ?? false,
    );
  }
}

class PitchStepSegment {
  const PitchStepSegment({
    required this.startOffsetUs,
    required this.endOffsetUs,
    required this.midi,
  });

  final int startOffsetUs;
  final int endOffsetUs;
  final int midi;

  int get durationUs => endOffsetUs - startOffsetUs;

  PitchStepSegment copyWith({int? startOffsetUs, int? endOffsetUs, int? midi}) {
    return PitchStepSegment(
      startOffsetUs: startOffsetUs ?? this.startOffsetUs,
      endOffsetUs: endOffsetUs ?? this.endOffsetUs,
      midi: midi ?? this.midi,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'startOffsetUs': startOffsetUs,
    'endOffsetUs': endOffsetUs,
    'midi': midi,
  };

  factory PitchStepSegment.fromJson(Map<String, Object?> json) {
    final start = (json['startOffsetUs'] as num).toInt().clamp(0, 1 << 50);
    final end = (json['endOffsetUs'] as num).toInt().clamp(start + 1, 1 << 50);
    return PitchStepSegment(
      startOffsetUs: start,
      endOffsetUs: end,
      midi: (json['midi'] as num).toInt().clamp(
        kMinUnboundedMidi,
        kMaxUnboundedMidi,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PitchStepSegment &&
      other.startOffsetUs == startOffsetUs &&
      other.endOffsetUs == endOffsetUs &&
      other.midi == midi;

  @override
  int get hashCode => Object.hash(startOffsetUs, endOffsetUs, midi);
}

class PitchCurvePoint {
  const PitchCurvePoint({required this.offsetUs, required this.normalizedY});

  final int offsetUs;
  final double normalizedY;

  Map<String, Object?> toJson() => <String, Object?>{
    'offsetUs': offsetUs,
    'normalizedY': normalizedY,
  };

  factory PitchCurvePoint.fromJson(Map<String, Object?> json) {
    return PitchCurvePoint(
      offsetUs: (json['offsetUs'] as num).toInt(),
      normalizedY: (json['normalizedY'] as num).toDouble().clamp(0.0, 1.0),
    );
  }
}

class RawRecordedNote {
  RawRecordedNote({
    required this.id,
    required this.rawStartUs,
    required this.rawDurationUs,
    required this.rawNormalizedY,
    required this.initialEstimatedMidi,
    List<PitchCurvePoint> pitchCurve = const <PitchCurvePoint>[],
  }) : pitchCurve = List<PitchCurvePoint>.unmodifiable(pitchCurve);

  final String id;
  final int rawStartUs;
  final int rawDurationUs;
  final double rawNormalizedY;
  final int initialEstimatedMidi;
  final List<PitchCurvePoint> pitchCurve;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'rawStartUs': rawStartUs,
    'rawDurationUs': rawDurationUs,
    'rawNormalizedY': rawNormalizedY,
    'initialEstimatedMidi': initialEstimatedMidi,
    'pitchCurve': pitchCurve.map((e) => e.toJson()).toList(growable: false),
  };

  factory RawRecordedNote.fromJson(Map<String, Object?> json) {
    final curveRaw = json['pitchCurve'] as List<Object?>? ?? const <Object?>[];
    return RawRecordedNote(
      id: json['id'] as String,
      rawStartUs: (json['rawStartUs'] as num).toInt(),
      rawDurationUs: (json['rawDurationUs'] as num).toInt(),
      rawNormalizedY: (json['rawNormalizedY'] as num).toDouble().clamp(
        0.0,
        1.0,
      ),
      initialEstimatedMidi: (json['initialEstimatedMidi'] as num).toInt().clamp(
        kMinUnboundedMidi,
        kMaxUnboundedMidi,
      ),
      pitchCurve: curveRaw
          .map((e) => PitchCurvePoint.fromJson(e! as Map<String, Object?>))
          .toList(growable: false),
    );
  }
}

class OriginalTake {
  OriginalTake({
    required this.centerMidi,
    required this.octaves,
    required this.touchMode,
    required this.liveMonitorEnabled,
    required this.totalRecordedDurationUs,
    this.initialBaseMidi,
    this.anchorNormalizedY = 0.5,
    this.includeBlackKeys = true,
    List<RawRecordedNote> notes = const <RawRecordedNote>[],
  }) : notes = List<RawRecordedNote>.unmodifiable(notes);

  final int centerMidi;
  final double octaves;
  final TouchMode touchMode;
  final bool liveMonitorEnabled;
  final int totalRecordedDurationUs;
  final int? initialBaseMidi;
  final double anchorNormalizedY;
  final bool includeBlackKeys;
  final List<RawRecordedNote> notes;

  int get rangeSemitones => (octaves * 12).round();
  int get effectiveAnchorMidi => initialBaseMidi ?? centerMidi;

  Map<String, Object?> toJson() => <String, Object?>{
    'centerMidi': centerMidi,
    'octaves': octaves,
    'touchMode': touchMode.wire,
    'liveMonitorEnabled': liveMonitorEnabled,
    'totalRecordedDurationUs': totalRecordedDurationUs,
    if (initialBaseMidi != null) 'initialBaseMidi': initialBaseMidi,
    'anchorNormalizedY': anchorNormalizedY,
    'includeBlackKeys': includeBlackKeys,
    'notes': notes.map((e) => e.toJson()).toList(growable: false),
  };

  factory OriginalTake.fromJson(Map<String, Object?> json) {
    final notesRaw = json['notes'] as List<Object?>? ?? const <Object?>[];
    final baseRaw = (json['initialBaseMidi'] as num?)?.toInt();
    return OriginalTake(
      centerMidi: (json['centerMidi'] as num).toInt().clamp(0, 127),
      octaves: (json['octaves'] as num).toDouble(),
      touchMode: TouchMode.fromWire(json['touchMode'] as String?),
      liveMonitorEnabled: json['liveMonitorEnabled'] as bool? ?? true,
      totalRecordedDurationUs: (json['totalRecordedDurationUs'] as num).toInt(),
      initialBaseMidi: baseRaw?.clamp(kPianoMinMidi, kPianoMaxMidi),
      anchorNormalizedY:
          ((json['anchorNormalizedY'] as num?)?.toDouble() ?? 0.5).clamp(
            0.0,
            1.0,
          ),
      includeBlackKeys: json['includeBlackKeys'] as bool? ?? true,
      notes: notesRaw
          .map((e) => RawRecordedNote.fromJson(e! as Map<String, Object?>))
          .toList(growable: false),
    );
  }
}

class EditableNote {
  const EditableNote({
    required this.id,
    this.sourceRawId,
    required this.startUs,
    required this.durationUs,
    required this.midi,
    this.pitchConfirmed = false,
    this.timeEdited = false,
    this.customSteps,
  });

  final String id;
  final String? sourceRawId;
  final int startUs;
  final int durationUs;
  final int midi;
  final bool pitchConfirmed;
  final bool timeEdited;
  final List<PitchStepSegment>? customSteps;

  int get endUs => startUs + durationUs;

  EditableNote copyWith({
    String? id,
    String? sourceRawId,
    int? startUs,
    int? durationUs,
    int? midi,
    bool? pitchConfirmed,
    bool? timeEdited,
    List<PitchStepSegment>? customSteps,
    bool clearCustomSteps = false,
  }) {
    final resolvedSteps = clearCustomSteps
        ? null
        : (customSteps == null
              ? this.customSteps
              : List<PitchStepSegment>.unmodifiable(customSteps));
    return EditableNote(
      id: id ?? this.id,
      sourceRawId: sourceRawId ?? this.sourceRawId,
      startUs: startUs ?? this.startUs,
      durationUs: durationUs ?? this.durationUs,
      midi: midi ?? this.midi,
      pitchConfirmed: pitchConfirmed ?? this.pitchConfirmed,
      timeEdited: timeEdited ?? this.timeEdited,
      customSteps: resolvedSteps,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'sourceRawId': sourceRawId,
    'startUs': startUs,
    'durationUs': durationUs,
    'midi': midi,
    'pitchConfirmed': pitchConfirmed,
    'timeEdited': timeEdited,
    if (customSteps != null)
      'customSteps': customSteps!
          .map((e) => e.toJson())
          .toList(growable: false),
  };

  factory EditableNote.fromJson(Map<String, Object?> json) {
    final stepsRaw = json['customSteps'] as List<Object?>?;
    return EditableNote(
      id: json['id'] as String,
      sourceRawId: json['sourceRawId'] as String?,
      startUs: (json['startUs'] as num).toInt().clamp(0, 1 << 50),
      durationUs: (json['durationUs'] as num).toInt().clamp(1, 1 << 50),
      midi: (json['midi'] as num).toInt().clamp(
        kMinUnboundedMidi,
        kMaxUnboundedMidi,
      ),
      pitchConfirmed: json['pitchConfirmed'] as bool? ?? false,
      timeEdited: json['timeEdited'] as bool? ?? false,
      customSteps: stepsRaw == null
          ? null
          : List<PitchStepSegment>.unmodifiable(
              stepsRaw.map(
                (e) => PitchStepSegment.fromJson(e! as Map<String, Object?>),
              ),
            ),
    );
  }

  static bool _stepsEqual(
    List<PitchStepSegment>? a,
    List<PitchStepSegment>? b,
  ) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is EditableNote &&
      other.id == id &&
      other.sourceRawId == sourceRawId &&
      other.startUs == startUs &&
      other.durationUs == durationUs &&
      other.midi == midi &&
      other.pitchConfirmed == pitchConfirmed &&
      other.timeEdited == timeEdited &&
      _stepsEqual(other.customSteps, customSteps);

  @override
  int get hashCode => Object.hash(
    id,
    sourceRawId,
    startUs,
    durationUs,
    midi,
    pitchConfirmed,
    timeEdited,
    customSteps == null ? null : Object.hashAll(customSteps!),
  );
}

class SketchProject {
  SketchProject({
    this.schemaVersion = kCurrentSchemaVersion,
    required this.id,
    required this.title,
    required this.createdAtMs,
    required this.updatedAtMs,
    required this.originalTake,
    required List<EditableNote> notes,
    this.referenceNoteId,
    this.gridUs = kDefaultGridUs,
    this.isRecordingIncomplete = false,
  }) : notes = List<EditableNote>.unmodifiable(notes);

  final int schemaVersion;
  final String id;
  final String title;
  final int createdAtMs;
  final int updatedAtMs;
  final OriginalTake originalTake;
  final List<EditableNote> notes;
  final String? referenceNoteId;
  final int gridUs;
  final bool isRecordingIncomplete;

  static List<EditableNote> buildInitialTrackNotes(OriginalTake take) {
    return take.notes
        .map(
          (raw) => EditableNote(
            id: 'note_${raw.id}',
            sourceRawId: raw.id,
            startUs: raw.rawStartUs + kLeadingSilenceUs,
            durationUs: raw.rawDurationUs < 1000 ? 1000 : raw.rawDurationUs,
            midi: raw.initialEstimatedMidi,
            pitchConfirmed: false,
            timeEdited: false,
          ),
        )
        .toList(growable: false);
  }

  factory SketchProject.fromTake({
    required String id,
    required String title,
    required int createdAtMs,
    required int updatedAtMs,
    required OriginalTake take,
    int gridUs = kDefaultGridUs,
    bool isRecordingIncomplete = false,
  }) {
    final initialNotes = buildInitialTrackNotes(take);
    return SketchProject(
      id: id,
      title: title,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs,
      originalTake: take,
      notes: initialNotes,
      referenceNoteId: (take.initialBaseMidi != null && initialNotes.isNotEmpty)
          ? initialNotes.first.id
          : null,
      gridUs: gridUs,
      isRecordingIncomplete: isRecordingIncomplete,
    );
  }

  SketchProject copyWith({
    String? title,
    int? updatedAtMs,
    OriginalTake? originalTake,
    List<EditableNote>? notes,
    String? referenceNoteId,
    bool clearReferenceNoteId = false,
    int? gridUs,
    bool? isRecordingIncomplete,
  }) {
    return SketchProject(
      schemaVersion: schemaVersion,
      id: id,
      title: title ?? this.title,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      originalTake: originalTake ?? this.originalTake,
      notes: notes ?? this.notes,
      referenceNoteId: clearReferenceNoteId
          ? null
          : (referenceNoteId ?? this.referenceNoteId),
      gridUs: gridUs ?? this.gridUs,
      isRecordingIncomplete:
          isRecordingIncomplete ?? this.isRecordingIncomplete,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'id': id,
    'title': title,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
    'originalTake': originalTake.toJson(),
    'notes': notes.map((e) => e.toJson()).toList(growable: false),
    'referenceNoteId': referenceNoteId,
    'gridUs': gridUs,
    'isRecordingIncomplete': isRecordingIncomplete,
  };

  factory SketchProject.fromJson(Map<String, Object?> json) {
    final version = (json['schemaVersion'] as num?)?.toInt();
    if (version == null || version > kCurrentSchemaVersion || version < 1) {
      throw FormatException('不支持的项目数据版本: $version');
    }
    final notesRaw = json['notes'] as List<Object?>? ?? const <Object?>[];
    final grid = ((json['gridUs'] as num?)?.toInt() ?? kDefaultGridUs).clamp(
      10000,
      2000000,
    );
    return SketchProject(
      schemaVersion: version,
      id: json['id'] as String,
      title: json['title'] as String,
      createdAtMs: (json['createdAtMs'] as num).toInt(),
      updatedAtMs: (json['updatedAtMs'] as num).toInt(),
      originalTake: OriginalTake.fromJson(
        json['originalTake']! as Map<String, Object?>,
      ),
      notes: notesRaw
          .map((e) => EditableNote.fromJson(e! as Map<String, Object?>))
          .toList(growable: false),
      referenceNoteId: json['referenceNoteId'] as String?,
      gridUs: grid,
      isRecordingIncomplete: json['isRecordingIncomplete'] as bool? ?? false,
    );
  }
}
