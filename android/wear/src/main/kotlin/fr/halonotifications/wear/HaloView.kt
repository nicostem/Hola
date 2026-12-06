package fr.halonotifications.wear

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import android.view.animation.DecelerateInterpolator
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Un picto du menu : nom, dessin pixel art (lignes de codes couleur), couleur de l'anneau. */
class Item(val title: String, val rows: List<String>, val color: Int)

/** Ce que le téléphone envoie : l'écran des lunettes à reproduire. */
class State(
    val screen: String = "wait",
    val title: String = "Hola",
    val sub: String = "",
    val pos: String = "",
    val hint: String = "",
    val back: String = "",
    val items: List<Item> = emptyList(),
    val index: Int = 0,
)

/**
 * Dessine la montre comme le menu des lunettes : le picto sélectionné en grand,
 * les autres en cercle autour, l'anneau de couleur, le nom et la phrase d'accroche.
 * Le dessin est fait sur une grille de 256 (comme l'écran des lunettes), mise à l'échelle.
 */
class HaloView(context: Context, private val pixel: Typeface) : View(context) {

    companion object {
        /** Palette des lunettes Halo, dans l'ordre des codes « .WgRPbBOYdGLnsSC ». */
        private const val CODES = ".WgRPbBOYdGLnsSC"
        private val PALETTE = intArrayOf(
            0x000000, 0xFFFFFF, 0x808080, 0xFF0000, 0xFFC0CB, 0x654321, 0x964B00, 0xFFA500,
            0xFFFF00, 0x006400, 0x00FF00, 0x90EE90, 0x191970, 0x0000CD, 0x87CEEB, 0xF0F8FF,
        )
        private const val GREY = 0xFF9A9A9A.toInt()
        private const val DIM = 0xFF4A4A4A.toInt()
    }

    var state = State()
        private set

    /** Décalage animé de l'anneau (en crans), ramené à 0 après chaque changement. */
    private var shift = 0f
    private var anim: ValueAnimator? = null

