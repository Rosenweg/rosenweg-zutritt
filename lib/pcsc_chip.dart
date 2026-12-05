// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'typ2_chip.dart';

// Eine Bindung fuer alle drei Systeme: PC/SC nimmt je nach System 32 oder 64
// Bit. Alle Werte gehen einzeln in 64-Bit-Registern bzw. -Stapelplaetzen, das
// System liest davon so viel, wie es braucht; Rueckgabewerte landen in genullten
// 8 Byte. Geht auf 64-Bit-Systemen (andere baut Flutter am Computer nicht).
typedef _N1 = IntPtr Function(IntPtr);
typedef _N2 = IntPtr Function(IntPtr, IntPtr);
typedef _N4 = IntPtr Function(IntPtr, Pointer, Pointer, Pointer);
typedef _NVerbinden = IntPtr Function(IntPtr, Pointer, IntPtr, IntPtr, Pointer, Pointer);
typedef _DVerbinden = int Function(int, Pointer, int, int, Pointer, Pointer);
typedef _NSenden = IntPtr Function(IntPtr, Pointer, Pointer, IntPtr, Pointer, Pointer, Pointer);
typedef _DSenden = int Function(int, Pointer, Pointer, int, Pointer, Pointer, Pointer);
typedef _NAngabe = IntPtr Function(IntPtr, IntPtr, Pointer, Pointer);
typedef _DAngabe = int Function(int, int, Pointer, Pointer);

/// Leeren Chip auf einem USB-Leser (PC/SC) beschreiben. [uid]: die eben
/// gelesene Karte; liegt inzwischen eine andere da, geschieht nichts.
Future<ChipErgebnis> pcscChipBeschreiben(String uid, String url) async {
  final DynamicLibrary l;
  try {
    l = DynamicLibrary.open(
      Platform.isWindows
          ? 'winscard.dll'
          : Platform.isMacOS
          ? '/System/Library/Frameworks/PCSC.framework/PCSC'
          : 'libpcsclite.so.1',
    );
  } catch (_) {
    return ChipErgebnis.unberuehrt;
  }
  final a = Platform.isWindows ? 'A' : '';
  final puffer = calloc<IntPtr>(4);
  final oeffnen = l.lookupFunction<_N4, int Function(int, Pointer, Pointer, Pointer)>('SCardEstablishContext');
  final liste = l.lookupFunction<_N4, int Function(int, Pointer, Pointer, Pointer)>('SCardListReaders$a');
  final verbinden = l.lookupFunction<_NVerbinden, _DVerbinden>('SCardConnect$a');
  final trennen = l.lookupFunction<_N2, int Function(int, int)>('SCardDisconnect');
  final schliessen = l.lookupFunction<_N1, int Function(int)>('SCardReleaseContext');
  if (!_ok(oeffnen(0, nullptr, nullptr, puffer))) {
    calloc.free(puffer);
    return ChipErgebnis.unberuehrt;
  }
  final kontext = puffer[0];
  final namen = calloc<Uint8>(4096);
  try {
    puffer[1] = 4096;
    if (!_ok(liste(kontext, nullptr, namen, puffer + 1))) return ChipErgebnis.unberuehrt;
    for (var i = 0; namen[i] != 0; i++) {
      final name = namen + i;
      while (namen[i] != 0) {
        i++;
      }
      puffer[2] = puffer[3] = 0;
      if (!_ok(verbinden(kontext, name, 2 /* geteilt */, 3 /* T0, T1 */, puffer + 2, puffer + 3))) continue;
      final karte = _PcscKarte(l, puffer[2], puffer[3]);
      try {
        if (karte.istTyp2 && karte.uid == uid) return await leerenChipBeschreiben(karte, url);
      } catch (_) {
        // dieser Leser nicht, vielleicht der naechste
      } finally {
        trennen(puffer[2], 0);
      }
    }
    return ChipErgebnis.unberuehrt;
  } finally {
    schliessen(kontext);
    calloc.free(namen);
    calloc.free(puffer);
  }
}

bool _ok(int r) => r & 0xFFFFFFFF == 0;

class _PcscKarte implements Typ2Zugriff {
  _PcscKarte(DynamicLibrary l, this._karte, this._protokoll)
    : _senden = l.lookupFunction<_NSenden, _DSenden>('SCardTransmit'),
      _angabe = l.lookupFunction<_NAngabe, _DAngabe>('SCardGetAttrib');
  final int _karte;
  final int _protokoll;
  final _DSenden _senden;
  final _DAngabe _angabe;

  /// Der Leser nennt die Art im ATR (PC/SC Teil 3): ISO 14443 A und
  /// Ultralight/NTAG (0003) oder Ultralight C (003A). DESFire und Classic nie.
  bool get istTyp2 => using((arena) {
    final b = arena<Uint8>(64);
    final n = arena<IntPtr>()..value = 64;
    if (!_ok(_angabe(_karte, 0x00090303 /* ATR */, b, n))) return false;
    return atrIstTyp2(Uint8List.fromList(b.asTypedList(n.value)));
  });

  String get uid => _apdu(const [0xFF, 0xCA, 0, 0, 0]).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  @override
  Future<Uint8List> lesen(int seite) async {
    final r = _apdu([0xFF, 0xB0, 0, seite, 16]);
    if (r.length != 16) throw StateError('Seite $seite: ${r.length} Byte');
    return r;
  }

  @override
  Future<void> schreiben(int seite, Uint8List vier) async => _apdu([0xFF, 0xD6, 0, seite, 4, ...vier]);

  Uint8List _apdu(List<int> befehl) => using((arena) {
    // SCARD_IO_REQUEST: zwei Felder, auf Linux je 8 Byte, sonst je 4
    final pci = arena<Uint8>(16);
    if (Platform.isLinux) {
      pci.cast<Uint64>()[0] = _protokoll;
      pci.cast<Uint64>()[1] = 16;
    } else {
      pci.cast<Uint32>()[0] = _protokoll;
      pci.cast<Uint32>()[1] = 8;
    }
    final hin = arena<Uint8>(befehl.length)..asTypedList(befehl.length).setAll(0, befehl);
    final her = arena<Uint8>(64);
    final n = arena<IntPtr>()..value = 64;
    final r = _senden(_karte, pci, hin, befehl.length, nullptr, her, n);
    final l = n.value;
    if (!_ok(r) || l < 2 || her[l - 2] != 0x90 || her[l - 1] != 0) throw StateError('Leser meldet einen Fehler');
    return Uint8List.fromList(her.asTypedList(l - 2));
  });
}

bool atrIstTyp2(Uint8List atr) {
  const anfang = [0x3B, 0x8F, 0x80, 0x01, 0x80, 0x4F, 0x0C, 0xA0, 0x00, 0x00, 0x03, 0x06, 0x03, 0x00];
  if (atr.length < 15) return false;
  for (var i = 0; i < anfang.length; i++) {
    if (atr[i] != anfang[i]) return false;
  }
  return atr[14] == 0x03 || atr[14] == 0x3A;
}
