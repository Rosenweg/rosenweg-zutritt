// SPDX-License-Identifier: GPL-3.0-or-later
package ch.rosenweg4303.zutritt

import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.nfc.tech.Ndef
import android.nfc.tech.NdefFormatable
import android.nfc.tech.NfcA

/**
 * Leere NFC-Chips (Typ 2: NTAG, Ultralight) mit einer Webadresse beschreiben.
 *
 * Nur wirklich leere: was schon Inhalt hat, bleibt unberuehrt. Rosenweg-Karten (DESFire, Typ 4)
 * und MIFARE Classic kommen nie in Frage. Der Chip wird nicht gesperrt und laesst sich spaeter
 * neu beschreiben; die Seriennummer (UID) aendert sich nicht.
 */
internal object LeererChip {
    const val BESCHRIEBEN = "beschrieben"
    const val FEHLER = "fehler"

    /** null = kein leerer Chip (nichts getan), sonst [BESCHRIEBEN] oder [FEHLER] (z. B. zu frueh weggenommen). */
    fun beschreiben(tag: Tag, url: String): String? {
        val a = NfcA.get(tag) ?: return null
        if (a.sak.toInt() != 0 || IsoDep.get(tag) != null) return null // kein Typ 2
        val nachricht = NdefMessage(NdefRecord.createUri(url))
        val ndef = Ndef.get(tag)
        return if (ndef != null) ndefBeschreiben(ndef, nachricht) else formatieren(tag, a, nachricht)
    }

    private fun ndefBeschreiben(n: Ndef, nachricht: NdefMessage): String? {
        if (n.type != Ndef.NFC_FORUM_TYPE_2) return null
        // Schon beim Auflegen gelesen: steht etwas drauf, gar nicht erst verbinden.
        if (!leer(n.cachedNdefMessage)) return null
        return try {
            n.connect()
            when {
                !leer(n.ndefMessage) -> null
                !n.isWritable || n.maxSize < nachricht.toByteArray().size -> FEHLER
                else -> {
                    n.writeNdefMessage(nachricht)
                    BESCHRIEBEN
                }
            }
        } catch (_: Exception) {
            FEHLER
        } finally {
            zu(n)
        }
    }

    /** Fabrikneu und unformatiert. Fahrkarten u. ae. sehen gleich aus, darum muss der Speicher ganz leer sein. */
    private fun formatieren(tag: Tag, a: NfcA, nachricht: NdefMessage): String? {
        val f = NdefFormatable.get(tag) ?: return null
        try {
            a.connect()
            // READ liefert je 4 Seiten zu 4 Byte; Seite 3 (Bytes 12-15 ab Seite 0) ist nur einmal beschreibbar.
            val kopf = a.transceive(byteArrayOf(0x30, 0))
            if (kopf.size != 16 || (12..15).any { kopf[it].toInt() != 0 }) return null
            for (seite in listOf(4, 8, 12)) {
                val b = a.transceive(byteArrayOf(0x30, seite.toByte()))
                if (b.size != 16 || b.any { it.toInt() != 0 }) return null
            }
        } catch (_: Exception) {
            return null // nicht lesbar heisst nicht nachweislich leer
        } finally {
            zu(a)
        }
        return try {
            f.connect()
            f.format(nachricht)
            BESCHRIEBEN
        } catch (_: Exception) {
            FEHLER
        } finally {
            zu(f)
        }
    }

    private fun leer(m: NdefMessage?) = m == null || m.records.all { it.tnf == NdefRecord.TNF_EMPTY }

    private fun zu(t: java.io.Closeable) {
        try {
            t.close()
        } catch (_: Exception) {
        }
    }
}
