import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:knjigovodstvo_app/controllers/auth_controller.dart';
import 'package:knjigovodstvo_app/controllers/firma_controller.dart';
import 'package:knjigovodstvo_app/controllers/navigation_controller.dart';
import 'package:knjigovodstvo_app/controllers/niske_zalihe_controller.dart';
import 'package:knjigovodstvo_app/models/article.dart';
import 'package:knjigovodstvo_app/models/stock.dart';
import 'package:knjigovodstvo_app/widgets/glavni_header.dart';

// ignore_for_file: must_call_super

class _Firme extends FirmaController {
  @override
  void onInit() {}
}

class _Niske extends NiskeZaliheController {
  @override
  void onInit() {}

  // Worker iz onInit nije napravljen, pa nema šta da se zatvori.
  @override
  void onClose() {}
}

void main() {
  // Bočni meni sa crvenim kružićem (niske zalihe) ne smije srušiti raspored
  // na širini telefona (kružić se ranije razvlačio preko cijelog ListTile-a).
  for (final sirina in [320.0, 375.0, 430.0]) {
    for (final broj in [1, 12, 150]) {
      testWidgets('drawer $sirina px, $broj niskih zaliha', (t) async {
        Get.reset();
        Get.put(NavigationController()..selectedIndex.value = 12);
        Get.put<FirmaController>(_Firme());
        Get.put<NiskeZaliheController>(_Niske()).stavke.assignAll([
          for (int i = 0; i < broj; i++)
            NiskaZaliha(
              artikal: Artikal(sifra: '$i', naziv: 'A$i', jm: 'kom'),
              kolicina: 0,
            ),
        ]);
        Get.put(AuthController());
        t.view.physicalSize = Size(sirina, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        final kljuc = GlobalKey<ScaffoldState>();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              key: kljuc,
              drawer: const GlavniMeniDrawer(),
              body: GlavniHeader(
                onMeni: () => kljuc.currentState!.openDrawer(),
              ),
            ),
          ),
        );
        kljuc.currentState!.openDrawer();
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(find.text('Magacin repromaterijala'), findsWidgets);
      });
    }
  }
}
