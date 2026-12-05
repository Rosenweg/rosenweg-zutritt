// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/services.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';

/// Steht nachher auf leeren NFC-Chips: antippen mit dem Handy oeffnet die Webseite.
const webseiteFuerChips = 'https://www.rosenweg4303.ch/';

/// Android: liest Karten wie sonst und beschreibt dabei leere NFC-Chips mit
/// [webseiteFuerChips] (ChipLeser.kt). Chips mit Inhalt und Rosenweg-Karten
/// bleiben unveraendert. [beiChip] kommt vor der UID; `beschrieben` false =
/// ging nicht, z. B. zu frueh weggenommen.
class ChipLeser extends AndroidKartenleser {
  ChipLeser(this.beiChip);
  final void Function(String uid, bool beschrieben) beiChip;

  static const kanal = EventChannel('ch.rosenweg4303.zutritt/chip');

  @override
  Stream<String> lauschen() => kanal.receiveBroadcastStream(webseiteFuerChips).where((e) {
    if (e is Map) beiChip('${e['uid']}', e['chip'] == 'beschrieben');
    return e is String;
  }).cast<String>();
}
