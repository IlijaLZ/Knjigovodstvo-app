import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:knjigovodstvo_app/screens/dokumenta/kalkulacija_nabavnih_cijena/slikanje_fakture.dart';

void main() {
  group('okvir na ekranu', () {
    test('telefon: A4, centriran, unutar prostora', () {
      const ekran = Size(390, 844);
      final o = okvirFakture(ekran, gore: 143, dole: 184);
      expect(o.width / o.height, closeTo(odnosA4, 0.001));
      expect(o.center.dx, closeTo(195, 0.001));
      expect(o.top, greaterThanOrEqualTo(143));
      expect(o.bottom, lessThanOrEqualTo(844 - 184));
      expect(o.width, lessThanOrEqualTo(390 * 0.88 + 0.001));
    });

    test('nizak ekran: okvir se smanji po visini', () {
      const ekran = Size(400, 600);
      final o = okvirFakture(ekran, gore: 100, dole: 150);
      expect(o.height, closeTo(350 * 0.94, 0.001));
      expect(o.width / o.height, closeTo(odnosA4, 0.001));
    });
  });

  group('okvir na fotografiji', () {
    test('pregled istog odnosa kao ekran: samo margina', () {
      const ekran = Size(400, 800);
      final dio = okvirNaFotografiji(
        const Rect.fromLTWH(100, 200, 200, 400),
        ekran,
        const Size(1080, 2160),
        margina: 0,
      );
      expect(dio.left, closeTo(0.25, 1e-9));
      expect(dio.top, closeTo(0.25, 1e-9));
      expect(dio.right, closeTo(0.75, 1e-9));
      expect(dio.bottom, closeTo(0.75, 1e-9));
    });

    test('pregled 16:9 na visokom ekranu: bočni dio odsječen', () {
      // Pregled 9:16 (0.5625) na ekranu 0.5: popuni visinu, širina viri.
      const ekran = Size(400, 800);
      final dio = okvirNaFotografiji(
        const Rect.fromLTWH(0, 0, 400, 800),
        ekran,
        const Size(1080, 1920),
        margina: 0,
      );
      expect(dio.top, closeTo(0, 1e-9));
      expect(dio.bottom, closeTo(1, 1e-9));
      expect(dio.left, greaterThan(0.05));
      expect(dio.right, lessThan(0.95));
      expect(dio.center.dx, closeTo(0.5, 1e-9));
    });

    test('margina ne izlazi van fotografije', () {
      final dio = okvirNaFotografiji(
        const Rect.fromLTWH(0, 0, 400, 800),
        const Size(400, 800),
        const Size(400, 800),
      );
      expect(dio, const Rect.fromLTRB(0, 0, 1, 1));
    });
  });

  test('isijecanje uzme dio u okviru i vrati JPEG', () {
    final slika = img.Image(width: 1000, height: 2000);
    final jpeg = Uint8List.fromList(img.encodeJpg(slika));
    final rezultat = isjeciFakturu((
      jpeg,
      const Rect.fromLTRB(0.1, 0.2, 0.6, 0.7),
    ));
    final dekodirana = img.decodeJpg(rezultat!)!;
    expect(dekodirana.width, 500);
    expect(dekodirana.height, 1000);
  });

  test('vodoravna fotografija se ne siječe', () {
    final slika = img.Image(width: 1600, height: 900);
    final jpeg = Uint8List.fromList(img.encodeJpg(slika));
    final rezultat = isjeciFakturu((
      jpeg,
      const Rect.fromLTRB(0.1, 0.1, 0.5, 0.5),
    ));
    final dekodirana = img.decodeJpg(rezultat!)!;
    expect(dekodirana.width, 1600);
    expect(dekodirana.height, 900);
  });
}
