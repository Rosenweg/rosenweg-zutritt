// SPDX-License-Identifier: GPL-3.0-or-later
package ch.rosenweg4303.zutritt

import android.app.Activity
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.EventChannel

/**
 * Karten lesen im Bereich „Karte“ und dabei leere NFC-Chips beschreiben ([LeererChip]).
 *
 * EventChannel [KANAL], Argument = Webadresse. Solange Dart zuhoert, ist der Reader-Modus an.
 * Ereignisse: {chip: "beschrieben" | "fehler", uid} (nur bei leeren Chips), danach die UID als Text.
 */
internal class ChipLeser(private val a: Activity) : EventChannel.StreamHandler {
    private var senke: EventChannel.EventSink? = null
    private var url: String? = null
    private var zuletzt: String? = null
    private var um = 0L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        senke = events
        url = arguments as? String
        ein()
    }

    override fun onCancel(arguments: Any?) {
        aus()
        senke = null
        url = null
    }

    /** Auch von MainActivity.onResume: Android schaltet den Reader-Modus beim Pausieren ab. */
    fun ein() {
        val ziel = url ?: return
        val n = NfcAdapter.getDefaultAdapter(a) ?: return
        try {
            // Ohne SKIP_NDEF_CHECK: Android muss nachsehen, ob schon etwas auf dem Chip steht.
            n.enableReaderMode(a, { tag -> gelesen(tag, ziel) }, FLAGS, null)
        } catch (e: Exception) {
            Log.w("Zutritt", "NFC ein: ${e.javaClass.simpleName}")
        }
    }

    private fun aus() {
        try {
            NfcAdapter.getDefaultAdapter(a)?.disableReaderMode(a)
        } catch (_: Exception) {
        }
    }

    @Synchronized
    private fun gelesen(tag: Tag, ziel: String) {
        val uid = tag.id?.takeIf { it.isNotEmpty() }?.joinToString("") { "%02X".format(it) } ?: return
        // Der Leser meldet dieselbe Karte mehrfach: innert 4 Sekunden nur einmal.
        val jetzt = SystemClock.elapsedRealtime()
        if (uid == zuletzt && jetzt - um < 4000) return
        val chip = LeererChip.beschreiben(tag, ziel)
        // Zu frueh weggenommen: beim naechsten Hinhalten gleich nochmals versuchen.
        zuletzt = if (chip == LeererChip.FEHLER) null else uid
        um = SystemClock.elapsedRealtime()
        a.runOnUiThread {
            if (chip != null) senke?.success(mapOf("chip" to chip, "uid" to uid))
            senke?.success(uid)
        }
    }

    companion object {
        const val KANAL = "ch.rosenweg4303.zutritt/chip"
        private const val FLAGS = NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or
            NfcAdapter.FLAG_READER_NFC_F or NfcAdapter.FLAG_READER_NFC_V
    }
}
