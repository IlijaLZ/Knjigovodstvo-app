import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/auth_controller.dart';
import '../controllers/firma_controller.dart';
import 'app_routes.dart';

// Vraća na login ako korisnik nije prijavljen.
class AuthMiddleware extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) {
    final loggedIn = Get.find<AuthController>().isLoggedIn;
    return loggedIn ? null : const RouteSettings(name: AppRoutes.login);
  }
}

// Moduli traže izabranu firmu; bez nje vodi na izbor firme.
class FirmaMiddleware extends GetMiddleware {
  @override
  int? get priority => 1;

  @override
  RouteSettings? redirect(String? route) {
    final izabrana =
        Get.isRegistered<FirmaController>() &&
        Get.find<FirmaController>().izabranaFirma.value != null;
    return izabrana ? null : const RouteSettings(name: AppRoutes.izborFirme);
  }
}
