import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/widgets/bogati_tekst/bogati_dokument.dart';
import 'package:knjigovodstvo_app/widgets/bogati_tekst/bogati_kontroler.dart';

// Kucanje kao u TextField-u: tekst se mijenja preko value.
void _kucaj(BogatiKontroler k, String tekst) {
  final sel = k.selection;
  final p = sel.isValid ? sel.start : k.text.length;
  final kraj = sel.isValid ? sel.end : k.text.length;
  k.value = TextEditingValue(
    text: k.text.replaceRange(p, kraj, tekst),
    selection: TextSelection.collapsed(offset: p + tekst.length),
  );
}

void _kursor(BogatiKontroler k, int offset) =>
    k.selection = TextSelection.collapsed(offset: offset);

void main() {
  test('otkucan tekst nasljeđuje stil prethodnog znaka', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('ab'));
    k.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
    k.prebaciPodebljano();
    _kursor(k, 2);
    _kucaj(k, 'c');

    final red = k.dokument.redovi.single;
    expect(red.tekst, 'abc');
    expect(red.dijelovi.single.stil.podebljano, isTrue);
  });

  test('dugme bez selekcije važi za sljedeće otkucane znakove', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('ab'));
    _kursor(k, 2);
    k.prebaciKurziv();
    _kucaj(k, 'X');

    final dijelovi = k.dokument.redovi.single.dijelovi;
    expect(dijelovi.map((d) => d.tekst), ['ab', 'X']);
    expect(dijelovi.last.stil.kurziv, isTrue);
    expect(dijelovi.first.stil.kurziv, isFalse);
  });

  test('brisanje usred teksta čuva stilove ostalih znakova', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('abcd'));
    k.selection = const TextSelection(baseOffset: 2, extentOffset: 4);
    k.postaviBoju(0xFFDC2626);
    // Briše "b".
    k.value = const TextEditingValue(
      text: 'acd',
      selection: TextSelection.collapsed(offset: 1),
    );

    final dijelovi = k.dokument.redovi.single.dijelovi;
    expect(dijelovi.map((d) => d.tekst), ['a', 'cd']);
    expect(dijelovi.last.stil.boja, 0xFFDC2626);
  });

  test('Enter u listi nastavlja listu, Enter u praznoj stavci je završava', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('• prvi'));
    _kursor(k, k.text.length);
    _kucaj(k, '\n');
    expect(k.text, '• prvi\n• ');

    _kucaj(k, '\n');
    expect(k.text, '• prvi\n');
    expect(k.selection.start, k.text.length);
  });

  test('numerisana lista broji dalje', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('1. a'));
    _kursor(k, k.text.length);
    _kucaj(k, '\n');
    expect(k.text, '1. a\n2. ');
  });

  test('lista se uključuje i isključuje na izabranim redovima', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('a\nb\nc'));
    k.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    k.prebaciListu(numerisana: true);
    expect(k.text, '1. a\n2. b\n3. c');
    expect(k.jeLista(numerisana: true), isTrue);

    k.prebaciListu(numerisana: true);
    expect(k.text, 'a\nb\nc');
  });

  test('Enter na kraju naslova daje običan red', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izPredloska('# Naslov'));
    _kursor(k, k.text.length);
    _kucaj(k, '\n');
    _kucaj(k, 'tekst');

    final redovi = k.dokument.redovi;
    expect(redovi[0].blok, VrstaBloka.naslov);
    expect(redovi[1].blok, VrstaBloka.obican);
    expect(redovi[1].tekst, 'tekst');
  });

  test('poništavanje vraća i formatiranje', () {
    final k = BogatiKontroler(dokument: BogatiDokument.izTeksta('abc'));
    k.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    k.prebaciPodebljano();
    expect(k.dokument.redovi.single.dijelovi.single.stil.podebljano, isTrue);

    k.ponisti();
    expect(k.dokument.redovi.single.dijelovi.single.stil.podebljano, isFalse);

    k.ponovi();
    expect(k.dokument.redovi.single.dijelovi.single.stil.podebljano, isTrue);
  });

  test('ubacivanje teksta sa novim redovima pomjera blokove', () {
    final k = BogatiKontroler(
      dokument: BogatiDokument.izPredloska('prvi\n## drugi'),
    );
    _kursor(k, 4);
    k.ubaci('\n• x\n• y');

    final redovi = k.dokument.redovi;
    expect(redovi.map((r) => r.tekst), ['prvi', '• x', '• y', 'drugi']);
    expect(redovi.last.blok, VrstaBloka.podnaslov);
  });

  test('JSON zapis se vraća u isti dokument', () {
    final d = BogatiDokument.izPredloska('# Naslov\nobičan **jako**\n> citat');
    final nazad = BogatiDokument.fromJson(d.toJson());
    expect(nazad.obicanTekst, d.obicanTekst);
    expect(nazad.redovi.map((r) => r.blok), d.redovi.map((r) => r.blok));
    expect(nazad.redovi[1].dijelovi.last.stil.podebljano, isTrue);
  });

  test('message_document: lista redova u obliku koji traži backend', () {
    final d = BogatiDokument([
      const BogatiRed([DioTeksta('Naslov')], VrstaBloka.naslov),
      const BogatiRed([]),
      const BogatiRed([
        DioTeksta('Nova cijena '),
        DioTeksta(
          '4,60 €',
          StilZnaka(podebljano: true, boja: 0xFFDC2626, pozadina: 0xFFFEF3C7),
        ),
      ]),
    ]);
    expect(d.toJson(), [
      {
        'block': 'h1',
        'runs': [
          {'text': 'Naslov'},
        ],
      },
      {'runs': <Map<String, dynamic>>[]},
      {
        'runs': [
          {'text': 'Nova cijena '},
          {'text': '4,60 €', 'b': true, 'c': '#DC2626', 'bg': '#FEF3C7'},
        ],
      },
    ]);
  });

  test('stari zapis {"v": 1, "lines": …} se i dalje čita', () {
    final d = BogatiDokument.fromJson({
      'v': 1,
      'lines': [
        {
          'block': 'quote',
          'runs': [
            {'t': 'citat', 'b': true},
          ],
        },
      ],
    });
    expect(d.redovi.single.blok, VrstaBloka.citat);
    expect(d.redovi.single.tekst, 'citat');
    expect(d.redovi.single.dijelovi.single.stil.podebljano, isTrue);
  });

  test('HTML za mejl: naslovi, liste, stilovi i escape', () {
    final d = BogatiDokument([
      const BogatiRed([DioTeksta('Naslov')], VrstaBloka.naslov),
      const BogatiRed([
        DioTeksta('a < b & '),
        DioTeksta('jako', StilZnaka(podebljano: true, boja: 0xFFDC2626)),
      ]),
      const BogatiRed([DioTeksta('• prvi')]),
      const BogatiRed([DioTeksta('• drugi')]),
      const BogatiRed([]),
      const BogatiRed([DioTeksta('3. treći')]),
    ]);
    final html = d.toHtml();
    expect(html, contains('<h2'));
    expect(html, contains('a &lt; b &amp; '));
    expect(
      html,
      contains('<span style="color:#DC2626"><strong>jako</strong></span>'),
    );
    expect(html, contains('<li>prvi</li><li>drugi</li></ul>'));
    expect(html, contains('<div><br></div>'));
    expect(html, contains('start="3"'));
  });
}
