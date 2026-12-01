import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/company.dart';
import '../models/narudzba.dart';
import '../widgets/bogati_tekst/bogati_dokument.dart';
import 'pdf_zajednicko.dart';

// PDF narudžbe dobavljaču (A4, uspravno): zaglavlje firme, dobavljač,
// tabela artikala sa količinama i tekst poruke. Oznake, nazivi artikala i
// poruka su na jeziku narudžbe (kao PDF koji je dobavljač dobio).

// Oznake u PDF-u po jeziku: naslov, podnaslov, "br.", datum, dobavljač,
// e-mail, R.br., šifra, artikal, JM, količina, poruka.
typedef _Oznake = (
  String naslov,
  String podnaslov,
  String br,
  String datum,
  String dobavljac,
  String email,
  String rb,
  String sifra,
  String artikal,
  String jm,
  String kolicina,
  String poruka,
);

const Map<String, _Oznake> _oznake = {
  'bs': (
    'NARUDŽBA',
    'repromaterijala',
    'br.',
    'Datum',
    'Dobavljač',
    'E-mail',
    'R.br.',
    'Šifra',
    'Artikal',
    'JM',
    'Količina',
    'PORUKA',
  ),
  'hr': (
    'NARUDŽBA',
    'repromaterijala',
    'br.',
    'Datum',
    'Dobavljač',
    'E-mail',
    'R.br.',
    'Šifra',
    'Artikl',
    'JM',
    'Količina',
    'PORUKA',
  ),
  'sr': (
    'NARUDŽBA',
    'repromaterijala',
    'br.',
    'Datum',
    'Dobavljač',
    'E-mail',
    'R.br.',
    'Šifra',
    'Artikal',
    'JM',
    'Količina',
    'PORUKA',
  ),
  'sl': (
    'NAROČILO',
    'materiala',
    'št.',
    'Datum',
    'Dobavitelj',
    'E-pošta',
    'Zap.',
    'Šifra',
    'Artikel',
    'EM',
    'Količina',
    'SPOROČILO',
  ),
  'en': (
    'PURCHASE ORDER',
    'materials',
    'no.',
    'Date',
    'Supplier',
    'E-mail',
    'No.',
    'Code',
    'Item',
    'Unit',
    'Quantity',
    'MESSAGE',
  ),
  'de': (
    'BESTELLUNG',
    'Material',
    'Nr.',
    'Datum',
    'Lieferant',
    'E-Mail',
    'Pos.',
    'Art.-Nr.',
    'Artikel',
    'ME',
    'Menge',
    'NACHRICHT',
  ),
  'it': (
    'ORDINE',
    'materiali',
    'n.',
    'Data',
    'Fornitore',
    'E-mail',
    'N.',
    'Codice',
    'Articolo',
    'UM',
    'Quantità',
    'MESSAGGIO',
  ),
  'tr': (
    'SİPARİŞ',
    'malzeme',
    'no.',
    'Tarih',
    'Tedarikçi',
    'E-posta',
    'Sıra',
    'Kod',
    'Ürün',
    'Birim',
    'Miktar',
    'MESAJ',
  ),
  'ru': (
    'ЗАКАЗ',
    'материалов',
    '№',
    'Дата',
    'Поставщик',
    'E-mail',
    '№',
    'Код',
    'Товар',
    'Ед.',
    'Количество',
    'СООБЩЕНИЕ',
  ),
};

Future<Uint8List> napraviNarudzbaPdf({
  required Narudzba narudzba,
  Company? firma,
  PdfPageFormat format = PdfPageFormat.a4,
}) async {
  final o = _oznake[narudzba.jezik] ?? _oznake['bs']!;
  final broj = narudzba.broj ?? '';
  // Turski İ se ne spušta ispravno sa toLowerCase.
  final naslov = narudzba.jezik == 'tr'
      ? 'Sipariş'
      : o.$1[0] + o.$1.substring(1).toLowerCase();
  final poruka = narudzba.dokumentZaDobavljaca;
  final doc = pw.Document(
    title: broj.isEmpty ? naslov : '$naslov $broj',
    author: firma?.name,
    theme: await pdfTema(),
  );

  doc.addPage(
    pdfStranica(
      format: format,
      naslovNastavka: broj.isEmpty ? naslov : '$naslov ${o.$3} $broj',
      build: (context) => [
        pdfZaglavlje(
          firma: firma,
          naslov: o.$1,
          podnaslov: broj.isEmpty ? o.$2 : '${o.$3} $broj',
        ),
        pw.SizedBox(height: 18),
        pdfPodaci([
          (
            o.$4,
            pdfDatum(narudzba.poslano ?? narudzba.datum ?? DateTime.now()),
          ),
          (o.$5, narudzba.dobavljac.isEmpty ? '—' : narudzba.dobavljac),
          (o.$6, narudzba.email.isEmpty ? '—' : narudzba.email),
        ]),
        pw.SizedBox(height: 18),
        _tabela(narudzba.stavke, o, narudzba.jezik),
        if (!poruka.jePrazan) ...[
          pw.SizedBox(height: 20),
          pw.Text(
            o.$12,
            style: const pw.TextStyle(
              fontSize: 7,
              color: pdfPriguseno,
              letterSpacing: 0.6,
            ),
          ),
          pw.SizedBox(height: 6),
          ..._poruka(poruka),
        ],
      ],
    ),
  );

  return doc.save();
}

