package br.com.definitivedownloader.app

import android.content.Context
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.File

class MusicRuntimeFailure(val safeMessage: String) : Exception()

/**
 * One private pipe, one nonce-confirmed process group, no shell or global scan.
 * [spare] hands over a worker started ahead of the request, if one is ready.
 */
class AndroidMusicProcess(private val context: Context, private val payload: String,
    private val spare: () -> AndroidMusicStart? = { null },
    private val event: (String) -> Unit) {
    @Volatile private var process: Process? = null
    @Volatile private var group = 0
    @Volatile private var cancelled = false
    @Volatile private var paused = false
    private val inputLock = Any()
    val ownedGroup: Int get() = group
    val wasCancelled: Boolean get() = cancelled

    fun pause(value: Boolean) {
        paused = value
        if (group != 0) synchronized(inputLock) {
            runCatching { process?.outputStream?.let {
                it.write((JSONObject(mapOf("control" to "pause", "enabled" to value)).toString() + "\n").toByteArray())
                it.flush()
            } }
        }
    }

    fun cancel() {
        cancelled = true
        val owned = process ?: return
        // The group remains ours while descendants exist, even if Python exited.
        // Drop the Process reference at job completion so late controls do nothing.
        if (group > 1) runCatching { Os.kill(-group, OsConstants.SIGKILL) }
        // Before the ownership handshake, the bootstrap waits without children.
        owned.destroy()
    }

    fun execute(): String {
        val installation = AndroidMusicAssets.prepare(context)
        checkCancelled()
        val request = JSONObject(payload)
        // Transfers keep stdin open for pause/cancel controls.
        val download = request.optString("operation") in listOf("download", "mediaDownload")
        if (download) verifyStaging(request.getString("directory"))
        // "Ouvir" on Android joins SoundCloud's segmented stream in an app folder.
        if (request.optString("operation") == "streamUrl" && request.has("directory")) {
            verifyStaging(request.getString("directory"))
        }
        // The app received the Deezer audio itself; the engine only checks it.
        if (request.optString("operation") == "finishAudio") verifyReceived(request.getString("directory"))
        if (request.optString("operation") == "extractAudio") {
            verifyStaging(request.getString("directory"))
            verifyStatusCopy(request.getString("path"))
        }
        var temp: File? = null
        try {
            // A spare already confirmed its group and imported the providers.
            val start = spare() ?: AndroidMusicStart.launch(context, installation, warm = false)
            temp = start.temp
            val child = start.child
            process = child
            synchronized(inputLock) { group = start.group }
            checkCancelled()
            synchronized(inputLock) {
                child.outputStream.write((payload + "\n").toByteArray())
                child.outputStream.flush()
                if (!download) child.outputStream.close()
            }
            if (download && paused) pause(true)
            var result: String? = null
            var failure: String? = null
            while (true) {
                val text = start.lines.next() ?: break
                val message = JSONObject(text)
                when (message.optString("event")) {
                    "stage", "progress" -> event(text)
                    "result" -> { require(result == null); result = message.getJSONObject("result").toString() }
                    "error" -> { failure = message.optString("message").takeIf { it.length in 1..300 } }
                }
            }
            val code = child.waitFor()
            checkCancelled()
            if (failure != null) throw MusicRuntimeFailure(failure!!)
            if (code != 0 || result == null) throw MusicRuntimeFailure("O motor musical Android não concluiu a operação.")
            return result!!
        } catch (error: Exception) {
            cancel()
            throw error
        } finally {
            runCatching { process?.outputStream?.close() }
            process = null
            // This UUID directory contains runtime temporaries, never final media.
            temp?.deleteRecursively()
        }
    }

    private fun checkCancelled() { if (cancelled) throw MusicRuntimeFailure("Operação musical interrompida.") }

    // Status Saver extracts audio only from the app's own copies of the statuses.
    private fun verifyStatusCopy(path: String) {
        val file = File(path).canonicalFile
        val root = File(context.cacheDir, "imports/whatsapp-statuses").canonicalFile
        require(file.isFile && file.path.startsWith(root.path + File.separator))
        require(file.length() in 1024..AndroidStatusCopies.maxItemBytes)
    }

    private fun verifyStaging(path: String) {
        val directory = ownedDirectory(path)
        require(directory.listFiles()?.isEmpty() == true)
    }

    // Exactly one regular file, received.mp3, written by the app.
    private fun verifyReceived(path: String) {
        val directory = ownedDirectory(path)
        val entries = directory.listFiles() ?: emptyArray()
        require(entries.size == 1 && entries[0].name == "received.mp3")
        require(entries[0].canonicalFile == File(directory, "received.mp3") && entries[0].isFile)
    }

    private fun ownedDirectory(path: String): File {
        val directory = File(path).canonicalFile
        val roots = listOf(context.cacheDir, context.filesDir) + context.getExternalFilesDirs(null).filterNotNull()
        require(roots.any { directory.path.startsWith(it.canonicalPath + File.separator) })
        require(directory.isDirectory)
        return directory
    }
}
