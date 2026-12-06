package fr.halonotifications.wear

import android.app.Activity
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.GestureDetector
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedDispatcher
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import java.util.Locale
import kotlin.math.abs

/**
 * Télécommande des lunettes Halo, sur la montre.
 *
 *  - lunette rotative (ou couronne) : mode précédent / suivant ;
 *  - toucher le centre : ouvrir (= clic des lunettes) ; appui long = appui long ;
 *  - ▲ / ▼ à l'écran : comme la lunette ;
 *  - touche Retour ou glisser vers la droite : retour (= triple clic).
 *
 * Les commandes partent vers Hola sur le téléphone, qui les transmet aux
 * lunettes. Le téléphone renvoie le nom du mode sélectionné, affiché au centre.
 */
class MainActivity : Activity(), MessageClient.OnMessageReceivedListener {

    companion object {
        const val PATH_CMD = "/hola/cmd"
        const val PATH_STATUS = "/hola/status"

        /** Valeur d'un cran de la lunette Galaxy (±1) ; une couronne en envoie des fractions. */
        const val STEP = 0.95f
        const val GOLD = 0xFFFFC94A.toInt()
        const val GREY = 0xFF9A9A9A.toInt()
        const val DIM = 0xFF5A5A5A.toInt()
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

    private lateinit var root: LinearLayout
    private lateinit var title: TextView
    private lateinit var sub: TextView

    private var phone: String? = null
    private var gotStatus = false
    private var acc = 0f
    private var lastRotary = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val w = resources.displayMetrics.widthPixels
        val side = (w * 0.16f).toInt()

        title = TextView(this).apply {
            typeface = pixel
            textSize = 19f
            setTextColor(GOLD)
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
        }
        sub = TextView(this).apply {
            textSize = 12f
            setTextColor(GREY)
            gravity = Gravity.CENTER
            maxLines = 2
            setPadding(0, (w * 0.02f).toInt(), 0, 0)
        }
        val center = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(side, 0, side, 0)
            addView(title)
            addView(sub)
            setOnClickListener { command("ok", it) }
            setOnLongClickListener { command("long", it); true }
        }
        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(0xFF000000.toInt())
            isFocusable = true
            isFocusableInTouchMode = true
            addView(arrow("▲") { command("prev", it) }, LinearLayout.LayoutParams(-1, 0, 1f))
            addView(center, LinearLayout.LayoutParams(-1, 0, 2f))
            addView(arrow("▼") { command("next", it) }, LinearLayout.LayoutParams(-1, 0, 1f))
            setOnGenericMotionListener { _, ev -> rotary(ev) }
        }
        setContentView(root)
        show("Hola", t("Connexion au téléphone…", "Connecting to the phone…"))

        // Touche Retour de la montre = retour dans les lunettes (la touche Accueil quitte l'app)
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
                command("back", root)
            }
        }
    }

    @Deprecated("Wear OS 3 (avant Android 13)")
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        command("back", root)
    }

    private fun arrow(label: String, onTap: (View) -> Unit) = TextView(this).apply {
        text = label
        textSize = 18f
        setTextColor(DIM)
        gravity = Gravity.CENTER
        setOnClickListener(onTap)
    }

    override fun onResume() {
        super.onResume()
        root.requestFocus() // la lunette rotative va à la vue qui a le focus
        messages.addListener(this)
        gotStatus = false
        command("hello", null)
        main.postDelayed({
            if (!gotStatus) show(t("Ouvre Hola", "Open Hola"), t("sur le téléphone", "on the phone"))
        }, 3000)
    }

    override fun onPause() {
        messages.removeListener(this)
        main.removeCallbacksAndMessages(null)
        super.onPause()
    }

    // ------------------------------------------------------------ lunette rotative

    override fun onGenericMotionEvent(event: MotionEvent): Boolean = rotary(event) || super.onGenericMotionEvent(event)

    private fun rotary(ev: MotionEvent): Boolean {
        if (ev.action != MotionEvent.ACTION_SCROLL || !ev.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)) return false
        if (ev.eventTime - lastRotary > 400) acc = 0f
        lastRotary = ev.eventTime
        // sens des aiguilles d'une montre = valeur négative = vers le bas du menu
        acc += -ev.getAxisValue(MotionEvent.AXIS_SCROLL)
        while (acc >= STEP) {
            command("next", null)
            acc -= STEP
        }
        while (acc <= -STEP) {
            command("prev", null)
            acc += STEP
        }
        return true
    }

    // ------------------------------------------------------------ glisser vers la droite = retour

    // « by lazy » : créé après le démarrage de l'écran (sinon plantage au lancement)
    private val swipe by lazy { GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
        override fun onFling(e1: MotionEvent?, e2: MotionEvent, vx: Float, vy: Float): Boolean {
            val dx = e2.x - (e1?.x ?: e2.x)
            val dy = e2.y - (e1?.y ?: e2.y)
            if (dx > resources.displayMetrics.widthPixels * 0.2f && abs(dx) > abs(dy) * 1.5f && vx > 600) {
                command("back", root)
                return true
            }
            return false
        }
    }) }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (swipe.onTouchEvent(ev) && ev.actionMasked == MotionEvent.ACTION_UP) {
            // le glissement ne doit pas aussi « cliquer » sur un bouton
            val cancel = MotionEvent.obtain(ev).apply { action = MotionEvent.ACTION_CANCEL }
            super.dispatchTouchEvent(cancel)
            cancel.recycle()
            return true
        }
        return super.dispatchTouchEvent(ev)
    }

    // ------------------------------------------------------------ téléphone

    private fun command(cmd: String, from: View?) {
        from?.performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
        val p = phone
        if (p == null) {
            Wearable.getNodeClient(this).connectedNodes
                .addOnSuccessListener { nodes ->
                    val n = nodes.firstOrNull { it.isNearby } ?: nodes.firstOrNull()
                    if (n == null) {
                        show(t("Téléphone introuvable", "Phone not found"), t("Bluetooth activé ?", "Is Bluetooth on?"))
                    } else {
                        phone = n.id
                        send(n.id, cmd)
                    }
                }
                .addOnFailureListener { show(t("Téléphone introuvable", "Phone not found"), "") }
            return
        }
        send(p, cmd)
    }

    private fun send(node: String, cmd: String) {
        messages.sendMessage(node, PATH_CMD, cmd.toByteArray(Charsets.UTF_8))
            .addOnFailureListener {
                phone = null
                show(t("Téléphone injoignable", "Phone unreachable"), "")
            }
    }

    override fun onMessageReceived(e: MessageEvent) {
        if (e.path != PATH_STATUS) return
        phone = e.sourceNodeId
        gotStatus = true
        val lines = String(e.data, Charsets.UTF_8).split('\n', limit = 2)
        runOnUiThread { show(lines[0], lines.getOrElse(1) { "" }) }
    }

    private fun show(big: String, small: String) {
        title.text = big
        sub.text = small
    }
}
