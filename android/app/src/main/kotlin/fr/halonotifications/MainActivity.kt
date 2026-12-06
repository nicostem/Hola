package fr.halonotifications

import android.Manifest
import android.content.ComponentName
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.plugin.common.EventChannel
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import java.io.BufferedInputStream
import java.io.FileInputStream
import java.io.FileOutputStream
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.languageid.LanguageIdentificationOptions
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.UUID

/**
 * Pont vers Android (un seul canal « fr.halonotifications/native ») :
 *  - notifications du téléphone et guidage Google Maps (EventChannel « events ») ;
 *  - enregistrement des photos des lunettes dans la galerie ;
 *  - synthèse vocale (voix française de France), écrite dans un fichier WAV
 *    que Flutter envoie ensuite aux haut-parleurs des lunettes ;
 *  - traduction allemand -> français hors ligne (Google ML Kit) ;
 *  - Gemini Nano, l'IA intégrée au téléphone (ML Kit GenAI Prompt API).
 */
private const val REQ_IMPORT = 4242

class MainActivity : FlutterActivity() {
    private val channelName = "fr.halonotifications/native"
    private var tts: TextToSpeech? = null
    private var ready = false
    private val pendingInit = mutableListOf<MethodChannel.Result>()
    private val pendingSynth = mutableMapOf<String, Pair<File, MethodChannel.Result>>()
    private val main = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val memory by lazy { MemoryNative(this) }
    private var pendingImport: MethodChannel.Result? = null
    private val nano: GenerativeModel by lazy { Generation.getClient() }
    private val languageId by lazy {
        LanguageIdentification.getClient(
            LanguageIdentificationOptions.Builder().setConfidenceThreshold(0.1f).build()
        )
    }
    /** Un traducteur ML Kit par paire de langues (ex. « de|fr »), créé à la demande. */
    private val translators = HashMap<String, Translator>()

    private fun translator(src: String, tgt: String): Translator {
        val key = "$src|$tgt"
        return translators.getOrPut(key) {
            val s = TranslateLanguage.fromLanguageTag(src) ?: throw IllegalArgumentException("langue non prise en charge : $src")
            val t = TranslateLanguage.fromLanguageTag(tgt) ?: throw IllegalArgumentException("langue non prise en charge : $tgt")
            Translation.getClient(TranslatorOptions.Builder().setSourceLanguage(s).setTargetLanguage(t).build())
        }
    }

    /** Langue de la voix (celle de l'utilisateur : fr ou en). */
    private var voiceLang = "fr"
    private fun voiceLocale(): Locale = if (voiceLang == "en") Locale.UK else Locale.FRANCE

    private val crashFile by lazy { File(filesDir, "dernier_plantage.txt") }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Si l'app plante, la cause est gardée et affichée au lancement suivant.
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            try {
                crashFile.writeText("${java.util.Date()}\n${android.util.Log.getStackTraceString(e)}")
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(t, e)
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.halonotifications/events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    PhoneNotifications.sink = { events.success(it) }
                }

