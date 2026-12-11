import 'model.dart';
import 'pitch_utils.dart';

class TutorialStepCopy {
  const TutorialStepCopy({required this.title, required this.body});

  final String title;
  final String body;
}

class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  bool get isEn => language.isEn;

  String get appName => 'Melody Sketch';

  // Common actions
  String get cancel => isEn ? 'Cancel' : '取消';
  String get save => isEn ? 'Save' : '保存';
  String get delete => isEn ? 'Delete' : '删除';
  String get retry => isEn ? 'Retry' : '重试';
  String get apply => isEn ? 'Apply' : '应用';
  String get settings => isEn ? 'Settings' : '设置';

  // First-launch language picker
  String get firstLangTitle => '选择语言 / Choose Language';
  String get firstLangSubtitle =>
      '请选择界面语言，可随时在设置中切换。\nChoose your interface language (changeable anytime in Settings).';
  String get firstLangConfirmZh => '确认并继续';
  String get firstLangConfirmEn => 'Continue';

  // Home page
  String loadDirFailed(Object error) =>
      isEn ? 'Failed to load sketches directory: $error' : '加载本地项目目录失败：$error';
  String get tutorialTooltip => isEn ? 'Tutorial' : '新手教程';
  String switchToLightTooltip(bool isDark) => isDark
      ? (isEn ? 'Switch to Light Mode' : '切换为浅色模式')
      : (isEn ? 'Switch to Dark Mode' : '切换为深色模式');
  String get defaultSettingsTitle => isEn ? 'Default Settings' : '默认设置';
  String get homeHeroTitle =>
      isEn ? 'Sketch First, Refine Later' : '先记录旋律，再确定音符';
  String get homeHeroSubtitle => isEn
      ? 'No music theory needed: tap or glide on touch pad to capture ideas, then fine-tune pitch and timing on the visual roll and export standard MIDI.'
      : '无需乐理与五线谱基础：单指自由上下滑动捕捉灵感，可视化轨道精细校准音高与时值，导出标准 MIDI。';
  String get newProjectBtn => isEn ? 'New Sketch' : '新建旋律项目';
  String corruptedBannerTitle(int count) => isEn
      ? '$count corrupted or unsupported file(s) found'
      : '检测到 $count 个损坏或版本不兼容的文件';
  String get corruptedBannerSubtitle =>
      isEn ? 'Originals kept intact. Tap for details.' : '原文件已保留，点击查看详情';
  String get recentProjects => isEn ? 'Recent Sketches' : '最近项目';
  String get longPressToRenameHint =>
      isEn ? 'Long press to rename' : '长按项目可重命名';
  String get emptyProjectsHint => isEn
      ? 'No saved sketches yet. Tap "New Sketch" above to start.'
      : '还没有保存的旋律草稿，点击上方「新建旋律项目」开始创作。';
  String get recoverableBadge => isEn ? 'Recoverable' : '中断可恢复';
  String projectSummary(
    int noteCount,
    double octaves,
    TouchMode mode,
    String updated,
  ) {
    if (isEn) {
      final nUnit = noteCount == 1 ? 'note' : 'notes';
      return '$noteCount $nUnit · ${octaves.toStringAsFixed(1)} oct · ${touchModeLabel(mode)}\nUpdated $updated';
    }
    return '$noteCount 个音符 · ${octaves.toStringAsFixed(1)} 个八度 · ${touchModeLabel(mode)}\n更新于 $updated';
  }

  String get deleteProjectTooltip => isEn ? 'Delete sketch' : '删除项目';
  String get deleteDialogTitle => isEn ? 'Delete Sketch' : '确认删除项目';
  String deleteDialogMessage(String title) => isEn
      ? 'Delete "$title"? This action cannot be undone.'
      : '确定删除「$title」吗？删除后将无法恢复。';
  String get corruptedDialogTitle =>
      isEn ? 'Corrupted or Unsupported Files' : '发现异常或损坏的项目文件';
  String get corruptedDialogDesc => isEn
      ? 'To protect your data, original files were preserved without modification:'
      : '为保护数据安全，系统已自动保留原文件，未做覆盖或删除：';
  String get removeCorruptedFile => isEn ? 'Remove This File' : '手动移除此损坏文件';
  String get keepAndClose => isEn ? 'Keep Files & Close' : '保留原文件并关闭';
  String get renameDialogTitle => isEn ? 'Rename Sketch' : '重命名项目';
  String get projectTitleLabel => isEn ? 'Sketch Name' : '项目名称';
  String get projectTitleEmptyError =>
      isEn ? 'Sketch name cannot be empty' : '项目名称不能为空';
  String renamedSnack(String title) =>
      isEn ? 'Renamed to "$title"' : '已重命名为「$title」';

  // Shared enum labels
  String themeModeLabel(AppThemeMode mode) => switch (mode) {
    AppThemeMode.system => isEn ? 'System' : '跟随系统',
    AppThemeMode.light => isEn ? 'Light' : '浅色',
    AppThemeMode.dark => isEn ? 'Dark' : '深色',
  };

  String touchModeLabel(TouchMode mode) => switch (mode) {
    TouchMode.fixed => isEn ? 'Fixed Pitch' : '固定音高',
    TouchMode.glide => isEn ? 'Pitch Glide' : '动态滑音',
  };

  String glideAuditionLabel(GlideAuditionMode mode) => switch (mode) {
    GlideAuditionMode.full => isEn ? 'Full Glide' : '完整播放',
    GlideAuditionMode.firstNoteOnly => isEn ? 'First Step Only' : '只播放第一个音',
  };

  String pitchSliderDismissLabel(PitchSliderDismissMode mode) => switch (mode) {
    PitchSliderDismissMode.onRelease => isEn ? 'On Release' : '松手自动收起',
    PitchSliderDismissMode.onTapBlank => isEn ? 'Tap Outside' : '点击空白处收起',
  };

  // Settings page
  String get settingsInfoNote => isEn
      ? 'Default settings apply only to new sketches and will not alter existing projects.'
      : '修改全局默认参数仅作用于之后新建的旋律项目，不会改变任何已创建或已保存项目的录制参数。';
  String get languageSectionTitle => isEn ? 'Language / 语言' : '界面语言 / Language';
  String get themeSectionTitle => isEn ? 'Appearance' : '外观主题';
  String get defaultOctavesSectionTitle =>
      isEn ? 'Default Pitch Range for New Sketches' : '新建项目默认音高范围';
  String defaultOctavesDetail(double octaves) {
    final semis = (octaves * 12).round();
    return isEn
        ? '${octaves.toStringAsFixed(1)} Octaves ($semis Semitones, Center C4)'
        : '${octaves.toStringAsFixed(1)} 个八度（$semis 个半音，中心 C4）';
  }

  String octavesSliderBadge(double octaves) => isEn
      ? '${octaves.toStringAsFixed(1)} oct'
      : '${octaves.toStringAsFixed(1)} 八度';
  String get defaultTouchModeTitle => isEn ? 'Default Touch Mode' : '默认触摸模式';
  String get defaultLiveMonitorTitle =>
      isEn ? 'Enable Live Monitoring by Default' : '默认开启实时试听';
  String get defaultLiveMonitorSubtitle => isEn
      ? 'Can still be toggled per take before recording'
      : '录制准备页仍可针对单次录制单独开关';
  String get defaultBlackKeysTitle =>
      isEn ? 'Include Black Keys by Default' : '录制默认包含黑键';
  String get defaultBlackKeysSubtitle => isEn
      ? 'When off, recording snaps to white keys only (editor remains unrestricted)'
      : '关闭后录制仅触发白键（进入编辑界面仍可移至黑键）';
  String get touchLineAnimTitle =>
      isEn ? 'Recording Touch-Line Animation' : '录制触控横线动效';
  String get touchLineAnimRecommend => isEn
      ? 'Recommended: 800 – 1800 dp/s (crisp response on fast taps)'
      : '推荐速度范围：800 – 1800 dp/s（快速点击时干脆清晰）';
  String touchLineExtendLabel(int speed) =>
      isEn ? 'Extend Speed: $speed dp/s' : '横线延伸速度：$speed dp/s';
  String touchLineRetractLabel(int speed) =>
      isEn ? 'Retract Speed: $speed dp/s' : '横线收回速度：$speed dp/s';
  String get slowLineWarning => isEn
      ? 'Speed is below the 800 dp/s threshold. Rapid taps or glides may leave multiple lines visible simultaneously.'
      : '当前延伸或收回速度低于推荐下限（800 dp/s），连续点击或滑音时可能导致多条横线同时滞留在页面内。';
  String get editorInteractionTitle => isEn ? 'Editor Behavior' : '编辑器交互设置';
  String get glideAuditionTitle =>
      isEn ? 'Glide Note Tap Audition' : '点击滑音时试听方式';
  String get pitchSliderDismissTitle =>
      isEn ? 'Pitch Slider Auto-Dismiss' : '单音音高滑块收起方式';
  String get licensesSectionTitle =>
      isEn ? 'Piano Soundbank & Open-Source Licenses' : '钢琴音源与开源许可';
  String get licensesCardText => isEn
      ? 'Salamander Grand Piano V3 (Yamaha C5)\nAuthor: Alexander Holm\nLicense: Creative Commons Attribution 3.0 Unported (CC BY 3.0)'
      : 'Salamander Grand Piano V3 (Yamaha C5)\n作者：Alexander Holm\n许可协议：Creative Commons Attribution 3.0 Unported (CC BY 3.0)';
  String get viewAllLicenses => isEn ? 'View All Licenses' : '查看全部开源许可';

  // Setup page
  String get setupTitle => isEn ? 'Recording Setup' : '录制准备';
  String defaultDraftTitle(String mmDdHhMm) =>
      isEn ? 'Melody Sketch $mmDdHhMm' : '旋律草稿 $mmDdHhMm';
  String get untitledSketch => isEn ? 'Untitled Sketch' : '未命名旋律';
  String get referencePitchTitle => isEn ? 'Reference Pitch' : '录制基准音';
  String get baseModeDefaultLabel => isEn ? 'Default (C4)' : '默认中央 C4';
  String get baseModeCustomLabel => isEn ? 'Custom Note' : '指定基准音';
  String currentBaseLabel(int midi) =>
      isEn ? 'Reference: ${midiToName(midi)}' : '当前基准音：${midiToName(midi)}';
  String get customBaseFirstTouchHint =>
      isEn ? 'First touch sets this pitch & line' : '首触按下即设为该音与基准线';
  String get defaultBaseDesc => isEn
      ? 'Centered on C4; pitch span distributes evenly up and down.'
      : '保持中央位置为 C4；音高范围居中分布。';
  String get setupOctavesTitle => isEn ? 'Session Pitch Range' : '本次音高范围';
  String outOfLowRangeBound(int minMidi) => isEn
      ? '<${midiToName(minMidi)} (Out)'
      : '低于 ${midiToName(minMidi)}（可能超出）';
  String outOfHighRangeBound(int maxMidi) => isEn
      ? '>${midiToName(maxMidi)} (Out)'
      : '高于 ${midiToName(maxMidi)}（可能超出）';
  String setupOctavesSummary({
    required double octaves,
    required bool useCustomBase,
    required int anchorMidi,
    required int lowDefaultMidi,
    required int highDefaultMidi,
    required String customLowDesc,
    required String customHighDesc,
  }) {
    if (isEn) {
      return useCustomBase
          ? '${octaves.toStringAsFixed(1)} Octaves (Ref ${midiToName(anchorMidi)}, up to $customLowDesc – $customHighDesc)'
          : '${octaves.toStringAsFixed(1)} Octaves (${midiToName(lowDefaultMidi)} – ${midiToName(highDefaultMidi)}, Center C4)';
    }
    return useCustomBase
        ? '${octaves.toStringAsFixed(1)} 个八度（基准音 ${midiToName(anchorMidi)}，极限可达 $customLowDesc – $customHighDesc）'
        : '${octaves.toStringAsFixed(1)} 个八度（${midiToName(lowDefaultMidi)} – ${midiToName(highDefaultMidi)}，中心 C4）';
  }

  String get setupTouchModeTitle => isEn ? 'Touch Recording Mode' : '触摸录制模式';
  String setupTouchModeDesc(TouchMode mode) {
    if (mode == TouchMode.fixed) {
      return isEn
          ? 'Fixed Pitch: Locks starting pitch on touch down; sliding does not change pitch.'
          : '固定音高：按下即锁定起始音高，滑动不改变当前音符。';
    }
    return isEn
        ? 'Pitch Glide: Keeps one touch as a single note with stepped semitone glissando transitions.'
        : '动态滑音：保留单次按压为单个音符，跨满半音阶梯直接切换发声。';
  }

  String get setupLiveMonitorTitle =>
      isEn ? 'Live Input Monitoring' : '本次录制实时试听';
  String get setupLiveMonitorSubtitle => isEn
      ? 'When off, records silently while capturing identical touch data'
      : '关闭后全程静音采集，生成完全等价的触摸旋律数据';
  String get setupIncludeBlackKeysTitle => isEn ? 'Include Black Keys' : '包含黑键';
  String get setupIncludeBlackKeysSubtitle => isEn
      ? 'When off, taps & glides snap to white keys; editor can still move notes to black keys'
      : '关闭后录制点击与滑音均跳过黑键，进入编辑界面后仍可移至黑键';
  String setupOutOfRangeWarning(int baseMidi, double octaves) => isEn
      ? 'With reference ${midiToName(baseMidi)} and ${octaves.toStringAsFixed(1)} octaves, extreme positions may exceed piano range (A0–C8).\nOut-of-range notes are still recorded (auditioned with a beep) and can be moved back in the editor.'
      : '当前基准音（${midiToName(baseMidi)}）配合 ${octaves.toStringAsFixed(1)} 个八度范围，录制时最高或最低音可能超出钢琴音域（A0–C8）。\n超出部分仍会正常记录音块，录制时将以「滴」提示音代替钢琴音，后续可在编辑界面将超出音块移回正常位置。';
  String get enterRecordingPadBtn => isEn ? 'Enter Recording Pad' : '进入录制区';

  // Recording page & Metronome
  String continuationTitleSuffix(String baseTitle) =>
      isEn ? '$baseTitle (Cont.)' : '$baseTitle（续录）';
  String get discardContTitle => isEn ? 'Discard Continuation' : '放弃续录';
  String get exitRecordingTitle => isEn ? 'Exit Recording' : '退出录制';
  String get discardContContent => isEn
      ? 'Discard this continuation take and return to the editor?'
      : '确定放弃本次续录并返回编辑界面吗？';
  String get exitRecordingContent => isEn
      ? 'Discard this unfinished sketch and return home?'
      : '确定放弃当前未完成录制并返回首页吗？';
  String get continueRecordingBtn => isEn ? 'Resume' : '继续录制';
  String get exitBtn => isEn ? 'Discard' : '退出';
  String get metronomeSheetTitle => isEn ? 'Metronome Settings' : '节拍器设置';
  String get metronomeAccentLabel => isEn ? '1 (Acc)' : '1(强)';
  String get tempoBpmTitle => isEn ? 'Tempo (BPM)' : '速度（BPM）';
  String get metronomeVolumeTitle =>
      isEn ? 'Metronome Volume (Click Only)' : '节拍器音量（仅调节拍器）';
  String get timeSignatureTitle => isEn ? 'Time Signature' : '节拍模式';
  String get metronomeHelpNote => isEn
      ? 'Enabling the metronome does not start recording—recording begins on your first touch. Beat 1 plays with a higher accent.'
      : '开启节拍器不会自动开始录制，首次按下触控区后才正式开始计时录制。每小节第 1 拍为高音强拍提示。';
  String standbyLabel({
    required bool isContinuation,
    required int continuationInsertUs,
  }) {
    if (isContinuation) {
      final sec = (continuationInsertUs / 1000000.0).toStringAsFixed(1);
      return isEn ? 'At ${sec}s' : '续录 ${sec}s';
    }
    return isEn ? 'Standby' : '待命 · 首触';
  }

  String get statusRecording => isEn ? 'Recording' : '录制中';
  String get statusPaused => isEn ? 'Paused' : '已暂停';
  String get statusFinished => isEn ? 'Finished' : '已完成';
  String noteCountBadge(int count) {
    if (!isEn) return '$count 音';
    return count == 1 ? '1 note' : '$count notes';
  }

  String get outOfRangeBadge => isEn ? 'Out' : '超出音域';
  String get metronomeChipLabel => isEn ? 'Metronome' : '节拍器';
  String get pauseRecordingBtn => isEn ? 'Pause' : '暂停';
  String get doneAndInsertBtn => isEn ? 'Done & Insert' : '完成并插入';
  String get doneAndEditBtn => isEn ? 'Done & Edit' : '完成并编辑';
  String get padAboveRangeLabel =>
      isEn ? 'Above Piano Range (>C8)' : '超出钢琴高音区（>C8）';
  String get padBelowRangeLabel =>
      isEn ? 'Below Piano Range (<A0)' : '超出钢琴低音区（<A0）';
  String refLineLabel(int midi) =>
      isEn ? 'Ref Line ${midiToName(midi)}' : '基准线 ${midiToName(midi)}';
  String get padDirectionHint =>
      isEn ? 'Higher Pitch Up · Lower Pitch Down' : '高音在上 · 低音在下';
  String get padPausedHint =>
      isEn ? 'Paused · Tap "Resume" to continue' : '录制已暂停 · 点击「继续录制」接着录';
  String padStartHint({
    required bool hasCustomBase,
    required bool hasLockedBaseLine,
    required int anchorMidi,
    required TouchMode touchMode,
  }) {
    final modeText = touchModeLabel(touchMode);
    if (hasCustomBase && !hasLockedBaseLine) {
      return isEn
          ? 'First touch sets Ref Line ${midiToName(anchorMidi)}\nTouch & hold to start ($modeText)'
          : '首触按下位置即设为基准线 ${midiToName(anchorMidi)}\n单指按住滑动即可开始录制（$modeText）';
    }
    return isEn
        ? 'Touch & hold to start ($modeText)'
        : '单指按住滑动即可开始录制（$modeText）';
  }

  // Pitch slider & Piano roll canvas
  String pitchSliderLabel(
    int midi, {
    required bool isRef,
    required bool isGlide,
  }) {
    final name = midiToName(midi);
    if (isRef) return isEn ? '$name · Ref' : '$name · 基准音';
    if (isGlide) return isEn ? '$name · Glide' : '$name · 滑音';
    return name;
  }

  String noteBarRefLabel(int midi) {
    final base = formatNotePitchLabel(midi, english: isEn);
    return isEn ? 'Ref $base' : '基 $base';
  }

  String get rollOutHighZone => isEn ? 'Out↑' : '超出↑';
  String get rollOutLowZone => isEn ? 'Out↓' : '超出↓';
  String get rollOutHighEdge => isEn ? '↑ Out' : '↑ 超出';
  String get rollOutLowEdge => isEn ? '↓ Out' : '↓ 超出';
  String rollRulerInsertLeft() => isEn ? '← Start' : '← 起点';
  String rollRulerInsertRight() => isEn ? 'Start →' : '起点 →';
  String rollRulerInsertAt(String formattedTime) =>
      isEn ? 'At $formattedTime' : '起点 $formattedTime';

  // Editor page & Controller notices
  String controllerNotice(TranspositionErrorKind kind) => switch (kind) {
    TranspositionErrorKind.outOfPianoRange =>
      isEn ? 'Target pitch exceeds piano range A0–C8' : '目标音高超出钢琴音域 A0–C8',
    TranspositionErrorKind.wholeTrackOutOfBounds =>
      isEn
          ? 'Transposition rejected: some notes would exceed representable range'
          : '基准音移调后部分音符超出可表示范围，已拒绝整次移调',
  };

  String continuationSnack({
    required String startLabel,
    required int insertedCount,
    required int tailShiftedCount,
  }) {
    if (isEn) {
      final nUnit = insertedCount == 1 ? 'note' : 'notes';
      return tailShiftedCount > 0
          ? 'Inserted $insertedCount $nUnit at $startLabel; following notes shifted +0.5s'
          : 'Appended $insertedCount $nUnit from $startLabel';
    }
    return tailShiftedCount > 0
        ? '已从 $startLabel 插入 $insertedCount 个音符，后半段已自动后推并保持 0.5 秒间隔'
        : '已从 $startLabel 续录追加 $insertedCount 个音符';
  }

  String insertBannerPointLabel(String timeStr) =>
      isEn ? 'At $timeStr' : '起点 $timeStr';
  String get insertStepBackTooltip => isEn ? 'Move start earlier' : '起点前移一格';
  String get insertStepForwardTooltip => isEn ? 'Move start later' : '起点后移一格';
  String get insertJumpEndBtn => isEn ? 'End' : '末尾';
  String get insertStartRecBtn => isEn ? 'Record' : '开始续录';
  String insertBannerHint(bool hasMidSplit) {
    if (hasMidSplit) {
      return isEn
          ? 'Tap track/ruler to move point · Trailing notes shift +0.5s after recording'
          : '点击轨道/标尺改点 · 录完后半部分将自动后推 0.5 秒';
    }
    return isEn
        ? 'Tap track/ruler to move point · Appends directly after this time'
        : '点击轨道/标尺改点 · 录完将从此处顺接追加';
  }

  String get midiExportSuccess =>
      isEn ? 'MIDI exported successfully' : 'MIDI 导出成功';
  String midiExportFailed(Object error) =>
      isEn ? 'MIDI export failed: $error' : 'MIDI 导出失败：$error';
  String get gridDialogTitle => isEn ? 'Timeline Snap Grid' : '设置时间轴最小单位';
  String get gridDialogDesc => isEn
      ? 'Changing the snap unit affects future snapping and display precision only; original microsecond timings stay intact.'
      : '修改最小单位仅影响后续拖拽吸附与显示精度，不会篡改未编辑音符的原始微秒时间。';
  String get customGridStepLabel =>
      isEn ? 'Custom Grid (sec, 0.01 – 2.00)' : '自定义步进（秒，0.01 – 2.00）';
  String exactTimeDialogTitle({
    required int midi,
    int? stepIdx,
    int? totalSteps,
  }) {
    final label = formatNotePitchLabel(midi, english: isEn);
    if (stepIdx != null && totalSteps != null) {
      return isEn
          ? 'Exact Timing (Step ${stepIdx + 1}/$totalSteps · $label)'
          : '精确时间编辑（过渡音 ${stepIdx + 1}/$totalSteps · $label）';
    }
    return isEn ? 'Exact Timing ($label)' : '精确时间编辑（$label）';
  }

  String exactTimeDurLabel(bool isStep) {
    if (isStep) {
      return isEn
          ? 'Step Duration (sec; shifts later steps)'
          : '该过渡音时长（秒，后续音段同步推移）';
    }
    return isEn ? 'Duration (sec)' : '持续时长（秒）';
  }

  String exactTimeGridLabel(String gridSec) =>
      isEn ? 'Current Grid: ${gridSec}s' : '当前最小单位：${gridSec}s';
  String get startTimeSecLabel => isEn ? 'Start Time (sec)' : '起始时间（秒）';
  String get editorUnselectedHint => isEn
      ? 'Tap note to select & audition · Drag body or tail · Tap blank to deselect'
      : '轻点音块选中试听 · 拖动移动 · 拖尾端改时长（点空白取消）';
  String editorStepStatus({
    required int stepIdx,
    required int totalSteps,
    required int midi,
    required bool isRef,
    required String segDurStr,
    required bool hasPendingDraft,
  }) {
    final pLabel = formatNotePitchLabel(midi, english: isEn);
    final refTag = isRef ? (isEn ? ' [Ref]' : ' [基准音]') : '';
    final draftTag = hasPendingDraft
        ? (isEn ? ' · Pending Draft' : ' · 待确认草稿')
        : '';
    return isEn
        ? 'Step ${stepIdx + 1}/$totalSteps $pLabel$refTag · Step Dur $segDurStr$draftTag'
        : '过渡音 ${stepIdx + 1}/$totalSteps $pLabel$refTag · 段长 $segDurStr$draftTag';
  }

  String editorGlideStatus({
    required int stepCount,
    required int firstMidi,
    required int lastMidi,
    required bool isRef,
    required String startStr,
    required String durStr,
    required bool hasPendingDraft,
  }) {
    final f = formatNotePitchLabel(firstMidi, english: isEn);
    final l = formatNotePitchLabel(lastMidi, english: isEn);
    final refTag = isRef ? (isEn ? ' [Ref]' : ' [基准音]') : '';
    final draftTag = hasPendingDraft
        ? (isEn ? ' · Pending Draft' : ' · 待确认草稿')
        : '';
    return isEn
        ? 'Glide ($stepCount) $f→$l$refTag · Start $startStr · Total $durStr$draftTag'
        : '滑音($stepCount步) $f→$l$refTag · 起点 $startStr · 总长 $durStr$draftTag';
  }

  String editorSingleStatus({
    required int midi,
    required bool isRef,
    required String startStr,
    required String durStr,
    required bool hasPendingDraft,
  }) {
    final pLabel = formatNotePitchLabel(midi, english: isEn);
    final refTag = isRef ? (isEn ? ' [Ref]' : ' [基准音]') : '';
    final draftTag = hasPendingDraft
        ? (isEn ? ' · Pending Draft' : ' · 待确认草稿')
        : '';
    return isEn
        ? '$pLabel$refTag · Start $startStr · Dur $durStr$draftTag'
        : '$pLabel$refTag · 起点 $startStr · 时长 $durStr$draftTag';
  }

  String get editorSettingsTooltip => isEn ? 'Interaction Settings' : '交互设置';
  String get editorLandscapeTooltip => isEn ? 'Landscape Desk' : '横屏工作台';
  String get editorExportTooltip => isEn ? 'Export MIDI' : '导出 MIDI';
  String get playTooltip => isEn ? 'Play' : '播放';
  String get pauseTooltip => isEn ? 'Pause' : '暂停';
  String get restartTooltip => isEn ? 'From Start' : '从头播放';
  String gridChipLabel(String gridLabel) =>
      isEn ? 'Grid $gridLabel' : '单位 $gridLabel';
  String get exitPickBtn => isEn ? 'Exit Pick' : '退出选点';
  String get continueBtn => isEn ? 'Continue' : '续录';
  String get clearRefBtn => isEn ? 'Clear Ref' : '取消基准音';
  String get clearRefShortBtn => isEn ? 'Clear Ref' : '取消基准';
  String get setRefBtn => isEn ? 'Set Ref' : '设为基准音';
  String get timeBtn => isEn ? 'Time' : '时间';
  String get copyBtn => isEn ? 'Copy' : '复制';
  String get deleteBtn => isEn ? 'Delete' : '删除';
  String get undoTooltip => isEn ? 'Undo' : '撤销';
  String get redoTooltip => isEn ? 'Redo' : '重做';
  String get landscapeToolsTitle => isEn ? 'Editor Tools' : '编辑工具';
  String get backToListTooltip => isEn ? 'Back to Sketches' : '返回项目列表';
  String get backToPortraitTooltip => isEn ? 'Portrait View' : '切回竖屏';
  String get playShort => isEn ? 'Play' : '播放';
  String get pauseShort => isEn ? 'Pause' : '暂停';
  String get fromStartShort => isEn ? 'Restart' : '从头';
  String get exportMidiBtn => isEn ? 'Export MIDI' : '导出 MIDI';
  String get backToBigKeyboardBtn => isEn ? 'Back to Keyboard' : '回到大键盘';
  String get openBigKeyboardBtn => isEn ? 'Open Big Keyboard' : '展开大键盘';
  String get confirmDraftTooltip => isEn ? 'Confirm note edit' : '确认保存当前音符修改';
  String get closeBigKeyboardTooltip => isEn ? 'Hide big keyboard' : '收起大键盘';
  String get hideToolsTooltip => isEn ? 'Hide tools' : '收起工具面板';
  String get showToolsTooltip => isEn ? 'Show tools' : '展开工具面板';

  // Tutorial flow
  String get tutorialDemoTitle =>
      isEn ? 'Twinkle Star (Tutorial)' : '小星星（新手教程）';
  String get tutorialWelcomeHeader =>
      isEn ? 'Melody Sketch Interactive Guide' : 'Melody Sketch 新手引导';
  String get tutorialWelcomeSubheader => isEn
      ? 'Demo: "Twinkle, Twinkle, Little Star" — Bar 1 (C–C–G–G)'
      : '示范曲目：《小星星》第一小节（Do Do Sol Sol）';

  List<({String title, String desc})> get tutorialWelcomeCards => isEn
      ? const <({String title, String desc})>[
          (
            title: '1. Intuitive Touch Recording',
            desc: 'Higher pitch up, lower pitch down—tap or glide to capture rhythm and contour',
          ),
          (
            title: '2. Visual Track Calibration',
            desc: 'Tap to audition, double-tap for pitch slider, or drag tail handles to refine timing',
          ),
          (
            title: '3. Permission-Free MIDI Export',
            desc: 'Offline sampled grand piano playback and one-tap standard MIDI export for your DAW',
          ),
        ]
      : const <({String title, String desc})>[
          (title: '1. 直觉触控记旋律', desc: '高音在上、低音在下，单指随时点按或滑动捕捉节奏与走向'),
          (title: '2. 可视化轨道精修', desc: '点选试听、双击音高滑块或拖动尾柄，让每个音准准确落位'),
          (title: '3. 零权限导出标准 MIDI', desc: '真钢琴离线采样回放，一键导出可直接导入 DAW 的 MIDI 文件'),
        ];

  String get tutorialSkipBtn => isEn ? 'Skip' : '跳过教程';
  String get tutorialReplayBtn => isEn ? 'Replay' : '重播';
  String get tutorialPrevBtn => isEn ? 'Back' : '上一步';
  String get tutorialNextBtn => isEn ? 'Next' : '下一步';
  String get tutorialStartBtn => isEn ? 'Start' : '开始教程';
  String get tutorialWatchAgainBtn => isEn ? 'Replay' : '再看一遍';
  String get tutorialFinishBtn => isEn ? 'Finish' : '开始创作';
  String get tutorialCollapseTooltip => isEn ? 'Collapse guide' : '收起说明';
  String get tutorialExpandTooltip => isEn ? 'Expand guide' : '展开说明';

  List<TutorialStepCopy> get tutorialSteps => isEn
      ? const <TutorialStepCopy>[
          TutorialStepCopy(
            title: 'Sketch First, Refine Later',
            body: 'No music theory needed: tap or glide on the touch pad (higher up, lower down) to quickly get rhythm and contour down, then fine-tune pitch and duration with real piano playback.\n\nLet\'s walk through Bar 1 of "Twinkle, Twinkle, Little Star" (C–C–G–G).',
          ),
          TutorialStepCopy(
            title: 'New Sketch: Name & Reference Pitch',
            body: 'Default Mode centers on C4. Switch to "Custom Note" to lock your first touch onto a chosen pitch and draw its Reference Line automatically (warns if span exceeds A0–C8).',
          ),
          TutorialStepCopy(
            title: 'Pitch Span & Touch Mode',
            body: 'Pitch Range sets how many octaves span the screen. "Fixed Pitch" locks each press to one note; "Pitch Glide" lets you slide vertically through stepped semitones.',
          ),
          TutorialStepCopy(
            title: 'Live Monitoring, Key Filter & Recording',
            body: 'Turn on Live Input Monitoring to hear notes while recording, or disable "Include Black Keys" to snap recording to white keys (still unrestricted in the editor). Enter the Recording Pad when ready to record.',
          ),
          TutorialStepCopy(
            title: 'First-Touch Timing & Metronome',
            body: 'The timer waits until your first touch on the pad. Enable the Metronome anytime (independent volume, BPM, and time signatures with accented Beat 1)—toggling it never starts recording.',
          ),
          TutorialStepCopy(
            title: 'Recording Bar 1 of "Twinkle Star"',
            body: 'Higher pitches sit above, lower below. Watch a intuitive 4-note capture (C–C–G–G): keep your flow going without stopping over minor pitch or timing offsets—you can refine them easily next.',
          ),
          TutorialStepCopy(
            title: 'Browse & Audition on the Piano Roll',
            body: 'Swipe with one finger (with smooth inertia) and pinch with two fingers to zoom time or pitch. Tap any note bar to select and audition it (tap blank space to deselect), preventing accidental drags.',
          ),
          TutorialStepCopy(
            title: 'Double-Tap: Quick Pitch Slider & Glides',
            body: 'Double-tap a selected note to open the full 88-key Pitch Slider and slide with real-time piano audition (sliding F4 up to G4 here).\nFor glides: double-tap unselected steps to select the whole glide; double-tap again to transpose together (or zoom in to tap & resize individual steps).',
          ),
          TutorialStepCopy(
            title: 'Keyboard Pitch, Move Body & Resize Tail',
            body: 'With Note 4 (A4) selected, tap G4 on the bottom keyboard directly; drag the note body left to align at 2.5s, and pull the highlighted tail handle right to extend duration to 0.5s.',
          ),
          TutorialStepCopy(
            title: 'Continue Recording, Reference Shift & Tools',
            body: 'Use "Continue" to record from any point (mid-track inserts split and push trailing notes back +0.5s); toggle "Set Ref" to transpose the whole track preserving intervals; plus exact Timing, Copy, Delete, and Undo/Redo.',
          ),
          TutorialStepCopy(
            title: 'Playback Result, Landscape Desk & MIDI',
            body: 'Listen to the calibrated Bar 1 (C–C–G–G) from the start! Open the Landscape Desk in the top-right for a wide piano keyboard, or export a standard MIDI file anytime.',
          ),
          TutorialStepCopy(
            title: 'Tutorial Complete!',
            body: 'You now know the full workflow: Setup -> Intuitive Touch Capture -> Slider/Keyboard/Tail Refinement -> Continuation & MIDI Export. Time to sketch your own melodies!',
          ),
        ]
      : const <TutorialStepCopy>[
          TutorialStepCopy(
            title: '先记录灵感，再校准音符',
            body: '无需乐理与五线谱基础：录制时只需按「上高下低」的直觉单指点按或滑动，把脑海里的旋律走向和节奏先记下来；录完再在可视化轨道中听着真实钢琴音色微调音高与时长。\n\n下面以《小星星》第一小节（Do Do Sol Sol）带你快速体验完整流程。',
          ),
          TutorialStepCopy(
            title: '新建项目：名称与录制基准音',
            body: '默认以中央 C4 为触控中心；若切换为「指定基准音」，进入录制后点下的第一下会自动对齐为该音高并设为基准线（若超出钢琴音域会提前提示）。',
          ),
          TutorialStepCopy(
            title: '音高范围与触摸录制模式',
            body: '音高范围决定屏幕上下跨越多少个八度。「固定音高」按下即锁定单音，适合颗粒分明的旋律；「动态滑音」支持按住上下滑动连续阶梯变音。',
          ),
          TutorialStepCopy(
            title: '实时试听、黑白键过滤与进入录制',
            body: '开启实时试听可边录边听真钢琴反馈；关闭「包含黑键」后录制会自动跳过黑键只落白键（进编辑器后仍可移至黑键）。设置完成后，进入录制区即可开始录制。',
          ),
          TutorialStepCopy(
            title: '首触开始计时与独立节拍器',
            body: '进入录制页不会立即走表，首次按下触控区才开始计时。可随时开启节拍器辅助卡拍（支持独立调音量、BPM 与拍号，首拍高音强拍），开启节拍器不会触发录制。',
          ),
          TutorialStepCopy(
            title: '录制《小星星》第一小节',
            body: '触控区「高音在上 · 低音在下」。现在演示按直觉点按录制 Do-Do-Sol-Sol：录制时无需因个别音高或时值稍有偏差而中断，先连贯记下旋律，稍后可在编辑器内微调。',
          ),
          TutorialStepCopy(
            title: '可视化轨道浏览与点选试听',
            body:
                '单指滑动带惯性浏览，双指张合可缩放时间与音高。轻点音块即可选中并试听（点空白取消），选中后才会响应拖拽与编辑，防止误触。',
          ),
          TutorialStepCopy(
            title: '双击音块：快捷音高滑块与滑音操作',
            body: '选中单音后双击呼出全 88 键音高滑块，滑动实时听音改音（现将 F4 慢滑校准为 G4）。\n若为滑音：未选中时双击过渡音可选整段滑音；整选后双击同样呼出滑块整段移调（放大时单击可独立编辑单个过渡音时长）。',
          ),
          TutorialStepCopy(
            title: '底部琴键改音、拖动位置与拉尾柄改时长',
            body: '选中第 4 音（A4）后，也可直接点底部钢琴键改为 G4；拖动音块主体可左右对齐 2.5s，拉动右侧高亮尾柄可延长时值至 0.5s。',
          ),
          TutorialStepCopy(
            title: '选点续录、基准音移调与精确编辑',
            body: '「续录」支持在轨道任意起点接着录（选在旋律中间时会自动截断并将后半部分后推 0.5 秒）；「设为基准音」后改音可带动全轨保持相对音程移调；并支持精确时间、复制、删除与撤销重做。',
          ),
          TutorialStepCopy(
            title: '回放校准成果、横屏工作台与导出 MIDI',
            body: '现在从头播放校准后的《小星星》第一小节（Do-Do-Sol-Sol）！右上角还可切至「横屏工作台」展开大键盘试听确认草稿，或一键导出标准 MIDI 文件。',
          ),
          TutorialStepCopy(
            title: '新手教程完成！',
            body: '你已掌握从「录制准备 → 直觉触控录制 → 双击滑块/琴键/尾柄校准 → 选点续录与导出 MIDI」的全部技巧。现在开始自由记录你的旋律灵感吧！',
          ),
        ];

  // Tutorial animated cursor badges
  String tutorialRecBadge(int idx, String pitch) =>
      isEn ? 'Note $idx · $pitch' : '第 $idx 音 · $pitch';
  String get tutorialRecDoneBadge => isEn ? 'Recorded (4 notes)' : '录制完成（4 音）';
  String get tutorialPrepSelectF4 =>
      isEn ? 'Select Note 3 (F4)' : '准备点选第 3 音（F4）';
  String get tutorialTapSelectAudition =>
      isEn ? 'Tap note to audition' : '轻点音块选中并试听';
  String get tutorialSelectedF4 =>
      isEn ? 'F4 Selected · Ready to edit' : '已选中 F4 · 可拖拽或双击改音';
  String get tutorialPrepDoubleTapF4 => isEn ? 'Double-tap F4' : '准备双击已选中的 F4';
  String tutorialDoubleTapStep(int step) =>
      isEn ? 'Double-tap ($step/2)' : '双击音块（$step/2）';
  String get tutorialSliderOpened =>
      isEn ? '88-Key Pitch Slider' : '呼出全 88 键音高滑块';
  String get tutorialMoveToSliderF4 =>
      isEn ? 'Move to Slider: F4' : '移至滑块：当前 F4';
  String get tutorialHoldSliderF4 => isEn ? 'Hold & Listen: F4' : '按住滑块实时听音：F4';
  String get tutorialGlideToFs4 => isEn ? 'Sliding slowly: F♯4' : '向上慢滑过渡：F♯4';
  String get tutorialGlideToG4 =>
      isEn ? 'Target Reached: G4' : '滑至目标音高：G4（Sol）';
  String get tutorialReleaseSlider => isEn ? 'Release to Dismiss' : '松手自动收起滑块';
  String get tutorialCalibratedG4 =>
      isEn ? 'Note 3 Calibrated: G4' : '第 3 音已校准为 G4';
  String get tutorialSelectN4 => isEn ? 'Select Note 4 (A4)' : '点选第 4 音（A4）';
  String get tutorialMoveToKeyG4 => isEn ? 'Move to Key G4' : '移至底部钢琴键 G4';
  String get tutorialTapKeyG4 => isEn ? 'Tap Key → G4' : '点按琴键改为 G4';
  String get tutorialBackToNoteMove =>
      isEn ? 'Move to Note 4 Body' : '移回音块准备调整位置';
  String get tutorialDragTo25s => isEn ? 'Drag Left to 2.5s' : '向左拖动对齐 2.5s';
  String get tutorialMoveToTail => isEn ? 'Grab Tail Handle' : '移至右侧高亮尾柄';
  String get tutorialDragTailTo05s =>
      isEn ? 'Pull Tail to 0.5s' : '向右拉长时值至 0.5s';
  String get tutorialAllCalibrated =>
      isEn ? 'All Tuned: C C G G' : '全部校准为 Do Do Sol Sol';
  String get tutorialTapRestartPlay => isEn ? 'Play from Start' : '点击从头回放小星星';
  String get tutorialPlayingResult =>
      isEn ? 'Playing: C C G G' : '正在回放：Do Do Sol Sol';
}
