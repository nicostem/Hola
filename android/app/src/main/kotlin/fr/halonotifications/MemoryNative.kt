package fr.halonotifications

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import org.tensorflow.lite.Interpreter
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyStore
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Mémoire de Hola, côté Android :
 *  - empreinte d'un visage (ML Kit pour trouver le visage et les yeux, MobileFaceNet pour
 *    l'empreinte de 192 nombres) ; la photo n'est jamais enregistrée ;
 *  - chiffrement de la mémoire (clé AES protégée par le Keystore du téléphone) ;
 *  - export / import protégés par un mot de passe, pour changer de téléphone.
 */
class MemoryNative(private val context: Context) {

    // ------------------------------------------------------------------ visages

    private val detector by lazy {
        FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE)
                .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
                .setMinFaceSize(0.08f)
                .build()
        )
    }

    private val interpreter by lazy {
        val bytes = context.assets.open("mobilefacenet.tflite").use { it.readBytes() }
        val buf = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buf.put(bytes)
        buf.rewind()
        Interpreter(buf, Interpreter.Options().setNumThreads(2))
    }

    /**
     * Cherche le plus grand visage de l'image. Renvoie null s'il n'y en a pas,
     * sinon : embedding (192 floats normalisés), vignette JPEG 96x96 (gardée en mémoire
     * vive seulement, pour nommer la personne), taille et rotation de la tête.
     */
    fun faceEmbed(jpeg: ByteArray): Map<String, Any>? {
        val bmp = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size) ?: throw Exception("image illisible")
        val faces = Tasks.await(detector.process(InputImage.fromBitmap(bmp, 0)))
        if (faces.isEmpty()) return mapOf("count" to 0)
        val face = faces.maxBy { it.boundingBox.width() * it.boundingBox.height() }
        val l = face.getLandmark(FaceLandmark.LEFT_EYE)?.position
        val r = face.getLandmark(FaceLandmark.RIGHT_EYE)?.position
        val box = face.boundingBox
        // yeux dans l'ordre de l'image (gauche puis droite) ; à défaut, estimation depuis le cadre
        var ax: Float; var ay: Float; var bx: Float; var by: Float
        if (l != null && r != null) {
            if (l.x <= r.x) { ax = l.x; ay = l.y; bx = r.x; by = r.y } else { ax = r.x; ay = r.y; bx = l.x; by = l.y }
        } else {
            ax = box.left + box.width() * 0.3f; bx = box.left + box.width() * 0.7f
            ay = box.top + box.height() * 0.38f; by = ay
        }
        val dx = bx - ax; val dy = by - ay
        val theta = atan2(dy, dx)
        val eyeDist = sqrt(dx * dx + dy * dy)
        val size = eyeDist * 2.5f
        val ecx = (ax + bx) / 2f; val ecy = (ay + by) / 2f
        val off = size * 0.15f
        val cx = ecx - off * sin(theta); val cy = ecy + off * cos(theta)

        val crop = aligned(bmp, cx, cy, size, theta, 112)
        val emb = embed(crop)
        val thumb = aligned(bmp, cx, cy, size * 1.25f, theta, 96)
        val out = ByteArrayOutputStream()
        thumb.compress(Bitmap.CompressFormat.JPEG, 85, out)
        return mapOf(
            "count" to faces.size,
            "embedding" to emb,
            "thumb" to out.toByteArray(),
            "eyeDist" to eyeDist.toDouble(),
            "yaw" to face.headEulerAngleY.toDouble(),
            "imageWidth" to bmp.width,
        )
    }

    private fun aligned(src: Bitmap, cx: Float, cy: Float, size: Float, theta: Float, out: Int): Bitmap {
        val dst = Bitmap.createBitmap(out, out, Bitmap.Config.ARGB_8888)
        val m = Matrix()
        m.postTranslate(-cx, -cy)
        m.postRotate((-theta * 180.0 / Math.PI).toFloat())
        m.postScale(out / size, out / size)
        m.postTranslate(out / 2f, out / 2f)
        Canvas(dst).drawBitmap(src, m, Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
        return dst
    }

    private fun embed(face: Bitmap): FloatArray {
        val n = 112
        val input = ByteBuffer.allocateDirect(4 * n * n * 3).order(ByteOrder.nativeOrder())
        val px = IntArray(n * n)
        face.getPixels(px, 0, n, 0, 0, n, n)
        for (p in px) {
            input.putFloat(((p shr 16) and 0xFF) / 127.5f - 1f)
            input.putFloat(((p shr 8) and 0xFF) / 127.5f - 1f)
            input.putFloat((p and 0xFF) / 127.5f - 1f)
        }
        input.rewind()
        val dim = interpreter.getOutputTensor(0).shape().last()
        val output = Array(1) { FloatArray(dim) }
        interpreter.run(input, output)
        val v = output[0]
        var norm = 0f
        for (x in v) norm += x * x
        norm = sqrt(norm).coerceAtLeast(1e-6f)
        for (i in v.indices) v[i] /= norm
        return v
    }

    // ------------------------------------------------------------------ chiffrement local

    private val file get() = File(context.filesDir, "memoire.bin")

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    /** Écrit la mémoire chiffrée (écriture atomique). */
    fun save(plain: ByteArray) {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key())
        val ct = c.doFinal(plain)
        val tmp = File(context.filesDir, "memoire.tmp")
        tmp.writeBytes(byteArrayOf(c.iv.size.toByte()) + c.iv + ct)
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        }
    }

    fun load(): ByteArray? {
        val f = file
        if (!f.exists()) return null
        val all = f.readBytes()
        val ivLen = all[0].toInt()
        val iv = all.copyOfRange(1, 1 + ivLen)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        return c.doFinal(all, 1 + ivLen, all.size - 1 - ivLen)
    }

    fun size(): Long = if (file.exists()) file.length() else 0L

    // ------------------------------------------------------------------ export / import

    private fun passKey(password: String, salt: ByteArray): SecretKey {
        val f = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
        val k = f.generateSecret(PBEKeySpec(password.toCharArray(), salt, ITERATIONS, 256)).encoded
        return SecretKeySpec(k, "AES")
    }

    /** Fichier d'export : HOLAMEM1 | sel (16) | iv (12) | données chiffrées (AES-GCM, clé tirée du mot de passe). */
    fun export(plain: ByteArray, password: String): String {
        val rnd = SecureRandom()
        val salt = ByteArray(16).also { rnd.nextBytes(it) }
        val iv = ByteArray(12).also { rnd.nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, passKey(password, salt), GCMParameterSpec(128, iv))
        val data = MAGIC + salt + iv + c.doFinal(plain)
        val name = "Hola-memoire-${SimpleDateFormat("yyyy-MM-dd_HHmm", Locale.FRANCE).format(Date())}.holamem"
        if (Build.VERSION.SDK_INT >= 29) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Hola")
            }
            val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw Exception("Téléchargements inaccessibles")
            context.contentResolver.openOutputStream(uri)?.use { it.write(data) } ?: throw Exception("écriture impossible")
            return "Téléchargements/Hola/$name"
        }
        val dir = File(context.getExternalFilesDir(null), "Hola").apply { mkdirs() }
        File(dir, name).writeBytes(data)
        return File(dir, name).absolutePath
    }

    /** Déchiffre un fichier d'export ; null si le mot de passe est faux. */
    fun unlock(data: ByteArray, password: String): ByteArray? {
        if (data.size < MAGIC.size + 28 || !data.copyOfRange(0, MAGIC.size).contentEquals(MAGIC)) {
            throw Exception("ce n'est pas un fichier de mémoire Hola")
        }
        var i = MAGIC.size
        val salt = data.copyOfRange(i, i + 16); i += 16
        val iv = data.copyOfRange(i, i + 12); i += 12
        return try {
            val c = Cipher.getInstance("AES/GCM/NoPadding")
            c.init(Cipher.DECRYPT_MODE, passKey(password, salt), GCMParameterSpec(128, iv))
            c.doFinal(data, i, data.size - i)
        } catch (e: javax.crypto.AEADBadTagException) {
            null
        }
    }

    companion object {
        private const val ALIAS = "hola_memoire"
        private const val ITERATIONS = 120_000
        private val MAGIC = "HOLAMEM1".toByteArray()
    }
}
