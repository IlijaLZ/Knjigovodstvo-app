import 'package:get/get.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/radni_nalog/dodaj_radni_nalog.dart';
import 'package:knjigovodstvo_app/screens/osnovni_podaci/o_firmi_screen.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/kalkulacija_nabavnih_cijena/dodaj_kalkulaciju_nabavnu_cijenu.dart';

import '../screens/dokumenta/narudzbe/nova_narudzba.dart';
import '../screens/dokumenta/otpremnica/dodaj_otpremnicu.dart';
import '../screens/dokumenta/predajnica/dodaj_predajnicu.dart';
import '../screens/izbor_firme/izbor_firme_screen.dart';
import '../screens/login_screen.dart';
import '../screens/moduli/finansijsko_screen.dart';
import '../screens/moduli/izvjestaji_screen.dart';
import '../screens/moduli/moduli_screen.dart';
import '../screens/moduli/zarade_screen.dart';
import '../screens/main_screen.dart';
import 'auth_middleware.dart';

class AppRoutes {
  static const String login = '/login';
  static const String izborFirme = '/izbor-firme';
  static const String moduli = '/moduli';
  // Materijalno knjigovodstvo (postojeći glavni ekran).
  static const String main = '/';
  static const String finansijsko = '/finansijsko';
  static const String izvjestaji = '/izvjestaji';
  static const String zarade = '/zarade';
  static const String oFirmi = '/o-firmi';
  static const String dodajKalkulacijuNabavnuCijenu = '/dodaj-kalkulaciju';
  static const String dodajRadniNalog = '/dodaj-radni-nalog';
  static const String novaNarudzba = '/nova-narudzba';
  static const String dodajPredajnicu = '/dodaj-predajnicu';
  static const String dodajOtpremnicu = '/dodaj-otpremnicu';

  static final List<GetPage> pages = [
    GetPage(name: login, page: () => const LoginScreen()),
    GetPage(
      name: izborFirme,
      page: () => const IzborFirmeScreen(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: moduli,
      page: () => const ModuliScreen(),
      middlewares: [AuthMiddleware(), FirmaMiddleware()],
    ),
    GetPage(
      name: finansijsko,
      page: () => const FinansijskoScreen(),
      middlewares: [AuthMiddleware(), FirmaMiddleware()],
    ),
    GetPage(
      name: izvjestaji,
      page: () => const IzvjestajiScreen(),
      middlewares: [AuthMiddleware(), FirmaMiddleware()],
    ),
    GetPage(
      name: zarade,
      page: () => const ZaradeScreen(),
      middlewares: [AuthMiddleware(), FirmaMiddleware()],
    ),
    GetPage(
      name: main,
      page: () => MainScreen(),
      middlewares: [AuthMiddleware(), FirmaMiddleware()],
    ),
    GetPage(
      name: oFirmi,
      page: () => OFirmiScreen(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: dodajKalkulacijuNabavnuCijenu,
      page: () => DodajKalkulacijuScreen(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: dodajRadniNalog,
      page: () => DodajRadniNalog(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: dodajPredajnicu,
      page: () => const DodajPredajnicu(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: dodajOtpremnicu,
      page: () => const DodajOtpremnicu(),
      middlewares: [AuthMiddleware()],
    ),
    GetPage(
      name: novaNarudzba,
      page: () => const NovaNarudzbaScreen(),
      middlewares: [AuthMiddleware()],
    ),
  ];
}
