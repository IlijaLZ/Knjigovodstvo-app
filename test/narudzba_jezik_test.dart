import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/models/narudzba.dart';
import 'package:knjigovodstvo_app/stampa/narudzba_pdf.dart';

Map<String, dynamic> _json(String jezik, {String? prevod, String? naziv}) => {
  'id': 1,
  'number': 'N-2026-0001',
  'supplier_id': 12,
  'supplier_name': 'Dobavljač d.o.o.',
  'email': 'nabavka@dobavljac.ba',
  'language': jezik,
  'message': 'Poštovani, molimo isporuku.',
  'translated_message': prevod,
  'status': 'sent',
  'items': [
    {
      'id': 1,
      'article_id': 45,
      'article_code': 'PL-220',
      'name': 'Platno 220cm',
      'translated_name': naziv,
      'unit_of_measure': 'm',
      'quantity': '120.5000',
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('prevedena narudžba: dobavljač vidi prevod, original ostaje', () {
    final n = Narudzba.fromJson(
      _json('en', prevod: 'Dear Sir or Madam,', naziv: 'Canvas 220cm'),
    );
    expect(n.jezik, 'en');
    expect(n.imaPrevod, isTrue);
    expect(n.dokumentZaDobavljaca.obicanTekst, 'Dear Sir or Madam,');
    expect(n.dokument.obicanTekst, 'Poštovani, molimo isporuku.');
    expect(n.stavke.single.nazivZaDobavljaca, 'Canvas 220cm');
    expect(n.stavke.single.naziv, 'Platno 220cm');
    expect(n.stavke.single.sifra, 'PL-220');
  });

  test('bez prevoda za bs/sr/hr, bez polja language važi bs', () {
    final n = Narudzba.fromJson(_json('hr'));
    expect(n.imaPrevod, isFalse);
    expect(n.stavke.single.nazivZaDobavljaca, 'Platno 220cm');
    expect(jezikSePrevodi('hr'), isFalse);
    expect(jezikSePrevodi('de'), isTrue);

    final bez = Narudzba.fromJson(_json('bs')..remove('language'));
    expect(bez.jezik, 'bs');
    expect(nazivJezika('bs'), 'Crnogorski');
    // Stara narudžba na hrvatskom: u meniju je crnogorski, naziv ostaje.
    expect(jezikZaIzbor('hr'), 'bs');
    expect(nazivJezika('hr'), 'Hrvatski');
  });

  test('JM: unit_label sa servera, inače ista tabela kao na backendu', () {
    final n = Narudzba.fromJson(
      _json('de')..['items'][0]['unit_label'] = 'Stk.',
    );
    expect(n.stavke.single.jmZaDobavljaca('de'), 'Stk.');

    const kom = StavkaNarudzbe(
      articleId: 1,
      naziv: 'Konac',
      jm: 'kom',
      kolicina: 1,
    );
    expect(kom.jmZaDobavljaca('bs'), 'kom');
    expect(kom.jmZaDobavljaca('hr'), 'kom');
    expect(kom.jmZaDobavljaca('en'), 'pcs');
    expect(kom.jmZaDobavljaca('ru'), 'шт.');
    expect(oznakaJedinice('m2', 'bs'), 'm²');
    expect(oznakaJedinice('m3', 'de'), 'm³');
    expect(oznakaJedinice('h', 'de'), 'Std.');
    expect(oznakaJedinice('t', 'tr'), 'ton');
    expect(oznakaJedinice('kg', 'it'), 'kg');
    expect(oznakaJedinice('pkg', 'it'), 'conf.');
  });

  for (final jezik in ['ru', 'tr', 'de', 'bs']) {
    test('PDF na jeziku $jezik se pravi', () async {
      final n = Narudzba.fromJson(
        _json(
          jezik,
          prevod: jezik == 'ru' ? 'Уважаемые господа,' : 'Sayın yetkili,',
          naziv: jezik == 'ru' ? 'Холст 220 см' : 'Kanvas 220cm',
        ),
      );
      final pdf = await napraviNarudzbaPdf(narudzba: n);
      expect(pdf.length, greaterThan(1000));
    });
  }
}
