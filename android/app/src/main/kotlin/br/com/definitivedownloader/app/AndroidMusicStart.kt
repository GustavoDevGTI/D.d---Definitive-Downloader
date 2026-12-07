package br.com.definitivedownloader.app

import android.content.Context
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.UUID

/** The worker's protocol lines, bounded per line and for the whole job. */
class MusicLineReader(stream: InputStream) {
    private val input = stream.buffered()
    private var received = 0

    /** One line, or null at the end of the output. */
    fun next(): String? {
        val line = ByteArrayOutputStream()
        while (true) {
            val byte = input.read()
            if (byte < 0) return if (line.size() == 0) null else line.toString("UTF-8")
            check(++received <= 2 * 1024 * 1024)
            if (byte == 10) {
                if (line.size() == 0) continue
                return line.toString("UTF-8")
            }
            check(line.size() < 32768)
            line.write(byte)
        }
    }
}

/**
 * A worker whose ownership is confirmed: it announced its nonce and its own
 * process group, received the acknowledgement and now waits for its request.
 * A spare (warm) also imported the providers already, so a request runs at once.
 */
class AndroidMusicStart private constructor(
    val child: Process,
    val lines: MusicLineReader,
    val group: Int,
    val temp: File,
) {
    val alive: Boolean get() = child.isAlive

    /** Stops a worker that never received a request (the group is only its own). */
    fun discard() {
        runCatching { Os.kill(-group, OsConstants.SIGKILL) }
        child.destroy()
        temp.deleteRecursively()
    }

    companion object {
        fun launch(context: Context, installation: AndroidMusicInstallation, warm: Boolean): AndroidMusicStart {
            val nonce = UUID.randomUUID().toString()
            val temp = File(context.cacheDir, "dd-native-jobs/$nonce").apply { check(mkdirs()) }
            val builder = ProcessBuilder(installation.python.path, "-u", File(installation.bundle, "entry.py").path)
            builder.directory(installation.bundle)
            builder.environment().putAll(installation.environment)
            builder.environment()["DD_JOB_NONCE"] = nonce
            builder.environment()["TMPDIR"] = temp.path
            if (warm) builder.environment()["DD_WARM"] = "1"
            val child = try { builder.start() } catch (error: Exception) {
                temp.deleteRecursively(); throw error
            }
            // Drain stderr without storing/logging credentials, URLs or banners.
            Thread({ runCatching { child.errorStream.use { stream ->
                val buffer = ByteArray(8192)
                while (stream.read(buffer) >= 0) { /* bounded working memory */ }
            } } }, "dd-music-stderr").apply { isDaemon = true; start() }
            try {
                val lines = MusicLineReader(child.inputStream)
                val message = JSONObject(lines.next() ?: throw MusicRuntimeFailure("O motor musical Android não iniciou."))
                require(message.optString("event") == "started" && message.getString("nonce") == nonce)
                val pid = message.getInt("pid")
                require(pid > 1 && pid == message.getInt("group"))
                // No provider code runs in the worker before this acknowledgement.
                child.outputStream.write((JSONObject(mapOf("start" to nonce)).toString() + "\n").toByteArray())
                child.outputStream.flush()
                return AndroidMusicStart(child, lines, pid, temp)
            } catch (error: Exception) {
                child.destroy()
                temp.deleteRecursively()
                throw error
            }
        }
    }
}
