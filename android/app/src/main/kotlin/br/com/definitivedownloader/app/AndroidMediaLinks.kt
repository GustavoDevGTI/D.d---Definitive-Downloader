package br.com.definitivedownloader.app

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray

/**
 * Links sent to Vídeos e Fotos → Capturar mídias from outside the app: the
 * "Capturar mídias (D.d)" share target and the "Capturar link copiado" button
 * of the link capture notification. Texts wait in a small private list until
 * the app takes them, so a link survives a closed app.
 */
object MediaLinkStore {
    private const val MAX_TEXTS = 50
    private const val MAX_TEXT = 16 * 1024
    private val link = Regex("""https?://[^\s<>"']+""")

    /** Links found in [text], up to the per-copy limit used by the app. */
    fun count(text: String?): Int = if (text == null) 0 else link.findAll(text).take(50).count()

    @Synchronized
    fun add(context: Context, text: String?): Int {
        val found = count(text)
        if (found == 0 || text == null || text.length > MAX_TEXT) return 0
        val prefs = context.getSharedPreferences("dd-media-links", Context.MODE_PRIVATE)
        val pending = runCatching { JSONArray(prefs.getString("pending", "[]")) }.getOrDefault(JSONArray())
        if (pending.length() >= MAX_TEXTS) return -1
        pending.put(text)
        prefs.edit().putString("pending", pending.toString()).commit()
        AndroidMediaLinks.current?.changed()
        return found
    }

    @Synchronized
    fun take(context: Context): List<String> {
        val prefs = context.getSharedPreferences("dd-media-links", Context.MODE_PRIVATE)
        val pending = runCatching { JSONArray(prefs.getString("pending", "[]")) }.getOrDefault(JSONArray())
        prefs.edit().remove("pending").commit()
        return (0 until pending.length()).map { pending.getString(it) }
    }

    /** The app's own chime (res/raw/link_notice.wav). */
    fun chime(context: Context) {
        runCatching {
            MediaPlayer.create(context.applicationContext, R.raw.link_notice)?.apply {
                setOnCompletionListener { it.release() }
                start()
            }
        }
    }
}

class AndroidMediaLinks(private val app: Context, messenger: BinaryMessenger,
                        private val background: AndroidBackgroundChannel) {
    companion object {
        @Volatile var current: AndroidMediaLinks? = null
        const val CHANNEL_ID = "dd-links-capture"
        const val NOTIFICATION_ID = 7303
    }

    private val channel = MethodChannel(messenger, "br.com.definitivedownloader/media-links")
    private val main = Handler(Looper.getMainLooper())

    init {
        current = this
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "take" -> result.success(MediaLinkStore.take(app))
                    "captureNotification" -> result.success(notification(call.argument<Boolean>("enabled") == true))
                    "notificationShown" -> result.success(shown())
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("links", "Não foi possível usar a captura de links do Android.", null)
            }
        }
    }

    fun changed() { main.post { channel.invokeMethod("changed", null) } }

    private fun manager() = app.getSystemService(NotificationManager::class.java)

    private fun granted() = Build.VERSION.SDK_INT < 33 ||
        app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun shown() = manager().activeNotifications.any { it.id == NOTIFICATION_ID }

    /**
     * Ongoing notice while capture is on. A tap on the notice itself reads
     * the copied link, so it works even when Android shows it collapsed.
     */
    private fun notification(enabled: Boolean): Boolean {
        if (!enabled) { manager().cancel(NOTIFICATION_ID); return false }
        if (!granted()) {
            background.activity?.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4913)
            return false
        }
        if (Build.VERSION.SDK_INT >= 26) {
            // Default importance keeps it out of the collapsed "Silent" group;
            // no sound, since each capture already plays the app's chime.
            manager().createNotificationChannel(NotificationChannel(CHANNEL_ID, "Captura de links",
                NotificationManager.IMPORTANCE_DEFAULT).apply { setSound(null, null); enableVibration(false) })
        }
        val capture = PendingIntent.getActivity(app, 1,
            Intent(app, ClipboardLinkActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(app, 2,
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(app, CHANNEL_ID)
            else @Suppress("DEPRECATION") Notification.Builder(app)
        builder.setSmallIcon(android.R.drawable.ic_menu_add)
            .setContentTitle("Capturar link copiado")
            .setContentText("Toque aqui depois de copiar um link.")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(capture)
            .addAction(Notification.Action.Builder(null, "Abrir o D.d", open).build())
        manager().notify(NOTIFICATION_ID, builder.build())
        return true
    }
}
