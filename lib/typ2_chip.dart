// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:typed_data';

/// Zugriff auf einen aufliegenden NFC-Chip vom Typ 2 (NTAG, Ultralight):
/// Seiten zu 4 Byte, Lesen liefert 4 Seiten auf einmal.
abstract class Typ2Zugriff {
  Future<Uint8List> lesen(int seite);
  Future<void> schreiben(int seite, Uint8List vier);
}

/// Was mit einem Chip geschah.
enum ChipErgebnis {
  /// Nicht (nachweislich) leer: nichts geschrieben.
  unberuehrt,
  beschrieben,

  /// Leer, liess sich aber nicht beschreiben (weggenommen, gesperrt, zu klein).
  fehler,
}

/// Schreibt [url] (https://www.…) auf den Chip, aber nur, wenn er leer ist.
/// Gleiches Verhalten wie LeererChip.kt auf Android: fabrikneu formatiert ohne
/// Eintrag, oder unformatiert und der Speicher ganz leer. Gesperrt wird nichts.
Future<ChipErgebnis> leerenChipBeschreiben(Typ2Zugriff chip, String url) async {
  final Uint8List kopf; // Seite 3: E1, Version, Groesse/8, Schreibschutz
  final speicher = BytesBuilder();
  final int anfang;
  final bool formatiert;
  try {
    kopf = (await chip.lesen(0)).sublist(12, 16);
    for (final s in const [4, 8, 12]) {
      speicher.add(await chip.lesen(s));
    }
    formatiert = kopf[0] == 0xE1;
    final b = speicher.toBytes();
    if (formatiert) {
      final a = _freierAnfang(b);
      if (a == null) return ChipErgebnis.unberuehrt;
      anfang = a;
    } else {
      if (kopf.any((x) => x != 0) || b.any((x) => x != 0)) return ChipErgebnis.unberuehrt;
      anfang = 0;
    }
  } catch (_) {
    return ChipErgebnis.unberuehrt; // nicht lesbar heisst nicht nachweislich leer
  }

  final eintrag = _ndef(url);
  final ende = anfang + eintrag.length;
  final platz = formatiert ? kopf[2] * 8 : 48;
  if (ende > platz || ende > 48 || (formatiert && kopf[3] & 0x0F != 0)) return ChipErgebnis.fehler;
  final neu = speicher.toBytes()..setAll(anfang, eintrag);
  try {
    // Von hinten: die Laenge kommt zuletzt. Wird der Chip zu frueh
    // weggenommen, steht noch kein halber Eintrag da.
    for (var s = (ende - 1) ~/ 4; s >= anfang ~/ 4; s--) {
      await chip.schreiben(4 + s, neu.sublist(s * 4, s * 4 + 4));
    }
    // Unformatiert: 48 Byte, das hat jeder Chip dieser Art.
    if (!formatiert) await chip.schreiben(3, Uint8List.fromList(const [0xE1, 0x10, 0x06, 0x00]));
    return ChipErgebnis.beschrieben;
  } catch (_) {
    return ChipErgebnis.fehler;
  }
}

/// Wo der Eintrag hin darf; null = es steht schon einer da (oder unklar).
int? _freierAnfang(Uint8List b) {
  var i = 0;
  while (i < b.length) {
    switch (b[i]) {
      case 0x00: // Fuellbyte
        i++;
      case 0xFE: // Ende ohne Eintrag
        return i;
      case 0x01 || 0x02: // Angaben zu Sperrbits, muessen stehen bleiben
        if (i + 1 >= b.length) return null;
        i += 2 + b[i + 1];
      case 0x03:
        if (i + 1 >= b.length) return null;
        final l = b[i + 1];
        if (l == 0) return i;
        // Ein leerer Eintrag (D0 00 00) zaehlt als leer.
        if (l == 3 && i + 4 < b.length && b[i + 2] == 0xD0 && b[i + 3] == 0 && b[i + 4] == 0) return i;
        return null;
      default:
        return null;
    }
  }
  return b.every((x) => x == 0) ? 0 : null;
}

Uint8List _ndef(String url) {
  const vorn = 'https://www.'; // Kuerzel 02
  assert(url.startsWith(vorn));
  final rest = ascii.encode(url.substring(vorn.length));
  return Uint8List.fromList([0x03, rest.length + 5, 0xD1, 0x01, rest.length + 1, 0x55, 0x02, ...rest, 0xFE]);
}
