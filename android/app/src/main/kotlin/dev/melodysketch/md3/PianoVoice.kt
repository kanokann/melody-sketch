package dev.melodysketch.md3

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.sin

interface AudioVoice {
    val voiceId: Int
    val isFinished: Boolean
    fun triggerNoteOff(outputSampleRate: Int)
    fun triggerCrossfadeOut(fadeFrames: Int = 96)
    fun renderFrame(outPair: FloatArray): Boolean
}

class PianoVoice(
    override val voiceId: Int,
    val midi: Int,
    private val sample: PianoSample,
    private val stepRatio: Double,
    private val velocityGain: Float,
    outputSampleRate: Int,
) : AudioVoice {
    var cursor: Double = 0.0
        private set

    private var heldFrames: Long = 0L
    private val attackTotalFrames: Int = ((outputSampleRate * 2.0) / 1000.0).toInt().coerceAtLeast(1)
    private var attackFrame: Int = 0

    var isReleasing: Boolean = false
        private set
    private var releaseFrame: Int = 0
    private var releaseTotalFrames: Int = 0
    private var releaseStartGain: Double = 1.0

    var lastSampleLeft: Float = 0f
        private set
    var lastSampleRight: Float = 0f
        private set
    var lastEnvelope: Double = 0.0
        private set

    override var isFinished: Boolean = false
        private set

    val releaseDurationMs: Double
        get() = if (releaseTotalFrames <= 0) 0.0 else releaseTotalFrames * 1000.0 / currentOutputSampleRate

    private var currentOutputSampleRate: Int = outputSampleRate

    override fun triggerNoteOff(outputSampleRate: Int) {
        if (isReleasing || isFinished) return
        currentOutputSampleRate = outputSampleRate
        isReleasing = true
        releaseStartGain = 1.0
        releaseFrame = 0
        val heldMs = heldFrames * 1000.0 / outputSampleRate
        val durationMs = computeAdaptiveReleaseMs(midi = midi, heldMs = heldMs)
        releaseTotalFrames = ((durationMs / 1000.0) * outputSampleRate).toInt().coerceAtLeast(1)
    }

    override fun triggerCrossfadeOut(fadeFrames: Int) {
        if (isFinished) return
        if (isReleasing && (releaseTotalFrames - releaseFrame) <= fadeFrames) return
        isReleasing = true
        releaseStartGain = 1.0
        releaseFrame = 0
        releaseTotalFrames = fadeFrames.coerceAtLeast(1)
    }

    override fun renderFrame(outPair: FloatArray): Boolean {
        if (isFinished) return false
        val totalFrames = sample.frameCount
        val intIdx = floor(cursor).toInt()
        if (intIdx >= totalFrames - 1) {
            isFinished = true
            return false
        }

        val frac = cursor - intIdx
        val pcm = sample.pcmInterleaved
        val i0 = (intIdx - 1).coerceAtLeast(0) * 2
        val i1 = intIdx * 2
        val i2 = (intIdx + 1).coerceAtMost(totalFrames - 1) * 2
        val i3 = (intIdx + 2).coerceAtMost(totalFrames - 1) * 2

        val rawL = hermite(
            pcm[i0].toDouble(),
            pcm[i1].toDouble(),
            pcm[i2].toDouble(),
            pcm[i3].toDouble(),
            frac,
        ) / 32768.0
        val rawR = hermite(
            pcm[i0 + 1].toDouble(),
            pcm[i1 + 1].toDouble(),
            pcm[i2 + 1].toDouble(),
            pcm[i3 + 1].toDouble(),
            frac,
        ) / 32768.0

        val attackGain = if (attackFrame < attackTotalFrames) {
            val g = 0.5 * (1.0 - cos(PI * attackFrame / attackTotalFrames.toDouble()))
            attackFrame++
            g
        } else {
            1.0
        }

        val releaseGain = if (isReleasing) {
            if (releaseFrame >= releaseTotalFrames) {
                isFinished = true
                return false
            }
            // Frame 0 of release has progress = 0.0 -> cos(0) = 1.0 -> releaseGain = 1.0 (zero jump)
            val progress = releaseFrame.toDouble() / releaseTotalFrames.toDouble()
            val env = releaseStartGain * 0.5 * (1.0 + cos(PI * progress))
            releaseFrame++
            if (releaseFrame >= releaseTotalFrames) {
                isFinished = true
            }
            env
        } else {
            1.0
        }

        val env = attackGain * releaseGain * velocityGain.toDouble()
        lastEnvelope = env
        lastSampleLeft = (rawL * env).toFloat()
        lastSampleRight = (rawR * env).toFloat()

        outPair[0] += lastSampleLeft
        outPair[1] += lastSampleRight

        cursor += stepRatio
        if (!isReleasing) {
            heldFrames++
        }
        return true
    }

    companion object {
        fun computeAdaptiveReleaseMs(midi: Int, heldMs: Double): Double {
            val pitchNorm = ((midi - 21).toDouble() / 87.0).coerceIn(0.0, 1.0)
            val holdNorm = (heldMs / 600.0).coerceIn(0.0, 1.0)
            return 80.0 + 100.0 * (1.0 - pitchNorm) + 60.0 * holdNorm
        }

        private fun hermite(y0: Double, y1: Double, y2: Double, y3: Double, t: Double): Double {
            val c0 = y1
            val c1 = 0.5 * (y2 - y0)
            val c2 = y0 - 2.5 * y1 + 2.0 * y2 - 0.5 * y3
            val c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
            return ((c3 * t + c2) * t + c1) * t + c0
        }
    }
}

