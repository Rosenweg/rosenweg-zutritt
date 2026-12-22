// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:rosenweg_basis/rosenweg_basis.dart';

import 'abfrage.dart';
import 'app.dart';
import 'attrappe.dart';
import 'seiten/haupt.dart';

/// rosenwegStarten (rosenweg_basis): Logdatei, Fehlerfang, Anmeldung
/// (Anmeldeschirm mit Karte, QR, Konto; an Stationen still per Kerberos;
/// auf geteilten Telefonen ueber Rosenweg Geraet) und der Updater
/// (aus auf Rosenweg-Stationen und mit Rosenweg Geraet). Erst danach kommt
/// [Haupt].
///
/// push: Meldungen ueber FCM, sonst eigene Verbindung (rosenweg_basis
/// docs/push.md). Der Server meldet Tuer-Alarme und ihre Entwarnung
/// (`art: tuer-alarm`); die Meldung stoesst [alarmAbfrage] sofort an. Ohne
/// beides bleibt die Abfrage alle 15 Minuten. In der Attrappe nie.
///
/// Die Abfrage meldet erst [Haupt] beim System an (nach der Anmeldung, nur
/// mit Zugang); "Abmelden" meldet sie wieder ab.
void main() => rosenwegStarten(
      appAngaben,
      (sitzung) => Haupt(sitzung: sitzung, hintergrund: attrappe ? null : () => HintergrundAbfrage.anmelden(appAngaben, hintergrund)),
      sitzung: attrappe ? RosenwegSitzung(appAngaben, transport: Attrappe()) : null,
      push: attrappe ? null : RosenwegPush(),
    );

/// Abfrage im Hintergrund (Android WorkManager, iOS BGAppRefreshTask): eigener
/// Isolate, meldet still mit der bestehenden Anmeldung an. Meldet "Tür offen"
/// und "Tür-Hub nicht erreichbar".
@pragma('vm:entry-point')
void hintergrund() => HintergrundAbfrage.ausfuehren(appAngaben, alarmAbfrage);
