import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../models/auth_models.dart';

// Priprema fajla fakture prije slanja na čitanje (parse-invoice):
// - PDF ide kakav jeste (do 20 MB);
// - fotografija se okrene prema EXIF-u, smanji na najviše 2000 px po dužoj
//   strani i pošalje kao JPEG (manji upload, a server prima do 10 MB);
// - HEIC (iPhone) server ne prima.

const ekstenzijeFakture = ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'];

const _maxPdf = 20 * 1024 * 1024;
const _maxSlika = 10 * 1024 * 1024;
const maxStranaSlike = 2000;

class FajlFakture {
  final Uint8List bajtovi;
  final String naziv;

  const FajlFakture(this.bajtovi, this.naziv);
}

String _ekstenzija(String naziv) {
  final tacka = naziv.lastIndexOf('.');
  return tacka < 0 ? '' : naziv.substring(tacka + 1).toLowerCase();
}

String _bezEkstenzije(String naziv) {
  final tacka = naziv.lastIndexOf('.');
  return tacka <= 0 ? naziv : naziv.substring(0, tacka);
}

Future<FajlFakture> pripremiFajlFakture(String naziv, Uint8List bajtovi) async {
  final ext = _ekstenzija(naziv);

  if (ext == 'heic' || ext == 'heif') {
    throw ApiException(
      'HEIC fotografije nisu podržane. Sačuvajte fotografiju kao JPEG '
      '(na iPhone-u: Podešavanja → Kamera → Formati → Najkompatibilnije) '
      'ili izaberite PDF.',
    );
  }

  if (ext == 'pdf') {
    if (bajtovi.length > _maxPdf) {
      throw ApiException('PDF je veći od 20 MB.');
    }
    return FajlFakture(bajtovi, naziv);
  }

  if (!ekstenzijeFakture.contains(ext)) {
    throw ApiException('Izaberite PDF ili fotografiju (JPG, PNG, WEBP).');
  }

  final jpeg = await compute(smanjiSliku, bajtovi);
  if (jpeg != null) {
    return FajlFakture(jpeg, '${_bezEkstenzije(naziv)}.jpg');
  }

  // Slika se ne može dekodirati ovdje; server će javiti ako ne valja.
  if (bajtovi.length > _maxSlika) {
    throw ApiException('Fotografija je veća od 10 MB.');
  }
  return FajlFakture(bajtovi, naziv);
}

// Okrene sliku prema EXIF-u, smanji je ako je veća od maxStranaSlike i vrati
// JPEG. null ako se slika ne može dekodirati.
Uint8List? smanjiSliku(Uint8List bajtovi) {
  final slika = img.decodeImage(bajtovi);
  if (slika == null) return null;

  var s = img.bakeOrientation(slika);
  final duza = s.width >= s.height ? s.width : s.height;
  if (duza > maxStranaSlike) {
    s = s.width >= s.height
        ? img.copyResize(
            s,
            width: maxStranaSlike,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            s,
            height: maxStranaSlike,
            interpolation: img.Interpolation.average,
          );
  }
  return Uint8List.fromList(img.encodeJpg(s, quality: 88));
}
