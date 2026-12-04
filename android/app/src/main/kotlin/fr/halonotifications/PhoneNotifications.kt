package fr.halonotifications

import android.app.Notification
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.graphics.drawable.Icon
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * Lit les notifications du téléphone et les transmet à l'app Flutter :
 *  - les notifications ordinaires (messages, mails…) ;
 *  - le guidage de Google Maps (flèche, distance, rue, heure d'arrivée).
 * Rien n'est envoyé sur Internet.
 */
class PhoneNotifications : NotificationListenerService() {
    companion object {
        /** Abonné côté Flutter (null quand l'app n'est pas ouverte). */
        var sink: ((Map<String, Any?>) -> Unit)? = null
        /** Dernier état du guidage Maps (pour l'afficher dès qu'on ouvre le mode GPS). */
        @Volatile var lastNav: Map<String, Any?>? = null
        private val main = Handler(Looper.getMainLooper())
        private val recent = LinkedHashMap<String, Long>()
        private var lastNavSig = ""

        val NAV_APPS = setOf(
            "com.google.android.apps.maps",
            "com.google.android.apps.mapslite",
            "com.waze",
        )
    }

    override fun onListenerConnected() {
        // le guidage peut avoir démarré avant l'app
        try {
            activeNotifications?.filter { it.packageName in NAV_APPS }?.forEach { onNav(it) }
        } catch (_: Throwable) {
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            if (sbn.packageName in NAV_APPS) {
                onNav(sbn)
                return
            }
            if (sbn.notification.category == Notification.CATEGORY_CALL) {
                PhoneExtras.callEvent(sbn, label(sbn.packageName))?.let { e -> main.post { sink?.invoke(e) } }
                return
            }
            onMessage(sbn)
        } catch (_: Throwable) {
            // jamais de plantage pour une notification bizarre
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        if (sbn.notification.category == Notification.CATEGORY_CALL && sbn.key == PhoneExtras.callKey) {
            PhoneExtras.callKey = null
            main.post { sink?.invoke(mapOf("type" to "callEnd")) }
            return
        }
        if (sbn.packageName in NAV_APPS && isNavigation(sbn.notification)) {
            lastNav = null
            lastNavSig = ""
            main.post { sink?.invoke(mapOf("type" to "navEnd")) }
        }
    }

    // ------------------------------------------------------------ messages

    private fun onMessage(sbn: StatusBarNotification) {
        val pkg = sbn.packageName
        if (pkg == packageName) return
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return
        if (n.flags and Notification.FLAG_FOREGROUND_SERVICE != 0) return
        val extras = n.extras ?: return

        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        var text = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        if (text.isEmpty()) text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        // Messageries : le dernier message de la conversation
        @Suppress("DEPRECATION")
        val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        if (messages != null && messages.isNotEmpty()) {
            val last = messages.last() as? Bundle
            val t = last?.getCharSequence("text")?.toString()?.trim()
            if (!t.isNullOrEmpty()) text = t
        }
        if (title.isEmpty() && text.isEmpty()) return

        // Certaines apps republient la même notification plusieurs fois : on ignore les doublons.
        val sig = "$pkg|$title|$text"
        val now = System.currentTimeMillis()
        synchronized(recent) {
            recent.entries.removeIf { now - it.value > 30_000 }
            if (recent.containsKey(sig)) return
            recent[sig] = now
        }

        val event = mapOf<String, Any?>(
            "type" to "message", "package" to pkg, "app" to label(pkg), "title" to title, "text" to text,
            "icon" to appIcon(pkg), "iconSize" to APP_ICON,
        )
        main.post { sink?.invoke(event) }
    }

    private val APP_ICON = 24
    private val iconCache = HashMap<String, ByteArray?>()

    /** Icône de l'application en 24x24, RGBA (pour l'afficher en pixel art). */
    private fun appIcon(pkg: String): ByteArray? = synchronized(iconCache) {
        iconCache.getOrPut(pkg) {
            try {
                val d = packageManager.getApplicationIcon(pkg)
                val bmp = Bitmap.createBitmap(APP_ICON, APP_ICON, Bitmap.Config.ARGB_8888)
                val c = Canvas(bmp)
                d.setBounds(0, 0, APP_ICON, APP_ICON)
                d.draw(c)
                val px = IntArray(APP_ICON * APP_ICON)
                bmp.getPixels(px, 0, APP_ICON, 0, 0, APP_ICON, APP_ICON)
                bmp.recycle()
                val out = ByteArray(px.size * 4)
                for (i in px.indices) {
                    val p = px[i]
                    out[i * 4] = ((p shr 16) and 0xFF).toByte()
                    out[i * 4 + 1] = ((p shr 8) and 0xFF).toByte()
                    out[i * 4 + 2] = (p and 0xFF).toByte()
                    out[i * 4 + 3] = ((p ushr 24) and 0xFF).toByte()
                }
                out
            } catch (_: Throwable) {
                null
            }
        }
    }

    private fun label(pkg: String): String = try {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    } catch (e: Exception) {
        pkg
    }

    // ------------------------------------------------------------ guidage

    /** La notification de guidage est « en cours » (ongoing) ; les autres notifications Maps sont ignorées. */
    private fun isNavigation(n: Notification): Boolean =
        n.flags and Notification.FLAG_ONGOING_EVENT != 0 || n.category == Notification.CATEGORY_NAVIGATION

    private fun onNav(sbn: StatusBarNotification) {
        val n = sbn.notification
        if (!isNavigation(n)) return
        val e = n.extras ?: return
        fun cs(key: String) = e.getCharSequence(key)?.toString()?.trim().orEmpty()
        val title = cs(Notification.EXTRA_TITLE)
        val text = cs(Notification.EXTRA_TEXT)
        val big = cs(Notification.EXTRA_BIG_TEXT)
        val sub = cs(Notification.EXTRA_SUB_TEXT)
        val info = cs(Notification.EXTRA_INFO_TEXT)
        val summary = cs(Notification.EXTRA_SUMMARY_TEXT)
        if (title.isEmpty() && text.isEmpty()) return

        val icon = arrowPixels(n)
        val sig = listOf(title, text, big, sub, info, summary, icon?.contentHashCode()).joinToString("|")
        if (sig == lastNavSig) return
        lastNavSig = sig

        val event = mapOf<String, Any?>(
            "type" to "nav",
            "package" to sbn.packageName,
            "title" to title,
            "text" to text,
            "big" to big,
            "sub" to sub,
            "info" to info,
            "summary" to summary,
            "icon" to icon, // 48x48 octets 0..255 (intensité de la flèche), ou null
            "iconSize" to ICON,
        )
        lastNav = event
        main.post { sink?.invoke(event) }
    }

    private val ICON = 48

    /** Flèche de direction de Maps (grande icône) réduite en 48x48 niveaux de gris. */
    private fun arrowPixels(n: Notification): ByteArray? {
        val drawable: Drawable? = try {
            val icon: Icon? = n.getLargeIcon()
            icon?.loadDrawable(this)
        } catch (_: Throwable) {
            null
        }
        drawable ?: return null
        val bmp = Bitmap.createBitmap(ICON, ICON, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        drawable.setBounds(0, 0, ICON, ICON)
        drawable.draw(c)
        val px = IntArray(ICON * ICON)
        bmp.getPixels(px, 0, ICON, 0, 0, ICON, ICON)
        bmp.recycle()
        // Intensité = opacité × luminosité : la flèche (claire ou opaque) ressort,
        // le fond (transparent ou sombre) disparaît.
        var anyAlpha = false
        for (p in px) if ((p ushr 24) < 250) { anyAlpha = true; break }
        val out = ByteArray(ICON * ICON)
        for (i in px.indices) {
            val p = px[i]
            val a = p ushr 24
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = (r * 3 + g * 6 + b) / 10
            val v = if (anyAlpha) a * maxOf(lum, 128) / 255 else lum
            out[i] = v.coerceIn(0, 255).toByte()
        }
        return out
    }
}
