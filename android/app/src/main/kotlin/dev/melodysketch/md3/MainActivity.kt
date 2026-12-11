package dev.melodysketch.md3

import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "dev.melodysketch.md3/platform"
    private var methodChannel: MethodChannel? = null
    private var audioEngine: PianoAudioEngine? = null
    private var midiExporter: MidiSafExporter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bank = PianoBank.fromAssets(assets, "piano")
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        val engine = PianoAudioEngine(
            context = applicationContext,
            bank = bank,
            onAudioFocusLost = {
                channel.invokeMethod("onAudioFocusLost", null)
            },
        )
        audioEngine = engine
        val exporter = MidiSafExporter(this)
        midiExporter = exporter

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getStorageDir" -> {
                    val dir = File(filesDir, "sketches")
                    if (!dir.exists()) dir.mkdirs()
                    result.success(dir.absolutePath)
                }
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(null)
                }
                "noteOn" -> {
                    val voiceId = call.argument<Int>("voiceId") ?: 0
                    val midi = call.argument<Int>("midi") ?: 60
                    val velocity = (call.argument<Double>("velocity") ?: 0.9).toFloat()
                    engine.noteOn(voiceId = voiceId, midi = midi, velocity = velocity)
                    result.success(null)
                }
                "switchVoice" -> {
                    val voiceId = call.argument<Int>("voiceId") ?: 0
                    val midi = call.argument<Int>("midi") ?: 60
                    val velocity = (call.argument<Double>("velocity") ?: 0.9).toFloat()
                    engine.switchVoice(voiceId = voiceId, midi = midi, velocity = velocity)
                    result.success(null)
                }
                "beepOn" -> {
                    val voiceId = call.argument<Int>("voiceId") ?: 0
                    engine.beepOn(voiceId = voiceId)
                    result.success(null)
                }
                "metronomeClick" -> {
                    val accent = call.argument<Boolean>("accent") ?: false
                    val volume = (call.argument<Double>("volume") ?: 0.75).toFloat()
                    engine.metronomeClick(accent = accent, volume = volume)
                    result.success(null)
                }
                "noteOff" -> {
                    val voiceId = call.argument<Int>("voiceId") ?: 0
                    engine.noteOff(voiceId)
                    result.success(null)
                }
                "hardStop" -> {
                    engine.hardStop()
                    result.success(null)
                }
                "exportMidi" -> {
                    val name = call.argument<String>("suggestedName") ?: "melody.mid"
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("INVALID_ARGS", "Missing MIDI bytes", null)
                    } else {
                        exporter.exportMidi(name, bytes, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) {
            audioEngine?.hardStop()
            methodChannel?.invokeMethod("onAudioFocusLost", null)
        }
    }

    override fun onPause() {
        audioEngine?.hardStop()
        methodChannel?.invokeMethod("onAudioFocusLost", null)
        super.onPause()
    }

    override fun onStop() {
        audioEngine?.hardStop()
        super.onStop()
    }

    override fun onDestroy() {
        audioEngine?.release()
        audioEngine = null
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (midiExporter?.handleActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }
}
