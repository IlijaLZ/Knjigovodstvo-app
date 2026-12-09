import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/company.dart';
import '../models/otpremnica.dart';
import 'pdf_zajednicko.dart';

// PDF otpremnice (A4, uspravno): zaglavlje firme, kupac, otpremljeni
// proizvodi sa cijenama i potpisi.

Future<Uint8List> napraviOtpremnicuPdf({
  required Otpremnica otpremnica,
  Company? firma,
  PdfPageFormat format = PdfPageFormat.a4,
}) async {
  final broj = otpremnica.broj.trim();
  final stavke = otpremnica.stavke;

  final doc = pw.Document(
    title: 'Otpremnica $broj',
    author: firma?.name,
    theme: await pdfTema(),
  );

  doc.addPage(
    pdfStranica(
      format: format,
      naslovNastavka: 'Otpremnica $broj',
      build: (context) => [
        pdfZaglavlje(
          firma: firma,
          naslov: 'OTPREMNICA',
          podnaslov: broj.isEmpty ? 'gotovih proizvoda' : 'br. $broj',
        ),
        pw.SizedBox(height: 18),
        pdfPodaci([
          ('Datum', pdfDatum(otpremnica.datum)),
          ('Broj otpremnice', broj.isEmpty ? '—' : broj),
          ('Kupac', otpremnica.kupac ?? '—'),
          ('Izdaje', otpremnica.izvor?.naziv ?? 'Magacin gotovih proizvoda'),
          ('Status', otpremnica.jeIzdat ? 'Izdata' : 'Nacrt'),
        ]),
        pw.SizedBox(height: 18),
        _tabela(stavke),
        pw.SizedBox(height: 8),
        pdfUkupno('Ukupno', pdfIznos(otpremnica.ukupno)),
        pw.SizedBox(height: 48),
        pdfPotpisi([
          ('Izdao', otpremnica.izdao),
          ('Primio', null),
          ('Odobrio', otpremnica.potpisao),
        ]),
      ],
    ),
  );

  return doc.save();
}

const List<PdfKolona> _kolone = [
  ('R.br.', 0.6, false),
  ('ID', 1.0, false),
  ('Proizvod', 3.6, false),
  ('JM', 0.7, false),
  ('Količina', 1.2, true),
  ('Cijena', 1.3, true),
  ('Iznos', 1.4, true),
];

pw.Widget _tabela(List<StavkaOtpremnice> stavke) {
  if (stavke.isEmpty) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: pdfLinija, width: 0.7),
      ),
      child: pw.Text(
        'Otpremnica nema stavki.',
        style: const pw.TextStyle(fontSize: 9, color: pdfPriguseno),
      ),
    );
  }

  return pdfTabela(_kolone, [
    for (var i = 0; i < stavke.length; i++)
      pw.TableRow(
        children: [
          pdfCelija('${i + 1}.', _kolone[0], boja: pdfPriguseno),
          pdfCelija('${stavke[i].articleId}', _kolone[1]),
          pdfCelija(stavke[i].naziv, _kolone[2], bold: true),
          pdfCelija(stavke[i].jm, _kolone[3]),
          pdfCelija(pdfKolicina(stavke[i].kolicina), _kolone[4], bold: true),
          pdfCelija(pdfIznos(stavke[i].cijena), _kolone[5]),
          pdfCelija(pdfIznos(stavke[i].iznos), _kolone[6], bold: true),
        ],
      ),
  ]);
}
