package dev.melodysketch.md3

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process

class PianoAudioEngine(
    private val context: Context,
    private val bank: PianoBank,
    private val onAudioFocusLost: () -> Unit,
) {
    private val sampleRate = 48000
    private val blockFrames = 256
    private val mixer = PianoMixer(bank = bank, outputSampleRate = sampleRate)
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private val wakeLock = Object()
    private val trackLock = Object()

    @Volatile
    private var released = false

    @Volatile
    private var playingRequested = false

    @Volatile
    private var hasFocus = false

    private var audioTrack: AudioTrack? = null
    private var focusRequest: AudioFocusRequest? = null

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                hasFocus = false
                hardStopInternal(abandonFocus = change == AudioManager.AUDIOFOCUS_LOSS)
                mainHandler.post(onAudioFocusLost)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasFocus = true
            }
        }
    }

    private val renderThread = Thread(::renderLoop, "MelodyPianoAudio").apply {
        isDaemon = true
        start()
    }

    fun noteOn(voiceId: Int, midi: Int, velocity: Float = 0.9f) {
        if (released) return
        if (!ensureAudioFocus()) return
        mixer.noteOn(voiceId = voiceId, midi = midi, velocity = velocity)
        wakeRenderThread()
    }

    fun switchVoice(voiceId: Int, midi: Int, velocity: Float = 0.9f) {
        if (released) return
        if (!hasFocus && !ensureAudioFocus()) return
        mixer.switchVoice(voiceId = voiceId, midi = midi, velocity = velocity)
        wakeRenderThread()
    }

    fun beepOn(voiceId: Int) {
        if (released) return
        if (!ensureAudioFocus()) return
        mixer.beepOn(voiceId = voiceId)
        wakeRenderThread()
    }

    fun metronomeClick(accent: Boolean, volume: Float = 0.75f) {
        if (released || volume <= 0.0001f) return
        if (!ensureAudioFocus()) return
        mixer.metronomeClick(accent = accent, volume = volume)
        wakeRenderThread()
    }

    fun noteOff(voiceId: Int) {
        mixer.noteOff(voiceId)
        wakeRenderThread()
    }

    fun hardStop() {
        hardStopInternal(abandonFocus = true)
    }

    fun release() {
        released = true
        hardStopInternal(abandonFocus = true)
        synchronized(wakeLock) {
            wakeLock.notifyAll()
        }
        synchronized(trackLock) {
            audioTrack?.release()
            audioTrack = null
        }
    }

    private fun wakeRenderThread() {
        playingRequested = true
        synchronized(wakeLock) {
            wakeLock.notifyAll()
        }
    }

    private fun hardStopInternal(abandonFocus: Boolean) {
        playingRequested = false
        mixer.hardStop()
        synchronized(trackLock) {
            audioTrack?.let { track ->
                runCatching {
                    if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                        track.pause()
                    }
                    track.flush()
                }
            }
        }
        if (abandonFocus) {
            abandonAudioFocus()
        }
    }

    @Suppress("DEPRECATION")
    private fun ensureAudioFocus(): Boolean {
        if (hasFocus) return true
        val res = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setWillPauseWhenDucked(true)
                .setOnAudioFocusChangeListener(focusListener, mainHandler)
                .build().also { focusRequest = it }
            audioManager.requestAudioFocus(req)
        } else {
            audioManager.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
            )
        }
        hasFocus = res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return hasFocus
    }

    @Suppress("DEPRECATION")
    private fun abandonAudioFocus() {
        if (!hasFocus && focusRequest == null) return
        hasFocus = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { req ->
                audioManager.abandonAudioFocusRequest(req)
            }
        } else {
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    private fun ensureTrack(): AudioTrack {
        synchronized(trackLock) {
            audioTrack?.let { return it }
            val minBuf = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_STEREO,
                AudioFormat.ENCODING_PCM_16BIT,
            ).coerceAtLeast(blockFrames * 4)
            val targetBuf = maxOf(minBuf, blockFrames * 4 * 4)
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(sampleRate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .build()
                )
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setBufferSizeInBytes(targetBuf)
                .apply {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                    }
                }
                .build()
            audioTrack = track
            return track
        }
    }

    private fun renderLoop() {
        runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO) }
        val pcmBuffer = ShortArray(blockFrames * 2)
        var silentBlocks = 0
        val idleBlocksThreshold = (sampleRate * 0.7 / blockFrames).toInt()

        while (!released) {
            if (!playingRequested && !mixer.hasActiveOrTailVoices()) {
                synchronized(wakeLock) {
                    if (!released && !playingRequested && !mixer.hasActiveOrTailVoices()) {
                        wakeLock.wait(250L)
                    }
                }
                continue
            }

            val epochBefore = mixer.stopEpoch
            val active = mixer.renderBlock(pcmBuffer, blockFrames)
            if (epochBefore != mixer.stopEpoch || !playingRequested && !active) {
                silentBlocks++
                if (silentBlocks >= idleBlocksThreshold) {
                    synchronized(trackLock) {
                        audioTrack?.let { track ->
                            runCatching {
                                if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                                    track.pause()
                                    track.flush()
                                }
                            }
                        }
                    }
                    abandonAudioFocus()
                    playingRequested = false
                    silentBlocks = 0
                }
                continue
            }

            if (active) {
                silentBlocks = 0
                val track = ensureTrack()
                synchronized(trackLock) {
                    if (epochBefore == mixer.stopEpoch) {
                        if (track.playState != AudioTrack.PLAYSTATE_PLAYING) {
                            track.play()
                        }
                        track.write(pcmBuffer, 0, pcmBuffer.size)
                    }
                }
            } else {
                silentBlocks++
                if (silentBlocks >= idleBlocksThreshold) {
                    synchronized(trackLock) {
                        audioTrack?.let { track ->
                            runCatching {
                                if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
                                    track.pause()
                                    track.flush()
                                }
                            }
                        }
                    }
                    abandonAudioFocus()
                    playingRequested = false
                    silentBlocks = 0
                } else {
                    val track = audioTrack
                    if (track != null) {
                        synchronized(trackLock) {
                            if (epochBefore == mixer.stopEpoch &&
                                track.playState == AudioTrack.PLAYSTATE_PLAYING
                            ) {
                                track.write(pcmBuffer, 0, pcmBuffer.size)
                            }
                        }
                    }
                }
            }
        }
    }
}