                override fun onCancel(arguments: Any?) {
                    PhoneNotifications.sink = null
                }
            })
        // Montre (Wear OS) : télécommande du menu des lunettes
        WatchBridge.start(this)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.halonotifications/watch")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    WatchBridge.sink = { events.success(it) }
                }

                override fun onCancel(arguments: Any?) {
                    WatchBridge.sink = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.halonotifications/heading")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var listener: android.hardware.SensorEventListener? = null
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val sm = getSystemService(android.hardware.SensorManager::class.java)
                    val sensor = sm?.getDefaultSensor(android.hardware.Sensor.TYPE_ROTATION_VECTOR)
                    if (sensor == null) {
                        events.error("sensor", "pas de boussole", null)
                        return
                    }
                    var last = -1000.0
                    val l = object : android.hardware.SensorEventListener {
                        override fun onSensorChanged(e: android.hardware.SensorEvent) {
                            val r = FloatArray(9)
                            android.hardware.SensorManager.getRotationMatrixFromVector(r, e.values)
                            val o = FloatArray(3)
                            android.hardware.SensorManager.getOrientation(r, o)
                            val deg = (Math.toDegrees(o[0].toDouble()) + 360.0) % 360.0
                            var d = Math.abs(deg - last)
                            if (d > 180) d = 360 - d
                            if (d >= 2) {
                                last = deg
                                events.success(deg)
                            }
                        }
                        override fun onAccuracyChanged(s: android.hardware.Sensor?, a: Int) {}
                    }
                    listener = l
                    sm.registerListener(l, sensor, android.hardware.SensorManager.SENSOR_DELAY_UI)
                }

                override fun onCancel(arguments: Any?) {
                    listener?.let { getSystemService(android.hardware.SensorManager::class.java)?.unregisterListener(it) }
                    listener = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.halonotifications/phonemic")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    PhoneMic.start { events.success(it) }
                }

                override fun onCancel(arguments: Any?) {
                    PhoneMic.stop()
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "fr.halonotifications/location")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    startLocation(events)
                }

                override fun onCancel(arguments: Any?) {
                    stopLocation()
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "lastCrash" -> {
                    val txt = try {
                        if (crashFile.exists()) crashFile.readText().also { crashFile.delete() } else ""
                    } catch (_: Throwable) {
                        ""
                    }
                    result.success(txt)
                }
                "accessGranted" -> result.success(accessGranted())
                "openAccessSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(true)
                }
                "openAppDetails" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(true)
                }
                "apps" -> result.success(launcherApps())
                "navState" -> result.success(PhoneNotifications.lastNav)
                "locationGranted" -> result.success(locationGranted())
                "askLocation" -> {
                    if (!locationGranted()) {
                        requestPermissions(
                            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 42
                        )
                    }
                    result.success(locationGranted())
                }
                "openMaps" -> {
                    try {
                        val i = packageManager.getLaunchIntentForPackage("com.google.android.apps.maps")
                        if (i != null) startActivity(i)
                        result.success(i != null)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                "updateWidget" -> {
                    HolaWidget.save(this, call.argument<String>("title") ?: "Hola", call.argument<String>("line") ?: "")
                    result.success(true)
                }
                "watchStatus" -> {
                    WatchBridge.status(call.arguments as? String ?: "")
                    result.success(true)
                }
                "phoneBattery" -> {
                    val bm = getSystemService(android.os.BatteryManager::class.java)
                    result.success(bm?.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY) ?: -1)
                }
                "lastLocation" -> {
                    if (!locationGranted()) {
                        result.success(null)
                    } else {
                        val lm = getSystemService(LocationManager::class.java)
                        var best: Location? = null
                        try {
                            for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER)) {
                                val l = lm?.getLastKnownLocation(p) ?: continue
                                if (best == null || l.time > best!!.time) best = l
                            }
                        } catch (_: SecurityException) {
                        }
                        result.success(best?.let { locationMap(it) + mapOf("time" to it.time) })
                    }
                }
                "micService" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    val i = Intent(this, MicService::class.java)
                    try {
                        if (on) {
                            if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        } else {
                            stopService(i)
                        }
                        result.success(true)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                "callAction" -> result.success(PhoneExtras.callAction(call.argument<String>("action") ?: "decline"))
                "askPermission" -> {
                    val name = call.argument<String>("name") ?: ""
                    val perm = when (name) {
                        "calendar" -> Manifest.permission.READ_CALENDAR
                        "mic" -> Manifest.permission.RECORD_AUDIO
                        else -> null
                    }
                    if (perm == null) {
                        result.success(false)
                    } else {
                        val ok = checkSelfPermission(perm) == android.content.pm.PackageManager.PERMISSION_GRANTED
                        if (!ok) requestPermissions(arrayOf(perm), 43)
                        result.success(ok)
                    }
                }
                "hasPermission" -> {
                    val perm = when (call.argument<String>("name")) {
                        "calendar" -> Manifest.permission.READ_CALENDAR
                        "mic" -> Manifest.permission.RECORD_AUDIO
                        else -> null
                    }
                    result.success(perm != null && checkSelfPermission(perm) == android.content.pm.PackageManager.PERMISSION_GRANTED)
                }
                "nextEvents" -> scope.launch {
                    try {
                        val hours = call.argument<Int>("hours") ?: 48
                        result.success(withContext(Dispatchers.IO) { PhoneExtras.nextEvents(this@MainActivity, hours) })
                    } catch (e: SecurityException) {
                        result.error("perm", "calendar", null)
                    } catch (e: Throwable) {
                        result.error("cal", e.message ?: e.toString(), null)
                    }
                }
                "mediaNow" -> scope.launch {
                    try {
                        result.success(withContext(Dispatchers.Default) { PhoneExtras.mediaNow(this@MainActivity) })
                    } catch (e: SecurityException) {
                        result.error("perm", "notifications", null)
                    } catch (e: Throwable) {
                        result.error("media", e.message ?: e.toString(), null)
                    }
                }
                "mediaControl" -> {
                    try {
                        result.success(PhoneExtras.mediaControl(this, call.argument<String>("action") ?: "toggle"))
                    } catch (e: Throwable) {
                        result.error("media", e.message ?: e.toString(), null)
                    }
                }
                "labels" -> scope.launch {
                    try {
                        val jpeg = call.argument<ByteArray>("jpeg") ?: throw Exception("pas d'image")
                        result.success(withContext(Dispatchers.Default) { PhoneExtras.labels(jpeg) })
                    } catch (e: Throwable) {
                        result.error("labels", e.message ?: e.toString(), null)
                    }
                }
                "codes" -> scope.launch {
                    try {
                        val jpeg = call.argument<ByteArray>("jpeg") ?: throw Exception("pas d'image")
                        result.success(withContext(Dispatchers.Default) { PhoneExtras.codes(jpeg) })
                    } catch (e: Throwable) {
                        result.error("codes", e.message ?: e.toString(), null)
                    }
                }
                "filesDir" -> result.success(filesDir.absolutePath)
                "ocr" -> scope.launch {
                    try {
                        val jpeg = call.argument<ByteArray>("jpeg") ?: throw Exception("pas d'image")
                        result.success(withContext(Dispatchers.Default) { PhoneExtras.ocr(jpeg) })
                    } catch (e: Throwable) {
                        result.error("ocr", e.message ?: e.toString(), null)
                    }
                }
                "playPcm" -> scope.launch {
                    try {
                        val pcm = call.argument<ByteArray>("pcm") ?: throw Exception("pas de son")
                        val rate = call.argument<Int>("rate") ?: 16000
                        withContext(Dispatchers.IO) {
                            val track = android.media.AudioTrack.Builder()
                                .setAudioAttributes(
                                    android.media.AudioAttributes.Builder()
                                        .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                                        .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                                        .build()
                                )
                                .setAudioFormat(
                                    android.media.AudioFormat.Builder()
                                        .setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT)
                                        .setSampleRate(rate)
                                        .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_MONO)
                                        .build()
                                )
                                .setTransferMode(android.media.AudioTrack.MODE_STATIC)
                                .setBufferSizeInBytes(pcm.size)
                                .build()
                            track.write(pcm, 0, pcm.size)
                            track.play()
                            Thread.sleep(pcm.size * 1000L / (rate * 2) + 200)
                            track.release()
                        }
                        result.success(true)
                    } catch (e: Throwable) {
                        result.error("pcm", e.message ?: e.toString(), null)
                    }
                }
                "faceEmbed" -> scope.launch {
                    try {
                        val jpeg = call.argument<ByteArray>("jpeg") ?: throw Exception("pas d'image")
                        result.success(withContext(Dispatchers.Default) { memory.faceEmbed(jpeg) })
                    } catch (e: Throwable) {
                        result.error("face", e.message ?: e.toString(), null)
                    }
                }
                "memSave" -> scope.launch {
                    try {
                        val data = call.argument<ByteArray>("data") ?: throw Exception("rien à écrire")
                        withContext(Dispatchers.IO) { memory.save(data) }
                        result.success(memory.size())
                    } catch (e: Throwable) {
                        result.error("mem", e.message ?: e.toString(), null)
                    }
                }
                "memLoad" -> scope.launch {
                    try {
                        result.success(withContext(Dispatchers.IO) { memory.load() })
                    } catch (e: Throwable) {
                        result.error("mem", e.message ?: e.toString(), null)
                    }
                }
                "memExport" -> scope.launch {
                    try {
                        val data = call.argument<ByteArray>("data") ?: throw Exception("rien à exporter")
                        val pw = call.argument<String>("password") ?: ""
                        result.success(withContext(Dispatchers.IO) { memory.export(data, pw) })
                    } catch (e: Throwable) {
                        result.error("mem", e.message ?: e.toString(), null)
                    }
                }
                "memUnlock" -> scope.launch {
                    try {
                        val data = call.argument<ByteArray>("data") ?: throw Exception("fichier vide")
                        val pw = call.argument<String>("password") ?: ""
                        result.success(withContext(Dispatchers.Default) { memory.unlock(data, pw) })
                    } catch (e: Throwable) {
                        result.error("mem", e.message ?: e.toString(), null)
                    }
                }
                "memPickFile" -> {
                    pendingImport?.success(null)
                    pendingImport = result
                    val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    try {
                        startActivityForResult(i, REQ_IMPORT)
                    } catch (e: Throwable) {
                        pendingImport = null
                        result.error("mem", e.message ?: e.toString(), null)
                    }
                }
                "savePhoto" -> {
                    val bytes = call.argument<ByteArray>("jpeg")
                    if (bytes == null) {
                        result.error("photo", "pas d'image", null)
                    } else {
                        scope.launch {
                            try {
                                val uri = withContext(Dispatchers.IO) { savePhoto(bytes) }
                                result.success(uri)
                            } catch (e: Throwable) {
                                result.error("photo", e.message ?: e.toString(), null)
                            }
                        }
                    }
                }
                "init" -> init(result)
                "voices" -> {
                    voiceLang = call.argument<String>("lang") ?: voiceLang
                    result.success(voicesFor(voiceLang))
                }
                "synthesize" -> {
                    val text = call.argument<String>("text") ?: ""
                    val voice = call.argument<String>("voice")
                    val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                    voiceLang = call.argument<String>("lang") ?: voiceLang
                    synthesize(text, voice, rate, result)
                }
                "translatePrepare" -> {
                    // télécharge les modèles de la paire de langues (~30 Mo par langue) une seule fois
                    try {
                        translator(call.argument<String>("src") ?: "de", call.argument<String>("tgt") ?: "fr")
                            .downloadModelIfNeeded(DownloadConditions.Builder().build())
                            .addOnSuccessListener { result.success(true) }
                            .addOnFailureListener { e -> result.error("translate", e.message ?: e.toString(), null) }
                    } catch (e: Throwable) {
                        result.error("translate", e.message ?: e.toString(), null)
                    }
                }
                "nanoStatus" -> scope.launch {
                    try {
                        val st = nano.checkStatus()
                        result.success(
                            when (st) {
                                FeatureStatus.AVAILABLE -> "available"
                                FeatureStatus.DOWNLOADABLE -> "downloadable"
                                FeatureStatus.DOWNLOADING -> "downloading"
                                else -> "unavailable"
                            }
                        )
                    } catch (e: Throwable) {
                        result.success("error: ${e.message ?: e}")
                    }
                }
                "nanoDownload" -> scope.launch {
                    var answered = false
                    try {
                        nano.download().collect { s ->
                            if (!answered && s is DownloadStatus.DownloadCompleted) {
                                answered = true
                                result.success(true)
                            } else if (!answered && s is DownloadStatus.DownloadFailed) {
                                answered = true
                                result.error("nano", "téléchargement de Gemini Nano échoué : $s", null)
                            }
                        }
                        if (!answered) result.success(true)
                    } catch (e: Throwable) {
                        if (!answered) result.error("nano", e.message ?: e.toString(), null)
                    }
                }
                "nanoWarmup" -> scope.launch {
                    try {
                        nano.warmup()
                    } catch (_: Throwable) {
                    }
                    result.success(true)
                }
                "nanoGenerate" -> {
                    val prompt = call.argument<String>("prompt") ?: ""
                    val temp = (call.argument<Double>("temperature") ?: 0.2).toFloat()
                    val maxTokens = call.argument<Int>("maxTokens") ?: 200
                    scope.launch {
                        try {
                            val response = nano.generateContent(
                                generateContentRequest(TextPart(prompt)) {
                                    temperature = temp
                                    topK = 16
                                    candidateCount = 1
                                    maxOutputTokens = maxTokens
                                }
                            )
                            result.success(response.candidates.firstOrNull()?.text ?: "")
                        } catch (e: Throwable) {
                            result.error("nano", e.message ?: e.toString(), null)
                        }
                    }
                }
                "detectLanguage" -> {
                    val text = call.argument<String>("text") ?: ""
                    languageId.identifyPossibleLanguages(text)
                        .addOnSuccessListener { langs ->
                            result.success(langs.map { mapOf("lang" to it.languageTag, "conf" to it.confidence.toDouble()) })
                        }
                        .addOnFailureListener { e -> result.error("langid", e.message ?: e.toString(), null) }
                }
                "extractTarBz2" -> {
                    val archive = call.argument<String>("archive") ?: ""
                    val dest = call.argument<String>("dest") ?: ""
                    scope.launch {
                        try {
                            withContext(Dispatchers.IO) { extractTarBz2(File(archive), File(dest)) }
                            result.success(dest)
                        } catch (e: Throwable) {
                            result.error("extract", e.message ?: e.toString(), null)
                        }
                    }
                }
                "translate" -> {
                    val text = call.argument<String>("text") ?: ""
                    try {
                        translator(call.argument<String>("src") ?: "de", call.argument<String>("tgt") ?: "fr")
                            .translate(text)
                            .addOnSuccessListener { out -> result.success(out) }
                            .addOnFailureListener { e -> result.error("translate", e.message ?: e.toString(), null) }
                    } catch (e: Throwable) {
                        result.error("translate", e.message ?: e.toString(), null)
                    }
                }
                "openUrl" -> {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url") ?: "")))
                        result.success(true)
                    } catch (e: Throwable) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // ------------------------------------------------------------ position (mini-carte du GPS)

    private var locationListener: LocationListener? = null

    private fun locationGranted() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun locationMap(l: Location): Map<String, Any?> = mapOf(
        "lat" to l.latitude,
        "lon" to l.longitude,
        "bearing" to if (l.hasBearing()) l.bearing.toDouble() else null,
        "speed" to if (l.hasSpeed()) l.speed.toDouble() else null,
        "accuracy" to if (l.hasAccuracy()) l.accuracy.toDouble() else null,
    )

    private fun startLocation(events: EventChannel.EventSink) {
        stopLocation()
        if (!locationGranted()) {
            events.error("permission", "position non autorisée", null)
            return
        }
        val lm = getSystemService(LocationManager::class.java) ?: return
        val listener = LocationListener { l -> events.success(locationMap(l)) }
        locationListener = listener
        try {
            for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
                if (lm.isProviderEnabled(p)) {
                    lm.getLastKnownLocation(p)?.let { events.success(locationMap(it)) }
                    lm.requestLocationUpdates(p, 1000L, 3f, listener, Looper.getMainLooper())
                }
            }
        } catch (e: SecurityException) {
            events.error("permission", e.message, null)
        }
    }

    private fun stopLocation() {
        val l = locationListener ?: return
        try {
            getSystemService(LocationManager::class.java)?.removeUpdates(l)
        } catch (_: Throwable) {
        }
        locationListener = null
    }

    private fun accessGranted(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        val me = ComponentName(this, PhoneNotifications::class.java)
        return flat.split(":").any { ComponentName.unflattenFromString(it) == me }
    }

    private fun launcherApps(): List<Map<String, String>> {
        val pm = packageManager
        val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(query, 0)
            .map { it.activityInfo.packageName to it.loadLabel(pm).toString() }
            .filter { it.first != packageName }
            .distinctBy { it.first }
            .sortedBy { it.second.lowercase() }
            .map { mapOf("package" to it.first, "label" to it.second) }
    }

    /** Enregistre la photo dans la galerie (Images/Hola). */
    private fun savePhoto(jpeg: ByteArray): String {
        val name = "Hola_${java.text.SimpleDateFormat("yyyyMMdd_HHmmss", Locale.FRANCE).format(java.util.Date())}.jpg"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
            if (Build.VERSION.SDK_INT >= 29) {
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Hola")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw Exception("galerie inaccessible")
        contentResolver.openOutputStream(uri)?.use { it.write(jpeg) } ?: throw Exception("écriture impossible")
        if (Build.VERSION.SDK_INT >= 29) {
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
        }
        return uri.toString()
    }

    /** Décompresse une archive .tar.bz2 en flux (faible mémoire). */
    private fun extractTarBz2(archive: File, dest: File) {
        dest.mkdirs()
        val root = dest.canonicalPath + File.separator
        TarArchiveInputStream(BZip2CompressorInputStream(BufferedInputStream(FileInputStream(archive), 1 shl 16))).use { tar ->
            val buf = ByteArray(1 shl 16)
            while (true) {
                val entry = tar.nextEntry ?: break
                val out = File(dest, entry.name)
                if (!out.canonicalPath.startsWith(root)) continue // sécurité : pas de sortie du dossier
                if (entry.isDirectory) {
                    out.mkdirs()
                } else {
                    out.parentFile?.mkdirs()
                    FileOutputStream(out).use { o ->
                        while (true) {
                            val n = tar.read(buf)
                            if (n < 0) break
                            o.write(buf, 0, n)
                        }
                    }
                }
            }
        }
    }

    private fun init(result: MethodChannel.Result) {
        if (ready) {
            result.success(true)
            return
        }
        pendingInit.add(result)
        if (tts != null) return
        tts = TextToSpeech(this) { status ->
            main.post {
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    tts?.language = voiceLocale()
                    tts?.setOnUtteranceProgressListener(listener)
                }
                pendingInit.forEach { it.success(ready) }
                pendingInit.clear()
            }
        }
    }

    /** Voix de la langue de l'utilisateur (français de France, ou anglais). */
    private fun voicesFor(lang: String): List<Map<String, Any>> {
        val voices: Set<Voice> = tts?.voices ?: emptySet()
        return voices
            .filter {
                it.locale.language == lang &&
                    (lang != "fr" || it.locale.country == "FR" || it.locale.country.isEmpty())
            }
            .sortedWith(compareBy({ it.isNetworkConnectionRequired }, { -it.quality }))
            .map {
                mapOf(
                    "name" to it.name,
                    "locale" to it.locale.toLanguageTag(),
                    "network" to it.isNetworkConnectionRequired,
                    "quality" to it.quality,
                )
            }
    }

    private fun synthesize(text: String, voiceName: String?, rate: Float, result: MethodChannel.Result) {
        val engine = tts
        if (!ready || engine == null) {
            result.error("tts", "Synthèse vocale non initialisée", null)
            return
        }
        engine.language = voiceLocale()
        if (!voiceName.isNullOrEmpty()) {
            engine.voices?.firstOrNull { it.name == voiceName }?.let { engine.voice = it }
        }
        engine.setSpeechRate(rate)
        val id = UUID.randomUUID().toString()
        val file = File(cacheDir, "tts_$id.wav")
        pendingSynth[id] = Pair(file, result)
        val code = engine.synthesizeToFile(text, Bundle(), file, id)
        if (code != TextToSpeech.SUCCESS) {
            pendingSynth.remove(id)
            result.error("tts", "synthesizeToFile a échoué ($code)", null)
        }
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}

        override fun onDone(utteranceId: String?) {
            main.post {
                val entry = pendingSynth.remove(utteranceId) ?: return@post
                entry.second.success(entry.first.absolutePath)
            }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            main.post {
                val entry = pendingSynth.remove(utteranceId) ?: return@post
                entry.second.error("tts", "Erreur de synthèse vocale", null)
            }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            main.post {
                val entry = pendingSynth.remove(utteranceId) ?: return@post
                entry.second.error("tts", "Erreur de synthèse vocale ($errorCode)", null)
            }
        }
    }

    @Deprecated("API Android historique, suffisante ici")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_IMPORT) return
        val r = pendingImport ?: return
        pendingImport = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            r.success(null)
            return
        }
        scope.launch {
            try {
                val bytes = withContext(Dispatchers.IO) {
                    contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw Exception("lecture impossible")
                }
                r.success(bytes)
            } catch (e: Throwable) {
                r.error("mem", e.message ?: e.toString(), null)
            }
        }
    }

    override fun onDestroy() {
        stopLocation()
        PhoneNotifications.sink = null
        scope.cancel()
        translators.values.forEach { it.close() }
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
