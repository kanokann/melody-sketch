package dev.melodysketch.md3

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.MethodChannel

class MidiSafExporter(private val activity: Activity) {
    private var pendingResult: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null

    fun exportMidi(suggestedName: String, bytes: ByteArray, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("EXPORT_IN_PROGRESS", "上一次导出尚未结束", null)
            return
        }
        pendingResult = result
        pendingBytes = bytes
        val safeName = if (suggestedName.lowercase().endsWith(".mid")) {
            suggestedName
        } else {
            "$suggestedName.mid"
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "audio/midi"
            putExtra(Intent.EXTRA_TITLE, safeName)
        }
        runCatching {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_CREATE_MIDI)
        }.onFailure { err ->
            val cb = pendingResult
            pendingResult = null
            pendingBytes = null
            cb?.error("SAF_UNAVAILABLE", err.message, null)
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CREATE_MIDI) return false
        val cb = pendingResult ?: return true
        val bytes = pendingBytes
        pendingResult = null
        pendingBytes = null

        if (resultCode != Activity.RESULT_OK || data?.data == null || bytes == null) {
            cb.success(mapOf("status" to "cancelled"))
            return true
        }

        val uri = data.data!!
        runCatching {
            activity.contentResolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: error("无法打开目标输出流")
        }.onSuccess {
            cb.success(mapOf("status" to "saved", "uri" to uri.toString()))
        }.onFailure { err ->
            cb.error("WRITE_FAILED", err.message, null)
        }
        return true
    }

    companion object {
        const val REQUEST_CREATE_MIDI = 4102
    }
}
