package fr.halonotifications

import android.app.Notification
import android.app.PendingIntent
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.provider.CalendarContract
import android.service.notification.StatusBarNotification
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.mlkit.vision.label.ImageLabeling
import com.google.mlkit.vision.label.defaults.ImageLabelerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode

/**
 * Le reste du téléphone utile aux lunettes, tout en local :
 * appels entrants, agenda, musique en cours, lecture de texte (photo).
 */
object PhoneExtras {

    // ------------------------------------------------------------------ appels

    private var answer: PendingIntent? = null
    private var decline: PendingIntent? = null
    private var hangUp: PendingIntent? = null
    @Volatile var callKey: String? = null

    /** Une notification d'appel (catégorie CALL) : renvoie l'événement à transmettre, ou null. */
    fun callEvent(sbn: StatusBarNotification, label: String): Map<String, Any?>? {
        val n = sbn.notification
        if (n.category != Notification.CATEGORY_CALL) return null
        val ex = n.extras ?: return null
        val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = ex.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        // Android 12+ (CallStyle) : type d'appel et intentions répondre / refuser / raccrocher
        val type = ex.getInt("android.callType", 0) // 1 entrant, 2 en cours, 3 filtrage
        @Suppress("DEPRECATION")
        fun pi(k: String) = ex.getParcelable<PendingIntent>(k)
        answer = pi("android.answerIntent")
        decline = pi("android.declineIntent")
        hangUp = pi("android.hangUpIntent")
        // sinon : les boutons de la notification (Répondre / Refuser / Raccrocher)
        n.actions?.forEach { a ->
            val t = a.title?.toString()?.lowercase().orEmpty()
            when {
                answer == null && (t.contains("répondre") || t.contains("repondre") || t.contains("answer") || t.contains("accept")) -> answer = a.actionIntent
                decline == null && (t.contains("refuser") || t.contains("decline") || t.contains("reject") || t.contains("ignorer")) -> decline = a.actionIntent
                hangUp == null && (t.contains("raccrocher") || t.contains("hang up") || t.contains("end call") || t.contains("terminer")) -> hangUp = a.actionIntent
            }
        }
        val ringing = when (type) {
            1, 3 -> true
            2 -> false
            else -> answer != null || n.fullScreenIntent != null
        }
        callKey = sbn.key
        return mapOf(
            "type" to "call", "state" to if (ringing) "ringing" else "ongoing",
            "name" to title, "text" to text, "app" to label,
            "canAnswer" to (answer != null), "canDecline" to (decline != null || hangUp != null),
        )
    }

    fun callAction(what: String): Boolean {
        val pi = when (what) {
            "answer" -> answer
            "decline" -> decline ?: hangUp
            else -> hangUp ?: decline
        } ?: return false
        return try {
            pi.send()
            true
        } catch (_: Throwable) {
            false
        }
    }

    // ------------------------------------------------------------------ agenda

