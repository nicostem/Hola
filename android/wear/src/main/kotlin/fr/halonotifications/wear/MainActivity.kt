package fr.halonotifications.wear

import android.app.Activity
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.window.OnBackInvokedDispatcher
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import org.json.JSONObject
import java.util.Locale
import kotlin.math.abs

/**
 * Télécommande des lunettes Halo, sur la montre. L'écran reprend le menu des lunettes
 * (pictos en cercle, mode sélectionné au centre).
 *
 *  - lunette rotative (ou couronne), ou glisser vers la gauche / la droite : suivant / précédent ;
 *  - toucher : ouvrir (= clic des lunettes) ; appui long = appui long ;
 *  - bouton « ↩ » en bas, glisser vers le bas ou touche Retour : retour (= triple clic).
 *
 * Tant que l'app est à l'écran, Hola coupe la navigation par la tête (« hello » / « bye »).
 */
class MainActivity : Activity(), MessageClient.OnMessageReceivedListener {

    companion object {
        const val PATH_CMD = "/hola/cmd"
        const val PATH_STATUS = "/hola/status"

        /** Valeur d'un cran de la lunette Galaxy (±1) ; une couronne en envoie des fractions. */
        const val STEP = 0.95f
        const val PING_MS = 60_000L
    }

    private val fr = Locale.getDefault().language == "fr"
    private fun t(f: String, e: String) = if (fr) f else e

    private val main = Handler(Looper.getMainLooper())
    private val messages by lazy { Wearable.getMessageClient(this) }
    private val pixel: Typeface by lazy {
        try {
            resources.getFont(R.font.pixelify)
        } catch (_: Exception) {
            Typeface.DEFAULT_BOLD
        }
    }

    private lateinit var view: HaloView
    private var phone: String? = null
    private var gotStatus = false
    private var acc = 0f
    private var lastRotary = 0L

    private val ping = object : Runnable {
        override fun run() {
            command("ping") // « je suis toujours là » : la tête reste coupée
            main.postDelayed(this, PING_MS)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        view = HaloView(this, pixel).apply {
            isFocusable = true
            isFocusableInTouchMode = true
            setOnGenericMotionListener { _, ev -> rotary(ev) }
        }
        setContentView(view)
        message("Hola", t("Connexion au téléphone…", "Connecting to the phone…"))

        // Touche Retour de la montre = retour dans les lunettes (la touche Accueil quitte l'app)
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { back() }
        }
    }

    @Deprecated("Wear OS 3 (avant Android 13)")
    @Suppress("DEPRECATION")
    override fun onBackPressed() = back()

    override fun onResume() {
        super.onResume()
        view.requestFocus() // la lunette rotative va à la vue qui a le focus
        messages.addListener(this)
        gotStatus = false
        command("hello")
        main.postDelayed(ping, PING_MS)
        main.postDelayed({
            if (!gotStatus) message(t("Ouvre Hola", "Open Hola"), t("sur le téléphone", "on the phone"))
        }, 3000)
    }

    override fun onPause() {
        command("bye") // la tête peut de nouveau naviguer
        messages.removeListener(this)
        main.removeCallbacksAndMessages(null)
        super.onPause()
    }

    private fun message(title: String, sub: String) = view.update(State("wait", title, sub))

    // ------------------------------------------------------------ gestes

    private fun step(d: Int, haptic: Boolean) {
        if (haptic) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        view.step(d) // affiché tout de suite, confirmé par le téléphone juste après
        command(if (d > 0) "next" else "prev")
    }

    private fun back() {
        view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        command("back")
    }

    override fun onGenericMotionEvent(event: MotionEvent): Boolean = rotary(event) || super.onGenericMotionEvent(event)

    private fun rotary(ev: MotionEvent): Boolean {
        if (ev.action != MotionEvent.ACTION_SCROLL || !ev.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)) return false
        if (ev.eventTime - lastRotary > 400) acc = 0f
        lastRotary = ev.eventTime
        // sens des aiguilles d'une montre = valeur négative = suivant (la lunette fait déjà « clic »)
        acc += -ev.getAxisValue(MotionEvent.AXIS_SCROLL)
        while (acc >= STEP) {
            step(1, haptic = false)
            acc -= STEP
        }
        while (acc <= -STEP) {
            step(-1, haptic = false)
            acc += STEP
        }
        return true
    }

    // « by lazy » : créé après le démarrage de l'écran (sinon plantage au lancement)
    private val gestures by lazy {
        GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDown(e: MotionEvent) = true

            override fun onSingleTapUp(e: MotionEvent): Boolean {
                if (view.isBack(e.x, e.y)) {
                    back()
                } else {
                    view.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
                    command("ok")
                }
                return true
            }

            override fun onLongPress(e: MotionEvent) {
                view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                command("long")
            }

            override fun onFling(e1: MotionEvent?, e2: MotionEvent, vx: Float, vy: Float): Boolean {
                val dx = e2.x - (e1?.x ?: e2.x)
                val dy = e2.y - (e1?.y ?: e2.y)
                val min = resources.displayMetrics.widthPixels * 0.12f
                when {
                    abs(dx) > min && abs(dx) > abs(dy) -> step(if (dx < 0) 1 else -1, haptic = true) // gauche = suivant
                    dy > min && dy > abs(dx) -> back() // vers le bas = retour
                    else -> return false
                }
                return true
            }
        })
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        gestures.onTouchEvent(ev)
        return true
    }

    // ------------------------------------------------------------ téléphone

    private fun command(cmd: String) {
        val p = phone
        if (p != null) {
            send(p, cmd)
            return
        }
        Wearable.getNodeClient(this).connectedNodes
            .addOnSuccessListener { nodes ->
                val n = nodes.firstOrNull { it.isNearby } ?: nodes.firstOrNull()
                if (n == null) {
                    if (cmd != "bye") message(t("Téléphone introuvable", "Phone not found"), t("Bluetooth activé ?", "Is Bluetooth on?"))
                } else {
                    phone = n.id
                    send(n.id, cmd)
                }
            }
    }

    private fun send(node: String, cmd: String) {
        messages.sendMessage(node, PATH_CMD, cmd.toByteArray(Charsets.UTF_8))
            .addOnFailureListener {
                phone = null
                if (cmd != "bye") message(t("Téléphone injoignable", "Phone unreachable"), "")
            }
    }

    override fun onMessageReceived(e: MessageEvent) {
        if (e.path != PATH_STATUS) return
        phone = e.sourceNodeId
        val s = parse(String(e.data, Charsets.UTF_8)) ?: return
        gotStatus = true
        runOnUiThread { view.update(s) }
    }

    private fun parse(json: String): State? = try {
        val o = JSONObject(json)
        val arr = o.optJSONArray("items")
        val items = buildList {
            if (arr != null) for (k in 0 until arr.length()) {
                val it = arr.getJSONObject(k)
                val rows = it.optJSONArray("i")
                add(Item(it.optString("t"), List(rows?.length() ?: 0) { r -> rows!!.getString(r) }, it.optInt("c", 0x87CEEB)))
            }
        }
        State(
            screen = o.optString("screen", "wait"),
            title = o.optString("title", "Hola"),
            sub = o.optString("sub"),
            pos = o.optString("pos"),
            hint = o.optString("hint"),
            back = o.optString("back"),
            items = items,
            index = o.optInt("index", 0),
        )
    } catch (_: Exception) {
        null
    }
}
