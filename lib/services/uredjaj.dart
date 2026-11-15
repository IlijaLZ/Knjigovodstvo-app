import 'package:flutter/foundation.dart';

// Ovaj uređaj: telefon (kamera, šalje fakture) ili računar (prima fakture
// sa telefona). Id uređaja za to je session_id iz prijave.
class Uredjaj {
  Uredjaj._();

  static bool get jeTelefon =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static bool get jeRacunar => !jeTelefon;
}
