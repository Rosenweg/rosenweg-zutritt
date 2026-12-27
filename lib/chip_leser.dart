// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'pcsc_chip.dart';
import 'typ2_chip.dart';

/// Steht nachher auf leeren NFC-Chips: antippen mit dem Handy oeffnet die Webseite.
const webseiteFuerChips = 'https://www.rosenweg4303.ch/';

/// Ein leerer Chip lag auf; `beschrieben` false = ging nicht, z. B. zu frueh
/// weggenommen. Kommt vor der UID.
typedef BeiChip = void Function(String uid, bool beschrieben);

/// Der Leser der Plattform, der beim Lesen leere NFC-Chips mit
/// [webseiteFuerChips] beschreibt. Chips mit Inhalt und Rosenweg-Karten bleiben
/// unveraendert.
Kartenleser? chipLeser(BeiChip beiChip) => switch (Kartenleser.fuerApp()) {
  AndroidKartenleser() => ChipLeser(beiChip),
  IosKartenleser() => IosChipLeser(beiChip),
  PcscKartenleser() => PcscChipLeser(beiChip),
  final anderer => anderer,
};

void _melden(BeiChip beiChip, String uid, ChipErgebnis e) {
  if (e != ChipErgebnis.unberuehrt) beiChip(uid, e == ChipErgebnis.beschrieben);
}

/// Android: ChipLeser.kt liest und beschreibt.
class ChipLeser extends AndroidKartenleser {
  ChipLeser(this.beiChip);
  final BeiChip beiChip;

  static const kanal = EventChannel('ch.rosenweg4303.zutritt/chip');

  @override
  Stream<String> lauschen() => kanal.receiveBroadcastStream(webseiteFuerChips).where((e) {
    if (e is Map) beiChip('${e['uid']}', e['chip'] == 'beschrieben');
    return e is String;
  }).cast<String>();
}

/// Computer: USB-Leser ueber PC/SC.
class PcscChipLeser extends PcscKartenleser {
  PcscChipLeser(this.beiChip);
  final BeiChip beiChip;

  @override
  Stream<String> lauschen() => super.lauschen().asyncMap((uid) async {
    _melden(beiChip, uid, await pcscChipBeschreiben(uid, webseiteFuerChips));
    return uid;
  });
}

/// iPhone: Core NFC auf Knopfdruck (NfcChip in AppDelegate.swift).
class IosChipLeser extends IosKartenleser implements Typ2Zugriff {
  IosChipLeser(this.beiChip);
  final BeiChip beiChip;

  static const kanal = MethodChannel('ch.rosenweg4303.zutritt/nfc');

  @override
  Future<String?> einmalLesen() async {
    final k = await kanal.invokeMapMethod<String, Object?>('auflegen', 'Halten Sie die Karte oder den Chip oben an die Rückseite des iPhones.');
    final uid = k?['uid'] as String?;
    if (uid == null) return null;
    var e = ChipErgebnis.unberuehrt;
    try {
      if (k!['typ2'] == true) e = await leerenChipBeschreiben(this, webseiteFuerChips);
    } finally {
      await kanal.invokeMethod<void>('fertig', e == ChipErgebnis.beschrieben ? 'Chip beschrieben' : 'Karte erkannt');
    }
    _melden(beiChip, uid, e);
    return uid;
  }

  Future<Uint8List> _befehl(List<int> b) async => (await kanal.invokeMethod<Uint8List>('befehl', Uint8List.fromList(b)))!;

  @override
  Future<Uint8List> lesen(int seite) async {
    final r = await _befehl([0x30, seite]);
    if (r.length != 16) throw StateError('Seite $seite: ${r.length} Byte');
    return r;
  }

  @override
  Future<void> schreiben(int seite, Uint8List vier) async {
    final r = await _befehl([0xA2, seite, ...vier]);
    if (r.length != 1 || r[0] & 0x0F != 0x0A) throw StateError('Seite $seite nicht geschrieben');
  }
}
