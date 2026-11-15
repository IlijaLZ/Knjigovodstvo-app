import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:share_handler/share_handler.dart';

import '../controllers/auth_controller.dart';
import '../controllers/firma_controller.dart';
import '../controllers/navigation_controller.dart';
import '../routes/app_routes.dart';
import 'priprema_fakture.dart';
import 'uredjaj.dart';

// Faktura podijeljena iz druge aplikacije (Viber, WhatsApp, Mail, Files…)
// preko sistemskog "Podijeli" → Kalkulino. Otvara se nova kalkulacija i
// faktura se odmah čita (isto kao "Učitaj fakturu").
//
// Fajl čeka dok korisnik nije prijavljen i firma nije izabrana; MainScreen
// poziva obradi() kad je spreman.
class PodijeljeneFakture {
  PodijeljeneFakture._();

  static StreamSubscription<SharedMedia>? _pretplata;
  static FajlFakture? _naCekanju;
  static bool _otvoreno = false;
  static Worker? _cekaFirmu;
  // Isto dijeljenje može stići dvaput (iOS: početni fajl i stream); isti
  // fajlovi se ne otvaraju ponovo.
  static String? _zadnjaPutanja;
  static DateTime? _zadnjeVrijeme;

  // Poziva se jednom iz main(); radi samo na telefonu.
  static Future<void> pokreni() async {
    if (!Uredjaj.jeTelefon || _pretplata != null) return;
    final handler = ShareHandlerPlatform.instance;
    try {
      // Prvo stream pa početni fajl: na iOS-u fajl može stići između ta dva
      // poziva (duplikat se ignoriše u _primi).
      _pretplata = handler.sharedMediaStream.listen(_primi);
      final pocetna = await handler.getInitialSharedMedia();
      if (pocetna != null) {
        await _primi(pocetna);
        await handler.resetInitialSharedMedia();
      }
    } catch (e) {
      debugPrint('Prijem podijeljenih fajlova nije dostupan: $e');
    }
  }

  static Future<void> _primi(SharedMedia media) async {
    final prilozi = [
      for (final a in media.attachments ?? const <SharedAttachment?>[])
        if (a != null) a.path,
    ];
    if (prilozi.isEmpty) return;
    // Provjera prije prvog await-a: oba duplikata stižu skoro istovremeno.
    final kljuc = prilozi.join('|');
    final sad = DateTime.now();
    if (kljuc == _zadnjaPutanja &&
        _zadnjeVrijeme != null &&
        sad.difference(_zadnjeVrijeme!) < const Duration(minutes: 1)) {
      return;
    }
    _zadnjaPutanja = kljuc;
    _zadnjeVrijeme = sad;

    for (final p in prilozi) {
      try {
        final bajtovi = await File(
          p.startsWith('file://') ? Uri.parse(p).toFilePath() : p,
        ).readAsBytes();
        final naziv = nazivFakture(nazivIzPutanje(p), bajtovi);
        if (naziv == null) continue;
        // Uzima se prva faktura; ostali podijeljeni fajlovi se ignorišu.
        _naCekanju = FajlFakture(bajtovi, naziv);
        debugPrint('Podijeljena faktura: $naziv (${bajtovi.length} B)');
        obradi();
        return;
      } catch (e) {
        debugPrint('Podijeljeni fajl se ne može pročitati: $e');
      }
    }
  }

  // Otvara novu kalkulaciju sa fakturom koja čeka, kad je aplikacija spremna.
  static void obradi() {
    final fajl = _naCekanju;
    if (fajl == null || _otvoreno) return;
    if (!Get.isRegistered<AuthController>() ||
        !Get.find<AuthController>().isLoggedIn ||
        !Get.isRegistered<FirmaController>()) {
      return;
    }
    final firma = Get.find<FirmaController>().izabranaFirma;
    if (firma.value == null) {
      _cekaFirmu ??= once(firma, (_) {
        _cekaFirmu = null;
        obradi();
      });
      return;
    }

    _naCekanju = null;
    _otvoreno = true;
    Get.toNamed(AppRoutes.dodajKalkulacijuNabavnuCijenu, arguments: fajl)
        ?.then((sacuvano) {
          if (sacuvano == true && Get.isRegistered<NavigationController>()) {
            Get.find<NavigationController>().openKalkulacijaNabavnihCijena();
          }
        })
        .whenComplete(() {
          _otvoreno = false;
          obradi();
        });
  }
}

// Naziv fajla sa ekstenzijom koju čitanje fakture prepoznaje, ili null ako
// fajl nije PDF ni fotografija. Neke aplikacije (npr. Viber na Androidu)
// predaju fajl bez ekstenzije, pa se vrsta tada prepoznaje po sadržaju.
@visibleForTesting
String? nazivFakture(String naziv, Uint8List bajtovi) {
  final malo = naziv.toLowerCase();
  if (ekstenzijeFakture.any((e) => malo.endsWith('.$e'))) return naziv;
  bool pocinje(List<int> potpis) =>
      bajtovi.length >= potpis.length &&
      [for (var i = 0; i < potpis.length; i++) bajtovi[i]].join(',') ==
          potpis.join(',');
  if (pocinje(const [0x25, 0x50, 0x44, 0x46])) return '$naziv.pdf'; // %PDF
  if (pocinje(const [0xFF, 0xD8, 0xFF])) return '$naziv.jpg';
  if (pocinje(const [0x89, 0x50, 0x4E, 0x47])) return '$naziv.png';
  return null;
}

@visibleForTesting
String nazivIzPutanje(String putanja) {
  final zadnji = putanja.split('?').first.split('/').last;
  String naziv;
  try {
    naziv = Uri.decodeComponent(zadnji);
  } catch (_) {
    naziv = zadnji;
  }
  return naziv.isEmpty ? 'faktura' : naziv;
}
