package fr.halonotifications

import android.content.Context
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable

/**
 * Pont avec l'app Hola de la montre (Wear OS, ex. Galaxy Watch) :
 *  - reçoit ses commandes (« prev », « next », « ok », « long », « back », « hello »)
 *    et les passe à Flutter (EventChannel « watch ») ;
 *  - lui renvoie le nom du mode sélectionné dans les lunettes.
 */
object WatchBridge : MessageClient.OnMessageReceivedListener {
    private const val PATH_CMD = "/hola/cmd"
    private const val PATH_STATUS = "/hola/status"

    var sink: ((String) -> Unit)? = null
    private var app: Context? = null

    fun start(context: Context) {
        if (app != null) return
        val c = context.applicationContext
        app = c
        try {
            Wearable.getMessageClient(c).addListener(this) // rappels sur le fil principal
        } catch (_: Throwable) {
            // pas de services Google : pas de montre, rien de grave
        }
    }

    override fun onMessageReceived(e: MessageEvent) {
        if (e.path != PATH_CMD) return
        sink?.invoke(String(e.data, Charsets.UTF_8))
    }

    /** Texte affiché par la montre : 1re ligne en grand, 2e ligne en petit. */
    fun status(text: String) {
        val c = app ?: return
        val data = text.toByteArray(Charsets.UTF_8)
        try {
            Wearable.getNodeClient(c).connectedNodes.addOnSuccessListener { nodes ->
                for (n in nodes) Wearable.getMessageClient(c).sendMessage(n.id, PATH_STATUS, data)
            }
        } catch (_: Throwable) {
        }
    }
}
