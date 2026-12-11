package dev.melodysketch.md3

import kotlin.math.abs
import kotlin.math.tanh

class PianoMixer(
    private val bank: PianoBank,
    val outputSampleRate: Int = 48000,
) {
    private val lock = Any()
    private val activeVoices = LinkedHashMap<Int, AudioVoice>()
    private val tailVoices = ArrayList<AudioVoice>()
    private val maxVoices = 64

    @Volatile
    var stopEpoch: Long = 0L
        private set

    fun noteOn(voiceId: Int, midi: Int, velocity: Float = 0.9f) {
        val clampedMidi = midi.coerceIn(0, 127)
        val sample = bank.nearestSample(clampedMidi)
        val step = bank.computeStepRatio(sample, clampedMidi, outputSampleRate)
        val voice = PianoVoice(
            voiceId = voiceId,
            midi = clampedMidi,
            sample = sample,
            stepRatio = step,
            velocityGain = velocity.coerceIn(0.05f, 1.0f),
            outputSampleRate = outputSampleRate,
        )
        synchronized(lock) {
            val existing = activeVoices.remove(voiceId)
            if (existing != null && !existing.isFinished) {
                existing.triggerCrossfadeOut(fadeFrames = (outputSampleRate * 2) / 1000)
                tailVoices.add(existing)
            }
            activeVoices[voiceId] = voice
            trimOverflowVoicesLocked()
        }
    }

    fun switchVoice(voiceId: Int, midi: Int, velocity: Float = 0.9f) {
        noteOn(voiceId = voiceId, midi = midi, velocity = velocity)
    }

    fun beepOn(voiceId: Int) {
        synchronized(lock) {
            val existing = activeVoices[voiceId]
            if (existing is BeepVoice && !existing.isReleasing && !existing.isFinished) {
                return
            }
            val removed = activeVoices.remove(voiceId)
            if (removed != null && !removed.isFinished) {
                removed.triggerCrossfadeOut(fadeFrames = (outputSampleRate * 2) / 1000)
                tailVoices.add(removed)
            }
            activeVoices[voiceId] = BeepVoice(
                voiceId = voiceId,
                outputSampleRate = outputSampleRate,
            )
            trimOverflowVoicesLocked()
        }
    }

    fun metronomeClick(accent: Boolean, volume: Float = 0.75f) {
        val clamped = volume.coerceIn(0.0f, 1.0f)
        if (clamped <= 0.0001f) return
        synchronized(lock) {
            tailVoices.add(
                MetronomeClickVoice(
                    outputSampleRate = outputSampleRate,
                    accent = accent,
                    volume = clamped,
                ),
            )
            trimOverflowVoicesLocked()
        }
    }

    fun noteOff(voiceId: Int) {
        synchronized(lock) {
            val existing = activeVoices.remove(voiceId) ?: return
            existing.triggerNoteOff(outputSampleRate)
            if (!existing.isFinished) {
                tailVoices.add(existing)
            }
            trimOverflowVoicesLocked()
        }
    }

    fun hardStop() {
        synchronized(lock) {
            stopEpoch++
            activeVoices.clear()
            tailVoices.clear()
        }
    }

    fun hasActiveOrTailVoices(): Boolean {
        synchronized(lock) {
            return activeVoices.isNotEmpty() || tailVoices.isNotEmpty()
        }
    }

    fun activeVoiceCount(): Int {
        synchronized(lock) {
            return activeVoices.size + tailVoices.size
        }
    }

    fun renderBlock(outInterleaved: ShortArray, frameCount: Int): Boolean {
        val mixL = FloatArray(frameCount)
        val mixR = FloatArray(frameCount)
        val framePair = FloatArray(2)
        var anyContributed = false

        synchronized(lock) {
            if (activeVoices.isEmpty() && tailVoices.isEmpty()) {
                outInterleaved.fill(0, 0, frameCount * 2)
                return false
            }

            val activeIter = activeVoices.entries.iterator()
            while (activeIter.hasNext()) {
                val voice = activeIter.next().value
                var activeAlive = true
                for (f in 0 until frameCount) {
                    framePair[0] = 0f
                    framePair[1] = 0f
                    if (voice.renderFrame(framePair)) {
                        mixL[f] += framePair[0]
                        mixR[f] += framePair[1]
                        anyContributed = true
                    } else {
                        activeAlive = false
                        break
                    }
                }
                if (!activeAlive || voice.isFinished) {
                    activeIter.remove()
                }
            }

            val tailIter = tailVoices.iterator()
            while (tailIter.hasNext()) {
                val voice = tailIter.next()
                var tailAlive = true
                for (f in 0 until frameCount) {
                    framePair[0] = 0f
                    framePair[1] = 0f
                    if (voice.renderFrame(framePair)) {
                        mixL[f] += framePair[0]
                        mixR[f] += framePair[1]
                        anyContributed = true
                    } else {
                        tailAlive = false
                        break
                    }
                }
                if (!tailAlive || voice.isFinished) {
                    tailIter.remove()
                }
            }
        }

        val gainScale = 0.65f
        for (f in 0 until frameCount) {
            val l = softLimit(mixL[f] * gainScale)
            val r = softLimit(mixR[f] * gainScale)
            outInterleaved[f * 2] = (l * 32767f).toInt().coerceIn(-32768, 32767).toShort()
            outInterleaved[f * 2 + 1] = (r * 32767f).toInt().coerceIn(-32768, 32767).toShort()
        }
        return anyContributed
    }

    private fun trimOverflowVoicesLocked() {
        while (activeVoices.size + tailVoices.size > maxVoices && tailVoices.isNotEmpty()) {
            tailVoices.removeAt(0)
        }
    }

    companion object {
        private fun softLimit(x: Float): Float {
            val ax = abs(x)
            if (ax <= 0.75f) return x
            val sign = if (x >= 0f) 1f else -1f
            val over = (ax - 0.75f) / 0.25f
            return sign * (0.75f + 0.25f * tanh(over.toDouble()).toFloat())
        }
    }
}
