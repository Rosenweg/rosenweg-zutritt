import CoreNFC
import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let nfcChip = NfcChip()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Abfrage im Hintergrund (rosenweg_basis HintergrundAbfrage): BGAppRefreshTask,
    // Kennung auch in Info.plist (BGTaskSchedulerPermittedIdentifiers). iOS entscheidet, wann.
    WorkmanagerPlugin.setPluginRegistrantCallback { (registry: FlutterPluginRegistry) in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "ch.rosenweg4303.zutritt.abfrage", earliestBeginInSeconds: 900)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let r = engineBridge.pluginRegistry.registrar(forPlugin: "NfcChip") {
      nfcChip.anmelden(r.messenger())
    }
  }
}

/// Karte oder NFC-Chip auflegen und danach einzelne Befehle schicken
/// (lib/chip_leser.dart, IosChipLeser): dort steht, was geschrieben wird.
///  - auflegen  Hinweistext -> {uid, typ2} oder nil (abgebrochen)
///  - befehl    Bytes -> Antwort des Chips
///  - fertig    Schlusstext, schliesst das Fenster
final class NfcChip: NSObject, NFCTagReaderSessionDelegate {
  private var kanal: FlutterMethodChannel?
  private var sitzung: NFCTagReaderSession?
  private var chip: NFCMiFareTag?
  private var wartet: FlutterResult?

  func anmelden(_ messenger: FlutterBinaryMessenger) {
    let k = FlutterMethodChannel(name: "ch.rosenweg4303.zutritt/nfc", binaryMessenger: messenger)
    k.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "auflegen": self.auflegen(call.arguments as? String ?? "", result)
      case "befehl": self.befehl((call.arguments as? FlutterStandardTypedData)?.data ?? Data(), result)
      case "fertig":
        self.sitzung?.alertMessage = call.arguments as? String ?? ""
        self.sitzung?.invalidate()
        self.sitzung = nil
        self.chip = nil
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    kanal = k
  }

  private func auflegen(_ hinweis: String, _ result: @escaping FlutterResult) {
    melden(nil)
    sitzung?.invalidate()
    chip = nil
    // queue main: alle Zustaende hier nur auf dem Hauptthread
    guard NFCTagReaderSession.readingAvailable,
      let s = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: .main)
    else { result(nil); return }
    wartet = result
    sitzung = s
    s.alertMessage = hinweis
    s.begin()
  }

  private func befehl(_ daten: Data, _ result: @escaping FlutterResult) {
    guard let c = chip else {
      result(FlutterError(code: "weg", message: "Kein Chip", details: nil))
      return
    }
    c.sendMiFareCommand(commandPacket: daten) { antwort, fehler in
      DispatchQueue.main.async {
        if let f = fehler {
          result(FlutterError(code: "nfc", message: f.localizedDescription, details: nil))
        } else {
          result(FlutterStandardTypedData(bytes: antwort))
        }
      }
    }
  }

  private func melden(_ wert: Any?) {
    let w = wartet
    wartet = nil
    w?(wert)
  }

  func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

  func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
    guard session === sitzung else { return }
    sitzung = nil
    chip = nil
    melden(nil)
  }

  func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
    guard session === sitzung, let tag = tags.first else { return }
    var id = Data()
    var typ2: NFCMiFareTag?
    switch tag {
    case .miFare(let t):
      id = t.identifier
      if t.mifareFamily == .ultralight { typ2 = t }
    case .iso7816(let t): id = t.identifier
    case .iso15693(let t): id = t.identifier
    case .feliCa(let t): id = t.currentIDm
    @unknown default: break
    }
    guard !id.isEmpty else {
      session.invalidate(errorMessage: "Karte nicht lesbar – bitte nochmals.")
      return
    }
    let uid = id.map { String(format: "%02X", $0) }.joined()
    guard let t = typ2 else {
      melden(["uid": uid, "typ2": false])
      return
    }
    session.connect(to: tag) { [weak self] fehler in
      DispatchQueue.main.async {
        guard let self = self, session === self.sitzung else { return }
        self.chip = fehler == nil ? t : nil
        self.melden(["uid": uid, "typ2": fehler == nil])
      }
    }
  }
}
