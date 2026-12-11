# Melody Sketch

**Capture the melody by instinct first. Refine the exact notes later.**  
A fully offline Android app for touch-based melody sketching, visual Piano Roll editing, realistic grand piano playback, and standard MIDI export.

**English** · [简体中文](README.zh-CN.md)

---

## Why Melody Sketch Exists

When a melody pops into your head, conventional mobile DAWs and notation apps ask too many music-theory questions before you can record a single bar: key signature, time signature, tempo, and which tiny on-screen piano key your first note lands on. By the time you hunt down the starting pitch on a cramped phone keyboard, half the phrase and its rhythmic feel are already gone. Voice-memo humming has the opposite problem: it captures the moment quickly, but turning rough audio into clean, editable MIDI notes afterward is tedious.

**Melody Sketch** separates fleeting inspiration from music-theory cleanup:

1. **Keyless Touch Capture**: Sketch pitch contour and rhythm directly on an open vertical touch pad (*High Pitch Up · Low Pitch Down*). Even if a few notes land off-key or drift outside the 88-key piano range, every gesture and timing detail is preserved.
2. **Precision Piano Roll Refinement**: Your take turns into an editable visual track (with a clean 1-second lead-in). Dial in exact pitches with a double-tap 88-key pitch slider, adjust individual glide steps with automatic ripple shifting, transpose the entire melody around a single reference note, punch in continuation takes anywhere on the timeline, and export a standard `.mid` file straight to your desktop DAW.

Everything runs locally offline—no network access, no accounts, and zero microphone or storage permissions.

---

## Core Interaction Logic

### 1. Open Vertical Touch Pad for Zero-Barrier Capture

- **First-Touch Clock & Independent Metronome**: Entering the recording pad starts in **Standby** at `00:00.0`. Turn on the built-in metronome (`40–240 BPM`, `2/4` through `6/8` meters, accented high-pitched downbeat, and dedicated metronome volume) to lock in your groove first; **the recording clock only starts the instant your finger presses the first note**, and pausing cleanly excludes idle time.
- **Fixed Pitch vs. Stepped Dynamic Glide**:
  - **Fixed Pitch Mode**: Pressing locks the initial pitch so slight finger drift during sustained notes never bends the tune out of pitch. A horizontal touch line expands outward from your contact point on press and retracts inward when you release.
  - **Dynamic Glide Mode**: Sliding vertically triggers discrete semitone steps with whole-semitone hysteresis to prevent boundary jitter. Crossing into each new semitone immediately retracts the previous touch line and expands the next, supporting multiple concurrent ripple lines during rapid tapping or phrasing (with adjustable line speed in Settings).
- **Custom Reference Pitch, White-Key Filter & Out-of-Range Retention**:
  - Keep the default `C4` center or pick any **Custom Reference Pitch** before entering the pad—your very first touch anchors both that pitch and the visual reference line across a configurable `1.0–4.0` octave span.
  - Turn off **Include Black Keys** to skip accidentals during both taps and glides for easier blind sketching, while retaining full freedom to move notes onto black keys later in the editor.
  - If a custom reference pitch and octave span extend past the 88-key piano range (`A0–C8`), touches in the overflow zone are still recorded at their proportional relative pitch height with an audible beep cue, appearing in dedicated top/bottom **Out-of-Range** lanes in the editor ready to be dragged back into range.

### 2. Mis-Touch-Proof Piano Roll Refinement

- **Selection-Gated Editing & Exact Segment Geometry**: Hit-testing follows the actual geometry of each note bar and individual glide step rather than a coarse bounding box—touching the empty space beneath an arched glide curve will never accidentally drag or trigger the glide. Tapping a note selects and auditions it first (configurable to play either the full glide or only its initial step); dragging position or pulling the right-edge duration handle is unlocked only while selected, and tapping blank canvas clears selection.
- **Per-Step Glide Timing with Automatic Ripple Shift**: When zoomed out, tapping a glide selects the whole phrase; when zoomed in close enough for single-step precision, a single tap selects an individual transition step inside the glide (while double-tapping an unselected step still selects the entire glide). Lengthening or shortening any transition step **automatically shifts all subsequent steps within that glide forward or backward**, keeping the phrase connected without overlapping itself.
- **Double-Tap Full 88-Key Pitch Slider**: Double-tapping an already selected note—or an entire selected glide—summons a long-throw **88-Key Pitch Slider** (`A0–C8`), oriented **vertically in portrait and horizontally in landscape**. Dragging scrubs across all 88 keys with real-time grand piano audition and a floating note-name bubble, letting you fix off-key notes or transpose a full glide in one motion (auto-dismiss on release or dismiss on outside tap).
- **Reference-Note Whole-Track Relative Transposition**: Mark any note you are confident about as the track's **Reference Pitch**. Changing that single note's pitch shifts every single note, glide step, and out-of-range block across the entire track by the exact same semitone delta, preserving all melodic intervals (atomically rejecting moves that would push any note past MIDI `0..127` so intervals never get squashed).
- **Mid-Track Continuation Recording**: Place an insertion point anywhere along the editor timeline to jump back into the touch pad and record more bars. If the insertion point falls in the middle of existing material, straddling notes or glides split cleanly and the trailing half of the old melody shifts backward automatically with a `0.5 s` breathing gap after your new take.
- **Portrait & Landscape Full-Canvas Desk**: Pinch independently along the horizontal time axis or vertical pitch axis, backed by interruptible 2D inertial scrolling that preserves momentum across rapid consecutive flicks. Rotating to the **Landscape Desk** hides the top app bar for maximum vertical track space, keeps a compact 48dp control rail on the right, and lets you expand a **44%-height Grand Piano Keyboard** with a quick `✓` confirm button for rapid note-by-note pitch correction.