/**
 * Continuous 1000 Hz pure sine alert beep used when touch input exceeds the 88-key piano range.
 * Sustains at constant amplitude until noteOff or crossfade, with a 60 ms minimum audible gate.
 */
class BeepVoice(
    override val voiceId: Int,
    private val outputSampleRate: Int = 48000,
    private val frequencyHz: Double = 1000.0,
    private val amplitude: Double = 0.28,
) : AudioVoice {
    private val phaseIncrement: Double = (2.0 * PI * frequencyHz) / outputSampleRate.toDouble()
    private var phase: Double = 0.0
    private var renderedFrames: Long = 0L

    private val attackFrames: Int = ((outputSampleRate * 3.0) / 1000.0).toInt().coerceAtLeast(1)
    private val minAudibleFrames: Long = ((outputSampleRate * 60.0) / 1000.0).toLong().coerceAtLeast(1L)
    private val defaultReleaseFrames: Int = ((outputSampleRate * 18.0) / 1000.0).toInt().coerceAtLeast(1)

    var isReleasing: Boolean = false
        private set
    private var pendingRelease: Boolean = false
    private var releaseStartFrame: Long = 0L
    private var releaseFrame: Int = 0
    private var releaseTotalFrames: Int = defaultReleaseFrames

    override var isFinished: Boolean = false
        private set

    override fun triggerNoteOff(outputSampleRate: Int) {
        if (isReleasing || isFinished || pendingRelease) return
        if (renderedFrames < minAudibleFrames) {
            pendingRelease = true
            releaseStartFrame = minAudibleFrames
            releaseTotalFrames = defaultReleaseFrames
        } else {
            isReleasing = true
            releaseFrame = 0
            releaseTotalFrames = defaultReleaseFrames
        }
    }

    override fun triggerCrossfadeOut(fadeFrames: Int) {
        if (isFinished) return
        pendingRelease = false
        if (isReleasing && (releaseTotalFrames - releaseFrame) <= fadeFrames) return
        isReleasing = true
        releaseFrame = 0
        releaseTotalFrames = fadeFrames.coerceAtLeast(1)
    }

    override fun renderFrame(outPair: FloatArray): Boolean {
        if (isFinished) return false
        if (pendingRelease && renderedFrames >= releaseStartFrame) {
            pendingRelease = false
            isReleasing = true
            releaseFrame = 0
        }

        val attackGain = if (renderedFrames < attackFrames) {
            0.5 * (1.0 - cos(PI * renderedFrames.toDouble() / attackFrames.toDouble()))
        } else {
            1.0
        }

        val releaseGain = if (isReleasing) {
            if (releaseFrame >= releaseTotalFrames) {
                isFinished = true
                return false
            }
            val progress = releaseFrame.toDouble() / releaseTotalFrames.toDouble()
            val env = 0.5 * (1.0 + cos(PI * progress))
            releaseFrame++
            if (releaseFrame >= releaseTotalFrames) {
                isFinished = true
            }
            env
        } else {
            1.0
        }

        val sampleVal = (sin(phase) * amplitude * attackGain * releaseGain).toFloat()
        outPair[0] += sampleVal
        outPair[1] += sampleVal

        phase += phaseIncrement
        if (phase >= 2.0 * PI) {
            phase -= 2.0 * PI
        }
        renderedFrames++
        return true
    }
}