    private val bitmaps = HashMap<String, Bitmap>()
    private val px = Paint().apply { isFilterBitmap = false; isAntiAlias = false }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND }
    private val text = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private val pill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val src = Rect()
    private val dst = RectF()

    fun update(s: State, animate: Int = 0) {
        val sameList = s.items.size == state.items.size && s.screen == state.screen
        state = s
        if (animate != 0 && sameList && s.items.size > 1) {
            anim?.cancel()
            anim = ValueAnimator.ofFloat(animate.toFloat(), 0f).apply {
                duration = 180
                interpolator = DecelerateInterpolator()
                addUpdateListener { shift = it.animatedValue as Float; invalidate() }
                start()
            }
        } else if (!sameList) {
            anim?.cancel()
            shift = 0f
        }
        invalidate()
    }

    /** Sélection suivante (+1) ou précédente (-1) affichée tout de suite, avant la réponse du téléphone. */
    fun step(d: Int) {
        val s = state
        if ((s.screen != "menu" && s.screen != "cats") || s.items.size < 2) return
        val n = s.items.size
        val i = ((s.index + d) % n + n) % n
        update(State(s.screen, s.items[i].title, "", s.pos, s.hint, s.back, s.items, i), animate = d)
    }

    private fun bitmap(rows: List<String>): Bitmap? {
        if (rows.isEmpty() || rows[0].isEmpty()) return null
        val key = rows.joinToString("|")
        return bitmaps.getOrPut(key) {
            val w = rows[0].length
            val h = rows.size
            val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            for (y in 0 until h) for (x in 0 until w) {
                val c = CODES.indexOf(rows[y].getOrElse(x) { '.' })
                if (c > 0) b.setPixel(x, y, 0xFF000000.toInt() or PALETTE[c])
            }
            b
        }
    }

    /** Picto centré en (cx, cy), chaque pixel du dessin faisant [scale] unités de la grille 256. */
    private fun drawArt(c: Canvas, rows: List<String>, cx: Float, cy: Float, scale: Float, u: Float, alpha: Int = 255) {
        val b = bitmap(rows) ?: return
        val w = b.width * scale * u
        val h = b.height * scale * u
        src.set(0, 0, b.width, b.height)
        dst.set(cx * u - w / 2, cy * u - h / 2, cx * u + w / 2, cy * u + h / 2)
        px.alpha = alpha
        c.drawBitmap(b, src, dst, px)
    }

    private fun drawText(c: Canvas, s: String, y: Float, size: Float, color: Int, maxW: Float, u: Float, face: Typeface) {
        if (s.isEmpty()) return
        text.typeface = face
        text.textSize = size * u
        text.color = color
        val line = TextUtils.ellipsize(s, text, maxW * u, TextUtils.TruncateAt.END).toString()
        c.drawText(line, 128 * u, y * u, text)
    }

    override fun onDraw(c: Canvas) {
        val u = min(width, height) / 256f
        c.drawColor(0xFF000000.toInt())
        val s = state
        val n = s.items.size
        val cur = s.items.getOrNull(s.index)
        val color = 0xFF000000.toInt() or (cur?.color ?: 0x87CEEB)

        // anneau : fin cercle gris + arc de couleur en haut (comme les lunettes)
        val r = 122f * u
        ring.strokeWidth = 3f * u
        ring.color = DIM
        c.drawCircle(128 * u, 128 * u, r, ring)
        ring.strokeWidth = 5f * u
        ring.color = color
        dst.set(128 * u - r, 128 * u - r, 128 * u + r, 128 * u + r)
        c.drawArc(dst, -90f - 32f, 64f, false, ring)

        // les autres pictos en cercle, le sélectionné en grand au centre
        if (n > 1) {
            for (k in 0 until n) {
                val j = ((s.index + k) % n + n) % n
                val rel = k + shift
                if (k == 0 && kotlin.math.abs(shift) < 0.5f) continue
                val a = Math.toRadians((rel * 360.0 / n))
                val cx = 128f + 104f * sin(a).toFloat()
                val cy = 128f - 104f * cos(a).toFloat()
                drawArt(c, s.items[j].rows, cx, cy, 1.5f, u, 170)
            }
        }
        if (cur != null) drawArt(c, cur.rows, 128f, 78f, 4f, u)

        val titleY = if (cur != null) 132f else 120f
        drawText(c, s.title, titleY, 22f, 0xFFFFFFFF.toInt(), 150f, u, pixel)
        drawText(c, s.sub, titleY + 20f, 12f, GREY, 150f, u, Typeface.DEFAULT)
        drawText(c, s.pos, titleY + 38f, 11f, color, 130f, u, Typeface.DEFAULT)
        drawText(c, s.hint, titleY + 54f, 10f, GREY, 130f, u, Typeface.DEFAULT)

        // bouton retour en bas
        if (s.back.isNotEmpty()) {
            text.typeface = Typeface.DEFAULT_BOLD
            text.textSize = 11f * u
            val label = "↩ ${s.back}"
            val w = text.measureText(label) / u + 20f
            // sous le texte quand l'anneau de pictos occupe le bas, sinon tout en bas
            val top = if (n > 1) 186f else 212f
            backTop = top - 8f
            pill.color = 0xFF262626.toInt()
            dst.set((128f - w / 2) * u, top * u, (128f + w / 2) * u, (top + 20f) * u)
            c.drawRoundRect(dst, 10f * u, 10f * u, pill)
            text.color = 0xFFDDDDDD.toInt()
            c.drawText(label, 128 * u, (top + 14f) * u, text)
        }
    }

    private var backTop = 204f

    /** Vrai si le toucher (en pixels de la vue) tombe sur le bouton retour. */
    fun isBack(x: Float, y: Float): Boolean {
        val u = min(width, height) / 256f
        return state.back.isNotEmpty() && y / u >= backTop && y / u <= backTop + 36f && kotlin.math.abs(x / u - 128f) < 60f
    }
}
