package fr.halonotifications

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper

/**
 * Micro du téléphone, à la place de celui des lunettes : PCM 16 bits, 16 kHz, mono,
 * envoyé à Flutter par paquets de 100 ms. Rien n'est enregistré.
 */
object PhoneMic {
    private var thread: Thread? = null
    @Volatile private var running = false
    private val main = Handler(Looper.getMainLooper())

    @SuppressLint("MissingPermission")
    fun start(sink: (ByteArray) -> Unit) {
        stop()
        running = true
        thread = Thread {
            val rate = 16000
            val min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            val rec = try {
                AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, maxOf(min, 3200 * 4))
            } catch (_: Throwable) {
                null
            }
            if (rec == null || rec.state != AudioRecord.STATE_INITIALIZED) {
                running = false
                return@Thread
            }
            rec.startRecording()
            val buf = ByteArray(3200)
            try {
                while (running) {
                    val n = rec.read(buf, 0, buf.size)
                    if (n > 0) {
                        val chunk = buf.copyOf(n)
                        main.post { if (running) sink(chunk) }
                    }
                }
            } finally {
                try { rec.stop() } catch (_: Throwable) {}
                rec.release()
            }
        }.apply { name = "hola-mic"; start() }
    }

    fun stop() {
        running = false
        thread?.join(500)
        thread = null
    }
}

/** Service au premier plan : garde l'accès au micro quand l'écran du téléphone s'éteint. */
class MicService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("mic", "Micro", NotificationManager.IMPORTANCE_MIN))
        }
        val n = (if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "mic") else @Suppress("DEPRECATION") Notification.Builder(this))
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Hola")
            .setContentText("Micro du téléphone prêt pour les lunettes")
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                startForeground(7, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } else {
                startForeground(7, n)
            }
        } catch (_: Throwable) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        PhoneMic.stop()
        super.onDestroy()
    }
}