/**
 * Crisp percussive woodblock metronome click (~32 ms).
 * First beat of the bar (accent = true) plays at a distinctly higher pitch and fuller attack/level
 * than weak beats (accent = false).
 */
class MetronomeClickVoice(
    override val voiceId: Int = -1,
    private val outputSampleRate: Int = 48000,
    val accent: Boolean,
    val volume: Float = 0.75f,
) : AudioVoice {
    private val totalFrames: Int = ((outputSampleRate * 32.0) / 1000.0).toInt().coerceAtLeast(1)
    private val attackFrames: Int = ((outputSampleRate * 1.0) / 1000.0).toInt().coerceAtLeast(1)
    private val clampedVolume: Double = volume.coerceIn(0.0f, 1.0f).toDouble()
    private val freqHz: Double = if (accent) 1560.0 else 1040.0
    private val harmonicWeight: Double = if (accent) 0.35 else 0.20
    private val amplitude: Double = (if (accent) 0.72 else 0.44) * clampedVolume
    private val decayRate: Double = if (accent) 120.0 else 145.0
    private val phaseIncrement: Double = (2.0 * PI * freqHz) / outputSampleRate.toDouble()

    private var phase: Double = 0.0
    private var renderedFrames: Int = 0
    private var fadeOutActive: Boolean = false
    private var fadeFrame: Int = 0
    private var fadeTotalFrames: Int = 1

    override var isFinished: Boolean = false
        private set

    override fun triggerNoteOff(outputSampleRate: Int) {
        // Short one-shot click finishes automatically in ~32 ms.
    }

    override fun triggerCrossfadeOut(fadeFrames: Int) {
        if (isFinished || fadeOutActive) return
        fadeOutActive = true
        fadeFrame = 0
        fadeTotalFrames = fadeFrames.coerceAtLeast(1)
    }

    override fun renderFrame(outPair: FloatArray): Boolean {
        if (isFinished || renderedFrames >= totalFrames) {
            isFinished = true
            return false
        }

        val attackGain = if (renderedFrames < attackFrames) {
            0.5 * (1.0 - cos(PI * renderedFrames.toDouble() / attackFrames.toDouble()))
        } else {
            1.0
        }

        val fadeOutGain = if (fadeOutActive) {
            if (fadeFrame >= fadeTotalFrames) {
                isFinished = true
                return false
            }
            val g = 0.5 * (1.0 + cos(PI * fadeFrame.toDouble() / fadeTotalFrames.toDouble()))
            fadeFrame++
            g
        } else {
            1.0
        }

        val tSec = renderedFrames.toDouble() / outputSampleRate.toDouble()
        val env = attackGain * fadeOutGain * exp(-tSec * decayRate) * amplitude
        val wave = sin(phase) + harmonicWeight * sin(2.0 * phase)
        val sampleVal = (wave * env).toFloat()

        outPair[0] += sampleVal
        outPair[1] += sampleVal

        phase += phaseIncrement
        if (phase >= 2.0 * PI) {
            phase -= 2.0 * PI
        }
        renderedFrames++
        if (renderedFrames >= totalFrames) {
            isFinished = true
        }
        return true
    }
}
