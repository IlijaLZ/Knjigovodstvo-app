import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:knjigovodstvo_app/models/auth_models.dart';
import 'package:knjigovodstvo_app/models/procitana_faktura.dart';
import 'package:knjigovodstvo_app/models/purchase_calculation.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/kalkulacija_nabavnih_cijena/pregled_fakture_dialog.dart';
import 'package:knjigovodstvo_app/services/priprema_fakture.dart';

// Odgovor kao u dokumentaciji backenda (parse-invoice).
const _odgovor = {
  'data': {
    'supplier': {
      'name': 'TEKSTIL MONTENEGRO DOO',
      'tax_id': '03482915',
      'vat_number': '30/31-18492-7',
      'address': 'Bulevar 114, Podgorica',
      'supplier_id': 12,
    },
    'invoice_number': '2026-11048',
    'date': '2026-11-13',
    'delivery_date': '2026-11-12',
    'currency': 'EUR',
    'transport_cost': 45,
    'forwarding_cost': 0,
    'customs_cost': 0,
    'total_without_vat': 796.66,
    'vat': 167.3,
    'total_with_vat': 963.96,
    'items_count': 2,
    'uncertain': ['invoice_number'],
    'items': [
      {
        'line': 1,
        'supplier_code': 'TK-1001',
        'name': 'Pamučni saten',
        'original_name': 'pamučni saten',
        'unit_of_measure': 'm',
        'unit_code': 'm',
        'quantity': 125.5,
        'list_price': 4.8,
        'discount_percent': 10,
        'invoice_price': 4.32,
        'invoice_value': 542.16,
        'article_id': 40,
        'article_match': 'supplier_code',
        'uncertain': [],
        'warnings': [],
      },
      {
        'line': 3,
        'supplier_code': null,
        'name': 'Jastučnica',
        'original_name': 'Yastik Kılıfı',
        'unit_of_measure': 'adet',
        'unit_code': 'pcs',
        'quantity': null,
        'list_price': '12.00',
        'discount_percent': 0,
        'invoice_price': 12,
        'invoice_value': 475,
        'article_id': null,
        'uncertain': ['quantity', 'discount_percent'],
        'warnings': [
          {'code': 'line_mismatch', 'message': 'Iznos se ne slaže.'},
          {'code': 'uncertain', 'message': 'Nesigurno.'},
          {'code': 'unit_unknown', 'message': 'JM nije prepoznata.'},
        ],
      },
    ],
    'warnings': [
      {'code': 'duplicate_invoice', 'message': 'Faktura već postoji.'},
      {'code': 'sum_mismatch', 'message': 'Zbir se ne slaže.'},
    ],
    'notes': ['Kolone su zamijenjene.'],
    'usage': {'model': 'claude-haiku-5-5'},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ProcitanaFaktura.fromJson', () {
    final f = ProcitanaFaktura.fromJson(_odgovor);

    test('zaglavlje', () {
      expect(f.supplierId, 12);
      expect(f.dobavljacPib, '03482915');
      expect(f.dobavljacPdv, '30/31-18492-7');
      expect(f.brojFakture, '2026-11048');
      expect(f.datum, DateTime(2026, 11, 13));
      expect(f.datumPrometa, DateTime(2026, 11, 12));
      expect(f.prevoz, 45);
      expect(f.ukupnoSaPdv, 963.96);
      expect(f.nesigurnoPolje('invoice_number'), isTrue);
      expect(f.duplikat, isTrue);
      expect(f.napomene, ['Kolone su zamijenjene.']);
    });

    test('stavke: brojevi, null ostaje null, string broj', () {
      final a = f.stavke[0];
      expect(a.articleId, 40);
      expect(a.kolicina, 125.5);
      expect(a.fakturnaCijena, 4.32);
      expect(a.rabat, 10);

      final b = f.stavke[1];
      expect(b.articleId, isNull);
      expect(b.kolicina, isNull);
      expect(b.sifraDobavljaca, isNull);
      expect(b.cijenaPrijeRabata, 12);
      expect(b.jm, 'pcs');
      expect(b.nesigurnoPolje('quantity'), isTrue);
    });

    test('original_name i article_match', () {
      final a = f.stavke[0];
      expect(a.prepoznatPo, prepoznatPoSifriDobavljaca);
      expect(a.drugiNaziv, isNull); // isti naziv, druga velika/mala slova
      expect(a.prepoznatPoNazivuArtikla, isFalse);

      final b = f.stavke[1];
      expect(b.naziv, 'Jastučnica');
      expect(b.drugiNaziv, 'Yastik Kılıfı');
      expect(b.prepoznatPo, isNull);

      const poNazivu = ProcitanaStavka(articleId: 5, prepoznatPo: 'name');
      expect(poNazivu.prepoznatPoNazivuArtikla, isTrue);
      expect(zaProvjeruStavke(poNazivu, artikalPotvrdjen: false), [
        'Artikal je prepoznat po nazivu, provjerite da li je ispravan.',
      ]);
    });

    test('šta treba provjeriti na stavci', () {
      expect(zaProvjeruStavke(f.stavke[0]), isEmpty);
      expect(zaProvjeruStavke(f.stavke[1]), [
        'Iznos se ne slaže.',
        'Nesigurno pročitano: količina, rabat',
      ]);
    });

    test('bez data omotača i bez polja', () {
      final p = ProcitanaFaktura.fromJson({'items': []});
      expect(p.supplierId, isNull);
      expect(p.prevoz, 0);
      expect(p.stavke, isEmpty);
      expect(p.duplikat, isFalse);
    });
  });

  test('supplier_code se šalje samo kad postoji', () {
    const sa = StavkaKalkulacijeZahtjev(
      articleId: 1,
      kolicina: 2,
      fakturnaCijena: 3,
      sifraDobavljaca: ' TK-1 ',
    );
    const bez = StavkaKalkulacijeZahtjev(
      articleId: 1,
      kolicina: 2,
      fakturnaCijena: 3,
    );
    expect(sa.toJson()['supplier_code'], 'TK-1');
    expect(bez.toJson().containsKey('supplier_code'), isFalse);
  });

  group('priprema fajla', () {
    test('velika slika se smanji na 2000 px i pošalje kao JPEG', () async {
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 3000, height: 1500)),
      );
      final f = await pripremiFajlFakture('faktura.png', png);
      expect(f.naziv, 'faktura.jpg');
      final s = img.decodeJpg(f.bajtovi)!;
      expect(s.width, maxStranaSlike);
      expect(s.height, 1000);
    });

    test('mala slika ostaje iste veličine', () async {
      final png = Uint8List.fromList(
        img.encodePng(img.Image(width: 800, height: 1200)),
      );
      final s = img.decodeJpg(
        (await pripremiFajlFakture('a.PNG', png)).bajtovi,
      )!;
      expect([s.width, s.height], [800, 1200]);
    });

    test('PDF ide kakav jeste', () async {
      final pdf = Uint8List.fromList('%PDF-1.4'.codeUnits);
      final f = await pripremiFajlFakture('f.pdf', pdf);
      expect(f.bajtovi, pdf);
      expect(f.naziv, 'f.pdf');
    });

    test('HEIC i nepoznat tip se odbiju', () async {
      expect(
        () => pripremiFajlFakture('IMG_1.HEIC', Uint8List(4)),
        throwsA(isA<ApiException>()),
      );
      expect(
        () => pripremiFajlFakture('f.docx', Uint8List(4)),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
