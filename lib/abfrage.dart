// SPDX-License-Identifier: GPL-3.0-or-later
/// Abfrage fuer Benachrichtigungen: Tuer-Alarm (GET /api/access/alarme) –
/// eine Tuer steht laenger als 5 Minuten offen, oder ein Tuer-Hub ist laenger
/// als 10 Minuten nicht erreichbar (Entscheid Stefan 22.12.2026; die Schwellen
/// setzt der Server).
///
/// Android: sofort nach einer Push-Meldung des Servers (FCM, sonst eigene
/// Verbindung; main.dart, `art: tuer-alarm`) und etwa alle 15 Minuten im
/// Hintergrund; iOS wann iOS will; am Computer solange die App laeuft.
library;

import 'package:rosenweg_basis/rosenweg_basis.dart';

/// Schluessel der gemerkten Liste ([Neuigkeiten]).
const alarmeSchluessel = 'tuer-alarme';

/// Android-Kanal der Benachrichtigungen.
const alarmKanal = 'tuer-alarm';

/// Ein Alarm, der gerade gilt.
class TuerAlarm {
  const TuerAlarm({required this.tuer, required this.name, required this.art, this.seit});

  factory TuerAlarm.aus(Map<String, dynamic> j) => TuerAlarm(
        tuer: '${j['tuer'] ?? ''}',
        name: '${j['name'] ?? j['tuer'] ?? ''}',
        art: '${j['art'] ?? ''}',
        seit: j['seit'] is String ? DateTime.tryParse(j['seit'] as String)?.toLocal() : null,
      );

  final String tuer;
  final String name;

  /// `offen` oder `hub`.
  final String art;
  final DateTime? seit;

  /// Je Tuer und Art eine Benachrichtigung; [stand] aendert sich mit jeder neuen Phase.
  String get schluessel => '$art-$tuer';
  String get stand => seit?.toUtc().toIso8601String() ?? '';

  String get titel => art == 'hub' ? 'Tür-Hub nicht erreichbar: $name' : 'Tür offen: $name';

  String get text {
    final s = seit;
    final wann = s == null ? '' : ' seit ${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')} Uhr';
    return art == 'hub' ? 'Der Hub dieser Tür antwortet$wann nicht.' : 'Die Tür steht$wann offen.';
  }
}

int benachrichtigungFuer(String schluessel) => Benachrichtigung.idFuer('tuer-alarm-$schluessel');

Future<List<TuerAlarm>> alarmeLesen(RosenwegApi api) async {
  final j = await api.objekt('/api/access/alarme');
  return [for (final a in (j['alarme'] as List? ?? const [])) if (a is Map<String, dynamic>) TuerAlarm.aus(a)];
}

/// Die Abfrage im Hintergrund (main.dart).
Future<void> alarmAbfrage(HintergrundKontext k) async => alarmeZeigen(k.speicher, await alarmeLesen(k.sitzung.api));

/// Vergleicht [alarme] mit dem gemerkten Stand in [speicher]: neuer Alarm →
/// Benachrichtigung, Entwarnung (Alarm fehlt) → sie verschwindet. Anders als
/// bei den anderen Apps meldet schon der erste Lauf: ein Alarm, der gerade
/// gilt, ist immer wichtig.
Future<void> alarmeZeigen(AppSpeicher speicher, List<TuerAlarm> alarme) async {
  final vorher = await speicher.lesen('neuigkeiten:$alarmeSchluessel');
  final bekannt = vorher is Map ? {for (final e in vorher.entries) '${e.key}': '${e.value}'} : const <String, String>{};
  await Neuigkeiten(speicher, alarmeSchluessel).vergleichen({for (final a in alarme) a.schluessel: a.stand});
  for (final a in alarme) {
    if (bekannt[a.schluessel] == a.stand) continue;
    await Benachrichtigung.zeigen(id: benachrichtigungFuer(a.schluessel), titel: a.titel, text: a.text, ziel: 'tuer/${a.tuer}', kanal: alarmKanal);
  }
  final jetzt = {for (final a in alarme) a.schluessel};
  for (final s in bekannt.keys.toSet().difference(jetzt)) {
    await Benachrichtigung.entfernen(benachrichtigungFuer(s));
  }
}