    fun nextEvents(context: Context, hours: Int): List<Map<String, Any?>> {
        val now = System.currentTimeMillis()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, now - 6 * 3600_000L)
            ContentUris.appendId(it, now + hours * 3600_000L)
        }.build()
        val cols = arrayOf(
            CalendarContract.Instances.TITLE, CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
            CalendarContract.Instances.EVENT_LOCATION, CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.DESCRIPTION,
            CalendarContract.Instances.SELF_ATTENDEE_STATUS,
        )
        val out = ArrayList<Map<String, Any?>>()
        context.contentResolver.query(uri, cols, null, null, "${CalendarContract.Instances.BEGIN} ASC")?.use { c ->
            while (c.moveToNext() && out.size < 30) {
                val end = c.getLong(2)
                if (end < now) continue
                if (c.getInt(6) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue
                out.add(
                    mapOf(
                        "title" to (c.getString(0) ?: ""), "begin" to c.getLong(1), "end" to end,
                        "location" to (c.getString(3) ?: ""), "allDay" to (c.getInt(4) == 1),
                        "description" to (c.getString(5) ?: "").take(300),
                    )
                )
            }
        }
        return out
    }

    // ------------------------------------------------------------------ musique

    private fun controller(context: Context): MediaController? {
        val msm = context.getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
        val sessions = msm.getActiveSessions(ComponentName(context, PhoneNotifications::class.java))
        return sessions.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING } ?: sessions.firstOrNull()
    }

    private var artKey = ""
    private var artCache: ByteArray? = null

    fun mediaNow(context: Context): Map<String, Any?>? {
        val c = controller(context) ?: return null
        val md = c.metadata
        val st = c.playbackState
        val title = md?.getString(MediaMetadata.METADATA_KEY_TITLE) ?: md?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE) ?: ""
        val artist = md?.getString(MediaMetadata.METADATA_KEY_ARTIST) ?: md?.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST) ?: ""
        val album = md?.getString(MediaMetadata.METADATA_KEY_ALBUM) ?: ""
        val key = "${c.packageName}|$title|$artist"
        if (key != artKey) {
            artKey = key
            artCache = null
            val bmp = md?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) ?: md?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: md?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            if (bmp != null) artCache = rgba(Bitmap.createScaledBitmap(bmp, 64, 64, true))
        }
        var pos = st?.position ?: 0L
        if (st != null && st.state == PlaybackState.STATE_PLAYING && st.lastPositionUpdateTime > 0) {
            pos += ((android.os.SystemClock.elapsedRealtime() - st.lastPositionUpdateTime) * st.playbackSpeed).toLong()
        }
        val label = try {
            context.packageManager.getApplicationLabel(context.packageManager.getApplicationInfo(c.packageName, 0)).toString()
        } catch (_: Throwable) {
            c.packageName
        }
        return mapOf(
            "title" to title, "artist" to artist, "album" to album, "app" to label,
            "playing" to (st?.state == PlaybackState.STATE_PLAYING),
            "position" to pos, "duration" to (md?.getLong(MediaMetadata.METADATA_KEY_DURATION) ?: 0L),
            "art" to artCache,
        )
    }

    fun mediaControl(context: Context, action: String): Boolean {
        val c = controller(context) ?: return false
        val t = c.transportControls
        when (action) {
            "toggle" -> if (c.playbackState?.state == PlaybackState.STATE_PLAYING) t.pause() else t.play()
            "play" -> t.play()
            "pause" -> t.pause()
            "next" -> t.skipToNext()
            "previous" -> t.skipToPrevious()
            else -> return false
        }
        return true
    }

    private fun rgba(b: Bitmap): ByteArray {
        val w = b.width
        val h = b.height
        val px = IntArray(w * h)
        b.getPixels(px, 0, w, 0, 0, w, h)
        val out = ByteArray(px.size * 4)
        for (i in px.indices) {
            val p = px[i]
            out[i * 4] = ((p shr 16) and 0xFF).toByte()
            out[i * 4 + 1] = ((p shr 8) and 0xFF).toByte()
            out[i * 4 + 2] = (p and 0xFF).toByte()
            out[i * 4 + 3] = ((p ushr 24) and 0xFF).toByte()
        }
        return out
    }

    // ------------------------------------------------------------------ lecture de texte

    private val reader by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }

    /** Lit le texte d'une photo (alphabet latin), bloc par bloc, du haut vers le bas. */
    fun ocr(jpeg: ByteArray): String {
        val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size) ?: throw Exception("image illisible")
        val r = Tasks.await(reader.process(InputImage.fromBitmap(bmp, 0)))
        return r.textBlocks
            .sortedWith(compareBy({ it.boundingBox?.top ?: 0 }, { it.boundingBox?.left ?: 0 }))
            .joinToString("\n") { b -> b.lines.joinToString(" ") { it.text } }
    }

    // ------------------------------------------------------------------ « c'est quoi ? » et codes

    private val labeler by lazy { ImageLabeling.getClient(ImageLabelerOptions.Builder().setConfidenceThreshold(0.5f).build()) }

    /** Ce qu'il y a sur la photo (étiquettes en anglais, avec leur certitude). */
    fun labels(jpeg: ByteArray): List<Map<String, Any>> {
        val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size) ?: throw Exception("image illisible")
        val r = Tasks.await(labeler.process(InputImage.fromBitmap(bmp, 0)))
        return r.sortedByDescending { it.confidence }.take(6).map { mapOf("label" to it.text, "conf" to it.confidence.toDouble()) }
    }

    private val scanner by lazy { BarcodeScanning.getClient() }

    /** QR codes et codes-barres de la photo. */
    fun codes(jpeg: ByteArray): List<Map<String, Any?>> {
        val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size) ?: throw Exception("image illisible")
        val r = Tasks.await(scanner.process(InputImage.fromBitmap(bmp, 0)))
        return r.map { b ->
            mapOf(
                "raw" to (b.rawValue ?: ""),
                "type" to when (b.valueType) {
                    Barcode.TYPE_URL -> "url"
                    Barcode.TYPE_WIFI -> "wifi"
                    Barcode.TYPE_PHONE -> "phone"
                    Barcode.TYPE_EMAIL -> "email"
                    Barcode.TYPE_CONTACT_INFO -> "contact"
                    Barcode.TYPE_GEO -> "geo"
                    Barcode.TYPE_PRODUCT, Barcode.TYPE_ISBN -> "product"
                    else -> "text"
                },
                "url" to b.url?.url,
                "title" to (b.url?.title ?: b.contactInfo?.name?.formattedName),
                "ssid" to b.wifi?.ssid,
                "password" to b.wifi?.password,
            )
        }
    }
}
