package dev.melodysketch.md3

import android.content.res.AssetManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.pow

data class PianoSample(
    val rootMidi: Int,
    val sampleRate: Int,
    val channels: Int,
    val pcmInterleaved: ShortArray,
    val tuneCents: Int,
) {
    val frameCount: Int get() = pcmInterleaved.size / channels
}

class PianoBank private constructor(
    private val samplesByMidi: Map<Int, PianoSample>,
) {
    private val sortedRoots: IntArray = samplesByMidi.keys.sorted().toIntArray()

    init {
        require(sortedRoots.isNotEmpty()) { "PianoBank requires at least one root sample" }
    }

    fun nearestSample(targetMidi: Int): PianoSample {
        var bestRoot = sortedRoots[0]
        var bestDist = abs(targetMidi - bestRoot)
        for (i in 1 until sortedRoots.size) {
            val root = sortedRoots[i]
            val dist = abs(targetMidi - root)
            if (dist < bestDist) {
                bestDist = dist
                bestRoot = root
            }
        }
        return samplesByMidi.getValue(bestRoot)
    }

    fun computeStepRatio(sample: PianoSample, targetMidi: Int, outputSampleRate: Int): Double {
        val clampedMidi = targetMidi.coerceIn(0, 127)
        val semitoneDelta = (clampedMidi - sample.rootMidi).toDouble()
        val totalCents = semitoneDelta * 100.0 + sample.tuneCents.toDouble()
        return (sample.sampleRate.toDouble() / outputSampleRate.toDouble()) *
            2.0.pow(totalCents / 1200.0)
    }

    companion object {
        val ROOT_MIDIS = (21..108 step 3).toList()

        fun fromAssets(assets: AssetManager, basePath: String = "piano"): PianoBank {
            val tuningText = assets.open("$basePath/tuning.json").bufferedReader().use { it.readText() }
            val tuning = parseTuningJson(tuningText)
            val map = LinkedHashMap<Int, PianoSample>(ROOT_MIDIS.size)
            for (midi in ROOT_MIDIS) {
                assets.open("$basePath/$midi.wav").use { stream ->
                    map[midi] = decodeWav(midi, stream, tuning[midi] ?: 0)
                }
            }
            return PianoBank(map)
        }

        fun fromDirectory(dir: File): PianoBank {
            val tuningText = File(dir, "tuning.json").readText()
            val tuning = parseTuningJson(tuningText)
            val map = LinkedHashMap<Int, PianoSample>(ROOT_MIDIS.size)
            for (midi in ROOT_MIDIS) {
                File(dir, "$midi.wav").inputStream().use { stream ->
                    map[midi] = decodeWav(midi, stream, tuning[midi] ?: 0)
                }
            }
            return PianoBank(map)
        }

        internal fun parseTuningJson(jsonText: String): Map<Int, Int> {
            // Simple parser avoids external JSON dependency in standalone JVM tests if needed,
            // while remaining compatible with Android's org.json.JSONObject.
            val result = HashMap<Int, Int>()
            val cleaned = jsonText.trim().removePrefix("{").removeSuffix("}")
            if (cleaned.isBlank()) return result
            for (entry in cleaned.split(",")) {
                val parts = entry.split(":")
                if (parts.size == 2) {
                    val key = parts[0].trim().trim('"').toIntOrNull()
                    val value = parts[1].trim().toIntOrNull()
                    if (key != null && value != null) {
                        result[key] = value
                    }
                }
            }
            return result
        }

        internal fun decodeWav(rootMidi: Int, input: InputStream, tuneCents: Int): PianoSample {
            val buffer = ByteArrayOutputStream()
            val tmp = ByteArray(16384)
            while (true) {
                val read = input.read(tmp)
                if (read <= 0) break
                buffer.write(tmp, 0, read)
            }
            val bytes = buffer.toByteArray()
            require(bytes.size >= 44) { "WAV too small for $rootMidi" }
            val bb = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            require(
                bytes[0] == 'R'.code.toByte() &&
                    bytes[1] == 'I'.code.toByte() &&
                    bytes[2] == 'F'.code.toByte() &&
                    bytes[3] == 'F'.code.toByte() &&
                    bytes[8] == 'W'.code.toByte() &&
                    bytes[9] == 'A'.code.toByte() &&
                    bytes[10] == 'V'.code.toByte() &&
                    bytes[11] == 'E'.code.toByte()
            ) { "Invalid RIFF/WAVE header for $rootMidi" }

            var pos = 12
            var audioFormat = 0
            var channels = 0
            var sampleRate = 0
            var bitsPerSample = 0
            var dataOffset = -1
            var dataSize = 0

            while (pos + 8 <= bytes.size) {
                val id = String(bytes, pos, 4, Charsets.US_ASCII)
                val size = bb.getInt(pos + 4)
                val chunkStart = pos + 8
                require(size >= 0 && chunkStart + size <= bytes.size) {
                    "Corrupt chunk '$id' in $rootMidi.wav"
                }
                when (id) {
                    "fmt " -> {
                        audioFormat = bb.getShort(chunkStart).toInt() and 0xFFFF
                        channels = bb.getShort(chunkStart + 2).toInt() and 0xFFFF
                        sampleRate = bb.getInt(chunkStart + 4)
                        bitsPerSample = bb.getShort(chunkStart + 14).toInt() and 0xFFFF
                    }
                    "data" -> {
                        dataOffset = chunkStart
                        dataSize = size
                    }
                }
                pos = chunkStart + size + (size and 1)
            }

            require(audioFormat == 1 && channels == 2 && bitsPerSample == 16 && dataOffset >= 0) {
                "Unsupported PCM format in $rootMidi.wav (fmt=$audioFormat, ch=$channels, bits=$bitsPerSample)"
            }
            val shortCount = dataSize / 2
            val shorts = ShortArray(shortCount)
            bb.position(dataOffset)
            bb.asShortBuffer().get(shorts)
            return PianoSample(
                rootMidi = rootMidi,
                sampleRate = sampleRate,
                channels = channels,
                pcmInterleaved = shorts,
                tuneCents = tuneCents,
            )
        }
    }
}