### 3. Offline Grand Piano Synthesis & Zero-Permission MIDI Export

- **48 kHz Stereo Polyphonic Grand Piano Engine**: Powered by 30 pitch-calibrated minor-third root samples from **Salamander Grand Piano V3** (Yamaha C5 recording, velocity layer `v10`, `A0–C8`, uncompressed 48 kHz 16-bit stereo PCM) with pre-attack silence trimmed. The native Kotlin mixer handles full polyphony (overlapping notes and repeated unison hits never cut each other off) with adaptive `80–240 ms` release damping.
- **High-Resolution Standard MIDI Export**: Exports `960 PPQ` `.mid` files through Android's system Storage Access Framework (`ACTION_CREATE_DOCUMENT`) with zero storage permissions. Stepped glides export as sample-accurate paired `Note Off / Note On` events, while overlapping unison notes automatically allocate across free non-percussion channels (skipping MIDI Channel 10 and upgrading to multi-track SMF Format 1 above 15 concurrent voices) for clean import into FL Studio, Cubase, Logic Pro, Ableton Live, Reaper, or any standard DAW.

---

## Interface Overview

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/01-recording-setup.jpg" alt="Recording Setup" width="100%" /><br />
      <sub><b>Recording Setup</b><br />Reference pitch, octave span, touch mode &amp; black-key filter</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/02-touch-recording-pad.png" alt="Touch Recording Pad" width="100%" /><br />
      <sub><b>Touch Recording Pad</b><br />Standby clock, built-in metronome &amp; keyless vertical pitch pad</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/03-portrait-editor-pitch-slider.png" alt="Portrait Piano Roll Editor" width="100%" /><br />
      <sub><b>Portrait Piano Roll</b><br />Selection handle, vertical A0–C8 pitch slider &amp; bottom keyboard</sub>
    </td>
  </tr>
  <tr>
    <td colspan="3" align="center">
      <img src="docs/screenshots/04-landscape-desk-pitch-slider.png" alt="Landscape Full-Canvas Desk" width="100%" /><br />
      <sub><b>Landscape Full-Canvas Desk</b> — AppBar-free timeline, permanent 48dp right control rail &amp; horizontal A0–C8 pitch slider</sub>
    </td>
  </tr>
</table>

---

## Reliability & Polish

- **Crash-Safe Persistence & Live Checkpoints**: Saves run through a serialized write queue using same-directory temp-file `flush` + atomic `rename`. During recording, checkpoints are written automatically on every closed note, on pause, and every 2 seconds during long holds—if the app is killed mid-session, reopening offers instant draft recovery on the Home screen.
- **Non-Destructive Original Take**: Every edit operates on a working track layer while preserving the read-only `originalTake`, so you can revert to your raw initial touch performance at any time. Long-press any project card on the Home screen to rename it in place.
- **Bilingual UI, Material 3 Themes & Interactive Onboarding**: Switch live between **English** and **简体中文** (selected right on first launch), choose **System / Light / Dark** Material 3 themes, and walk through an interactive 12-step tutorial built around *Twinkle Twinkle Little Star* (skippable anytime and replayable from Settings).

---

## Download & Install

Grab the latest official APK (`MelodySketch-v1.0.0-arm64.apk`) from [**GitHub Releases**](https://github.com/kanokann/melody-sketch/releases):

- **Requirements**: Android 7.0 (API 24) or higher, `arm64-v8a` (64-bit ARM)
- **Permissions**: **Zero sensitive permissions** (no internet, no microphone, no storage read/write permissions)

---

## Building from Source

All 30 calibrated 48 kHz 16-bit grand piano WAV samples are committed directly in `android/app/src/main/assets/piano/`, so a fresh clone builds completely offline with no external asset downloads.

### Prerequisites

- Flutter SDK (Flutter 3.50+ toolchain providing `material_ui`, Dart SDK `^3.14.0`)
- JDK 17+ and Android SDK (Compile / Target SDK 36, Build Tools `36.0.0`)
- Python 3 (optional, for running piano sample & APK verification scripts)

### Commands

```bash
# 1. Fetch packages and run static checks
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze

# 2. Run unit & widget layout regression tests (including 360dp bilingual overflow checks)
flutter test

# 3. Verify bundled grand piano WAV samples (optional)
python tool/verify_piano_assets.py

# 4. Build ARM64 Release APK
flutter build apk --release --target-platform android-arm64
```

> If `android/key.properties` (or `MELODY_KEY_PROPERTIES`) is not configured, the Gradle build falls back to local debug signing automatically so contributors can build and test out of the box.

---

## License & Credits

- **Source Code**: Licensed under the [MIT License](LICENSE).
- **Grand Piano Samples**: **Salamander Grand Piano V3** (Yamaha C5) recorded by Alexander Holm, distributed under the [Creative Commons Attribution 3.0 Unported (CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/) license. Full sample preparation notes and third-party notices are available in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and inside the app under *Settings → Open-Source Licenses*.
