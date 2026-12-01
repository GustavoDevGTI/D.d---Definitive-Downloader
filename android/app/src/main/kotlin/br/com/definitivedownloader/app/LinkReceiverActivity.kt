package br.com.definitivedownloader.app

import android.app.Activity
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import android.widget.Toast

/**
 * Invisible window that takes links to Capturar mídias without leaving the
 * other app: a share ("Capturar mídias (D.d)") or the notification button.
 * Android only lets the app on screen read the clipboard, so this window
 * reads it the moment it gets focus, then closes and the other app returns.
 */
open class LinkReceiverActivity : Activity() {
    /** Only the private [ClipboardLinkActivity] reads the clipboard. */
    protected open val readsClipboard = false
    private var done = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        when {
            readsClipboard -> window.decorView.postDelayed({ if (!done) deliver(null) }, 3000)
            intent?.action == Intent.ACTION_SEND -> deliver(intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString())
            else -> { done = true; finish() }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || done || !readsClipboard) return
        val clipboard = getSystemService(ClipboardManager::class.java)
        val clip = runCatching { clipboard.primaryClip }.getOrNull()
        val text = if (clip == null || clip.itemCount == 0) null
            else clip.getItemAt(0).coerceToText(this)?.toString()
        deliver(text)
    }

    private fun deliver(text: String?) {
        if (done) return
        done = true
        val added = runCatching { MediaLinkStore.add(applicationContext, text) }.getOrDefault(0)
        if (added > 0) MediaLinkStore.chime(this)
        val message = when {
            added == 1 -> "Link enviado para Capturar mídias"
            added > 1 -> "$added links enviados para Capturar mídias"
            added < 0 -> "Muitos links aguardando. Abra o D.d para analisá-los."
            readsClipboard -> "Nenhum link na área de transferência"
            else -> "Nenhum link neste compartilhamento"
        }
        Toast.makeText(applicationContext, message, Toast.LENGTH_SHORT).show()
        finish()
        @Suppress("DEPRECATION") overridePendingTransition(0, 0)
    }
}

/**
 * "Capturar link copiado" in the link capture notification. Not exported:
 * only the app's own notification opens it, so no other app can make D.d
 * read the clipboard.
 */
class ClipboardLinkActivity : LinkReceiverActivity() {
    override val readsClipboard = true
}