pw.Widget _tabela(List<StavkaNarudzbe> stavke, _Oznake o, String jezik) {
  final List<PdfKolona> kolone = [
    (o.$7, 0.6, false),
    (o.$8, 1.0, false),
    (o.$9, 4.5, false),
    (o.$10, 0.8, false),
    (o.$11, 1.4, true),
  ];
  final redovi = <pw.TableRow>[
    for (var i = 0; i < stavke.length; i++)
      pw.TableRow(
        children: [
          pdfCelija('${i + 1}.', kolone[0], boja: pdfPriguseno),
          pdfCelija(
            stavke[i].sifra ?? '#${stavke[i].articleId}',
            kolone[1],
            boja: pdfPriguseno,
          ),
          pdfCelija(stavke[i].nazivZaDobavljaca, kolone[2]),
          pdfCelija(stavke[i].jmZaDobavljaca(jezik), kolone[3]),
          pdfCelija(pdfKolicina(stavke[i].kolicina), kolone[4], bold: true),
        ],
      ),
  ];
  return pdfTabela(kolone, redovi);
}

// Formatirana poruka: naslovi, citati, liste i stilovi slova. Kurziv se
// prikazuje uspravno jer fontovi aplikacije nemaju kurzivnu varijantu.
List<pw.Widget> _poruka(BogatiDokument d) {
  pw.TextSpan spanovi(List<DioTeksta> dijelovi, pw.TextStyle osnova) =>
      pw.TextSpan(
        style: osnova,
        children: [
          for (final dio in dijelovi)
            pw.TextSpan(
              text: dio.tekst,
              style: pw.TextStyle(
                fontWeight: dio.stil.podebljano ? pw.FontWeight.bold : null,
                color: dio.stil.boja == null
                    ? null
                    : PdfColor.fromInt(dio.stil.boja!),
                background: dio.stil.pozadina == null
                    ? null
                    : pw.BoxDecoration(
                        color: PdfColor.fromInt(dio.stil.pozadina!),
                      ),
                decoration: pw.TextDecoration.combine([
                  if (dio.stil.podvuceno) pw.TextDecoration.underline,
                  if (dio.stil.precrtano) pw.TextDecoration.lineThrough,
                ]),
              ),
            ),
        ],
      );

  const obican = pw.TextStyle(fontSize: 10, lineSpacing: 2, color: pdfTekst);
  final widgeti = <pw.Widget>[];
  for (final r in d.redovi) {
    final tekst = r.tekst;
    final prefiks = prefiksListe(tekst);
    if (tekst.isEmpty) {
      widgeti.add(pw.SizedBox(height: 8));
    } else if (prefiks != null) {
      widgeti.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 6, bottom: 2),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: 16,
                child: pw.Text(
                  prefiks.trim(),
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: pdfAkcent,
                  ),
                ),
              ),
              pw.Expanded(
                child: pw.RichText(
                  text: spanovi(r.bez(prefiks.length), obican),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      switch (r.blok) {
        case VrstaBloka.naslov:
          widgeti.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6, bottom: 3),
              child: pw.RichText(
                text: spanovi(
                  r.dijelovi,
                  pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor.fromInt(0xFF0A3238),
                  ),
                ),
              ),
            ),
          );
        case VrstaBloka.podnaslov:
          widgeti.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 5, bottom: 2),
              child: pw.RichText(
                text: spanovi(
                  r.dijelovi,
                  pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: pdfAkcent,
                  ),
                ),
              ),
            ),
          );
        case VrstaBloka.citat:
          widgeti.add(
            pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 3),
              padding: const pw.EdgeInsets.fromLTRB(10, 4, 8, 4),
              decoration: const pw.BoxDecoration(
                color: pdfGrupa,
                border: pw.Border(
                  left: pw.BorderSide(color: pdfMint, width: 2.5),
                ),
              ),
              child: pw.RichText(
                text: spanovi(
                  r.dijelovi,
                  obican.copyWith(color: const PdfColor.fromInt(0xFF475569)),
                ),
              ),
            ),
          );
        case VrstaBloka.obican:
          widgeti.add(pw.RichText(text: spanovi(r.dijelovi, obican)));
      }
    }
  }
  return widgeti;
}
