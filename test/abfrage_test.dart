// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter_test/flutter_test.dart';
import 'package:rosenweg_basis/rosenweg_basis.dart';
import 'package:rosenweg_zutritt/abfrage.dart';
import 'package:rosenweg_zutritt/app.dart';
import 'package:rosenweg_zutritt/attrappe.dart';

Map<String, Object?> a(String tuer, String art, String seit) => {'id': 1, 'tuer': tuer, 'name': 'Haustür $tuer', 'art': art, 'seit': seit};

void main() {
  setUpAll(() => Protokoll.nurKonsole = true);
  setUp(() => Benachrichtigung.attrappe = []);

  test('Titel und Text', () {
    final o = TuerAlarm.aus(a('9', 'offen', '2026-12-22T10:00:00Z'));
    expect(o.titel, 'Tür offen: Haustür 9');
    expect(o.text, matches(RegExp(r'^Die Tür steht seit \d\d:00 Uhr offen\.$')));
    final h = TuerAlarm.aus(a('9', 'hub', '2026-12-22T10:00:00Z'));
    expect(h.titel, 'Tür-Hub nicht erreichbar: Haustür 9');
    expect(h.schluessel, isNot(o.schluessel));
  });

  test('Abfrage: Alarm sofort (auch beim ersten Lauf), nichts doppelt, Entwarnung räumt weg, neue Phase nochmals', () async {
    final at = Attrappe();
    final s = RosenwegSitzung(appAngaben, transport: at);
    final k = HintergrundKontext(sitzung: s, speicher: AppSpeicher.imSpeicher(), imHintergrund: true);
    at.alarme.add(a('9', 'offen', '2026-12-22T10:00:00Z'));
    await alarmAbfrage(k);
    expect(Benachrichtigung.attrappe!.single.titel, 'Tür offen: Haustür 9');
    expect(Benachrichtigung.attrappe!.single.ziel, 'tuer/9');
    Benachrichtigung.attrappe!.clear();
    await alarmAbfrage(k);
    expect(Benachrichtigung.attrappe, isEmpty, reason: 'nichts doppelt');

    at.alarme.add(a('13', 'hub', '2026-12-22T10:05:00Z'));
    await alarmAbfrage(k);
    expect(Benachrichtigung.attrappe!.single.titel, 'Tür-Hub nicht erreichbar: Haustür 13');

    at.alarme.clear();
    await alarmAbfrage(k);
    expect(Benachrichtigung.attrappe, isEmpty, reason: 'Entwarnung');

    at.alarme.add(a('9', 'offen', '2026-12-22T11:00:00Z'));
    await alarmAbfrage(k);
    expect(Benachrichtigung.attrappe!.length, 1, reason: 'neue Phase');
  });
}
