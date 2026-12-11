import dev.melodysketch.md3.BeepVoice
import dev.melodysketch.md3.MetronomeClickVoice
import dev.melodysketch.md3.PianoBank
import dev.melodysketch.md3.PianoMixer
import dev.melodysketch.md3.PianoVoice
import java.io.ByteArrayInputStream
import java.io.File
import javax.sound.midi.MidiSystem
import javax.sound.midi.ShortMessage
import kotlin.math.abs

fun main(args: Array<String>) {
    val assetsDir = File(args[0])
    val midiTestFile = File(args[1])

    val bank = PianoBank.fromDirectory(assetsDir)
    val mixer = PianoMixer(bank = bank, outputSampleRate = 48000)

    // 1. Verify adaptive damper release duration ordering across pitch & hold duration
    val relHighShort = PianoVoice.computeAdaptiveReleaseMs(midi = 100, heldMs = 20.0)
    val relMidMed = PianoVoice.computeAdaptiveReleaseMs(midi = 60, heldMs = 300.0)
    val relLowLong = PianoVoice.computeAdaptiveReleaseMs(midi = 24, heldMs = 700.0)
    require(relHighShort in 80.0..120.0) { "Expected high short release in 80..120ms, got $relHighShort" }
    require(relLowLong in 220.0..240.0) { "Expected low long release near 240ms, got $relLowLong" }
    require(relHighShort < relMidMed && relMidMed < relLowLong) {
        "Adaptive release ordering failed: $relHighShort < $relMidMed < $relLowLong"
    }

    // 2. Verify continuous waveform on noteOff (zero step jump at release transition!)
    val c4Sample = bank.nearestSample(60)
    val voice = PianoVoice(
        voiceId = 1,
        midi = 60,
        sample = c4Sample,
        stepRatio = bank.computeStepRatio(c4Sample, 60, 48000),
        velocityGain = 0.9f,
        outputSampleRate = 48000,
    )
    val pair = FloatArray(2)
    repeat(240) { // 5ms hold past 2ms attack ramp
        pair.fill(0f)
        require(voice.renderFrame(pair))
    }
    val cursorBeforeOff = voice.cursor
    val lastLeft = voice.lastSampleLeft
    voice.triggerNoteOff(48000)
    pair.fill(0f)
    require(voice.renderFrame(pair))
    val firstReleaseLeft = pair[0]
    require(voice.cursor > cursorBeforeOff) { "Cursor did not advance seamlessly across noteOff" }
    require(abs(firstReleaseLeft - lastLeft) < 0.08f) {
        "Large discontinuity across noteOff boundary: before=$lastLeft after=$firstReleaseLeft"
    }
    var framesTilEnd = 1
    while (voice.renderFrame(FloatArray(2))) {
        framesTilEnd++
    }
    val actualDecayMs = framesTilEnd * 1000.0 / 48000.0
    require(actualDecayMs in 80.0..240.0) {
        "Expected smooth damper release in 80..240ms, got ${actualDecayMs}ms"
    }

    // 3. Verify polyphonic same-pitch overlap mixing & soft limiting without clipping overflow
    val block = ShortArray(256 * 2)
    for (v in 0 until 10) {
        mixer.noteOn(voiceId = 100 + v, midi = 60, velocity = 1.0f)
    }
    var maxPeak = 0
    repeat(20) {
        require(mixer.renderBlock(block, 256))
        for (s in block) {
            val a = abs(s.toInt())
            if (a > maxPeak) maxPeak = a
        }
    }
    require(maxPeak > 1000 && maxPeak <= 32767) { "Polyphonic mix invalid peak: $maxPeak" }
    mixer.noteOff(100)
    require(mixer.activeVoiceCount() == 10) { "Releasing voice dropped prematurely instead of entering damper tail" }

    // 4. Verify hardStop clears all active + releasing voices instantly
    mixer.hardStop()
    require(!mixer.hasActiveOrTailVoices()) { "hardStop left lingering voices" }
    require(!mixer.renderBlock(block, 256)) { "renderBlock should report silent after hardStop" }
    require(block.all { it == 0.toShort() }) { "PCM buffer not zeroed after hardStop" }

    // 4b. Verify BeepVoice sustains continuously without decay across >3.5s hold and keeps phase on repeated beepOn
    val beep = BeepVoice(voiceId = 77, outputSampleRate = 48000)
    val beepPair = FloatArray(2)
    var maxEarly = 0f
    var maxLate = 0f
    for (frame in 0 until 48000 * 4) {
        beepPair.fill(0f)
        require(beep.renderFrame(beepPair)) { "BeepVoice terminated prematurely while held at frame=$frame" }
        val absSample = abs(beepPair[0])
        if (frame in 480..4800 && absSample > maxEarly) maxEarly = absSample
        if (frame >= 48000 * 3 && absSample > maxLate) maxLate = absSample
    }
    require(maxEarly > 0.20f && maxLate > 0.20f && abs(maxEarly - maxLate) < 0.01f) {
        "BeepVoice decayed during sustained hold: early=$maxEarly late=$maxLate"
    }
    beep.triggerNoteOff(48000)
    var beepReleaseFrames = 0
    while (beep.renderFrame(FloatArray(2))) {
        beepReleaseFrames++
    }
    require(beepReleaseFrames in 1..2000) { "BeepVoice did not fade out cleanly on noteOff: $beepReleaseFrames" }

    mixer.beepOn(voiceId = 99)
    require(mixer.renderBlock(block, 256)) { "PianoMixer beepOn produced silence" }
    mixer.beepOn(voiceId = 99) // Calling beepOn again while active preserves single voice without tail pop
    require(mixer.activeVoiceCount() == 1) { "Repeated beepOn created duplicate voice: ${mixer.activeVoiceCount()}" }
    mixer.hardStop()

    // 4c. Verify MetronomeClickVoice accent vs non-accent, volume scaling & concurrent mixing with PianoVoice
    fun measureClickStats(accent: Boolean, volume: Float = 0.75f): Triple<Int, Float, Int> {
        val v = MetronomeClickVoice(outputSampleRate = 48000, accent = accent, volume = volume)
        val p = FloatArray(2)
        var frames = 0
        var peak = 0f
        var zeroCrossings = 0
        var prevSign = 0
        while (v.renderFrame(p)) {
            frames++
            val s = p[0]
            val a = abs(s)
            if (a > peak) peak = a
            val sign = if (s > 0f) 1 else if (s < 0f) -1 else 0
            if (sign != 0 && prevSign != 0 && sign != prevSign) {
                zeroCrossings++
            }
            if (sign != 0) prevSign = sign
            p.fill(0f)
        }
        return Triple(frames, peak, zeroCrossings)
    }
    val (accentFrames, accentPeak, accentZc) = measureClickStats(accent = true)
    val (weakFrames, weakPeak, weakZc) = measureClickStats(accent = false)
    val accentMs = accentFrames * 1000.0 / 48000.0
    val weakMs = weakFrames * 1000.0 / 48000.0
    require(accentMs in 20.0..35.0 && weakMs in 20.0..35.0) {
        "MetronomeClickVoice duration out of 20..35ms: accent=$accentMs weak=$weakMs"
    }
    require(accentPeak > weakPeak && accentPeak > 0.35f && weakPeak > 0.15f) {
        "Accent click should be distinctly stronger than weak click: accentPeak=$accentPeak weakPeak=$weakPeak"
    }
    require(accentZc > weakZc) {
        "Accent click should have higher pitch (zero crossings): accentZc=$accentZc weakZc=$weakZc"
    }
    val (_, peakVol100, _) = measureClickStats(accent = true, volume = 1.0f)
    val (_, peakVol50, _) = measureClickStats(accent = true, volume = 0.5f)
    val (_, peakVol20, _) = measureClickStats(accent = true, volume = 0.2f)
    require(peakVol100 > peakVol50 && peakVol50 > peakVol20 && peakVol20 > 0.05f) {
        "Metronome volume scaling broken: v1.0=$peakVol100 v0.5=$peakVol50 v0.2=$peakVol20"
    }
    mixer.noteOn(voiceId = 5, midi = 60, velocity = 0.9f)
    mixer.metronomeClick(accent = true, volume = 0.9f)
    mixer.metronomeClick(accent = false, volume = 0.4f)
    mixer.metronomeClick(accent = true, volume = 0.0f) // muted should not add a voice
    require(mixer.activeVoiceCount() == 3) {
        "Expected piano voice + 2 non-muted metronome clicks concurrently active, got ${mixer.activeVoiceCount()}"
    }
    require(mixer.renderBlock(block, 256)) { "Expected non-silent mix with piano + metronome clicks" }
    mixer.hardStop()

    // 5. Independent javax.sound.midi read-back check on SMF bytes exported by Dart MidiEncoder
    if (midiTestFile.isFile) {
        val midiBytes = midiTestFile.readBytes()
        val seq = MidiSystem.getSequence(ByteArrayInputStream(midiBytes))
        var onCount = 0
        var offCount = 0
        val openSet = HashSet<Int>()
        for (track in seq.tracks) {
            for (i in 0 until track.size()) {
                val msg = track[i].message
                if (msg is ShortMessage) {
                    require(msg.channel != 9) { "Channel 9 percussion used!" }
                    val key = (msg.channel shl 8) or msg.data1
                    when (msg.command) {
                        ShortMessage.NOTE_ON -> {
                            if (msg.data2 > 0) {
                                require(openSet.add(key)) { "Duplicate NoteOn without NoteOff on key=$key" }
                                onCount++
                            } else {
                                require(openSet.remove(key)) { "Unmatched NoteOff(v=0) on key=$key" }
                                offCount++
                            }
                        }
                        ShortMessage.NOTE_OFF -> {
                            require(openSet.remove(key)) { "Unmatched NoteOff on key=$key" }
                            offCount++
                        }
                    }
                }
            }
        }
        require(onCount > 0 && onCount == offCount && openSet.isEmpty()) {
            "MIDI read-back pairing mismatch: on=$onCount off=$offCount unclosed=${openSet.size}"
        }
        println("JVM Native Audio & javax.sound.midi Verification PASSED (peak=$maxPeak, decayMs=${"%.1f".format(actualDecayMs)}, midiNotes=$onCount).")
    } else {
        println("JVM Native Audio Verification PASSED (peak=$maxPeak, decayMs=${"%.1f".format(actualDecayMs)}).")
    }
}
