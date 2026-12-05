import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_zutritt/chip_leser.dart';
import 'package:rosenweg_zutritt/pcsc_chip.dart';
import 'package:rosenweg_zutritt/typ2_chip.dart';

class Chip implements Typ2Zugriff {
  Chip(List<int> kopf, List<int> inhalt) {
    b.setAll(12, kopf);
    b.setAll(16, inhalt);
  }
  final b = Uint8List(64);
  final geschrieben = <int>[];
  int? wegNach;

  @override
  Future<Uint8List> lesen(int seite) async => b.sublist(seite * 4, seite * 4 + 16);

  @override
  Future<void> schreiben(int seite, Uint8List vier) async {
    if (geschrieben.length == wegNach) throw StateError('weg');
    geschrieben.add(seite);
    b.setAll(seite * 4, vier);
  }
}

const cc = [0xE1, 0x10, 0x12, 0x00];
final eintrag = [0x03, 0x15, 0xD1, 0x01, 0x11, 0x55, 0x02, ...'rosenweg4303.ch/'.codeUnits, 0xFE];

void main() {
  Future<ChipErgebnis> los(Chip c) => leerenChipBeschreiben(c, webseiteFuerChips);

  test('fabrikneuer NTAG213: Adresse hinter den Sperrangaben', () async {
    final c = Chip(cc, [0x01, 0x03, 0xA0, 0x0C, 0x34, 0x03, 0x00, 0xFE]);
    expect(await los(c), ChipErgebnis.beschrieben);
    expect(c.b.sublist(16, 21), [0x01, 0x03, 0xA0, 0x0C, 0x34]);
    expect(c.b.sublist(21, 21 + eintrag.length), eintrag);
    expect(c.geschrieben, isNot(contains(3)));
    expect(await los(c), ChipErgebnis.unberuehrt, reason: 'jetzt steht etwas drauf');
  });

  test('leerer Eintrag zaehlt als leer', () async {
    final c = Chip(cc, [0x03, 0x03, 0xD0, 0x00, 0x00, 0xFE]);
    expect(await los(c), ChipErgebnis.beschrieben);
    expect(c.b.sublist(16, 16 + eintrag.length), eintrag);
  });

  test('unformatiert und ganz leer: wird formatiert', () async {
    final c = Chip([0, 0, 0, 0], []);
    expect(await los(c), ChipErgebnis.beschrieben);
    expect(c.b.sublist(12, 16), [0xE1, 0x10, 0x06, 0x00]);
  });

  test('mit Inhalt: nichts geschrieben', () async {
    for (final c in [
      Chip(cc, [0x03, 0x04, 0xD1, 0x01, 0x00, 0x54, 0xFE]),
      Chip(cc, [0xFD, 0x02, 1, 2, 0xFE]), // eigene Daten
      Chip([0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 7]), // unformatiert mit Daten (Fahrkarte)
      Chip([0xF1, 0x10, 0xFF, 0xEE], []), // andere Verwendung
    ]) {
      expect(await los(c), ChipErgebnis.unberuehrt);
      expect(c.geschrieben, isEmpty);
    }
  });

  test('schreibgeschuetzt oder zu frueh weggenommen: Fehler, danach nochmals moeglich', () async {
    final s = Chip([0xE1, 0x10, 0x12, 0x0F], [0x03, 0x00, 0xFE]);
    expect(await los(s), ChipErgebnis.fehler);
    expect(s.geschrieben, isEmpty);
    final c = Chip(cc, [0x01, 0x03, 0xA0, 0x0C, 0x34, 0x03, 0x00, 0xFE])..wegNach = 3;
    expect(await los(c), ChipErgebnis.fehler);
    c.wegNach = null;
    expect(await los(c), ChipErgebnis.beschrieben);
  });

  test('Art aus dem ATR des USB-Lesers', () {
    Uint8List atr(int art) => Uint8List.fromList([0x3B, 0x8F, 0x80, 1, 0x80, 0x4F, 0x0C, 0xA0, 0, 0, 3, 6, 3, 0, art, 0, 0, 0, 0, 0x68]);
    expect(atrIstTyp2(atr(0x03)), isTrue); // Ultralight, NTAG
    expect(atrIstTyp2(atr(0x01)), isFalse); // Classic
    expect(atrIstTyp2(Uint8List.fromList([0x3B, 0x81, 0x80, 1, 0x80, 0x80])), isFalse); // DESFire
  });
}
