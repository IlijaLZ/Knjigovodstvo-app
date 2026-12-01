import 'dart:convert';

import '../widgets/bogati_tekst/bogati_dokument.dart';
import 'article.dart';

// Narudžba repromaterijala koja se mejlom šalje dobavljaču.
// API: /companies/{company}/purchase-orders.

const String statusNarudzbePoslana = 'sent';
const String statusNarudzbeNaCekanju = 'queued';
const String statusNarudzbeGreska = 'failed';

// Jezici na kojima se narudžba šalje (PDF, naslov i tekst mejla).
// Crnogorski ide sa kodom 'bs': backend za bs/sr/hr ne prevodi, pa
// dobavljač dobija tekst tačno kako je napisan. Ostale jezike prevodi
// backend.
const String jezikPodrazumijevani = 'bs';

const List<(String, String)> jeziciNarudzbe = [
  ('bs', 'Crnogorski'),
  ('sl', 'Slovenački'),
  ('en', 'Engleski'),
  ('de', 'Njemački'),
  ('it', 'Italijanski'),
  ('tr', 'Turski'),
  ('ru', 'Ruski'),
];

// Stare narudžbe mogu imati sr/hr; i one su bez prevoda.
const Map<String, String> _ostaliJezici = {'sr': 'Srpski', 'hr': 'Hrvatski'};

String nazivJezika(String kod) =>
    jeziciNarudzbe.where((j) => j.$1 == kod).firstOrNull?.$2 ??
    _ostaliJezici[kod] ??
    kod.toUpperCase();

// Jezik koji postoji u padajućem meniju (sr/hr i nepoznati -> crnogorski).
String jezikZaIzbor(String? kod) =>
    jeziciNarudzbe.any((j) => j.$1 == kod) ? kod! : jezikPodrazumijevani;

bool jezikSePrevodi(String kod) => !const {'bs', 'sr', 'hr'}.contains(kod);

// Oznake jedinica mjere na jeziku narudžbe, iste kao na backendu
// (unit_label). Koriste se kad server oznaku ne vrati (npr. PDF prije
// slanja na crnogorskom, kad se pregled prevoda ne poziva).
const Map<String, Map<String, String>> _oznakeJedinica = {
  'pcs': {
    'bs': 'kom',
    'sl': 'kos',
    'en': 'pcs',
    'de': 'Stk.',
    'it': 'pz',
    'tr': 'adet',
    'ru': 'шт.',
  },
  'pkg': {
    'bs': 'pak',
    'sl': 'pak',
    'en': 'pkg',
    'de': 'Pkg.',
    'it': 'conf.',
    'tr': 'paket',
    'ru': 'уп.',
  },
  'kg': {'ru': 'кг'},
  'g': {'ru': 'г'},
  't': {'tr': 'ton', 'ru': 'т'},
  'l': {'tr': 'lt', 'ru': 'л'},
  'ml': {'ru': 'мл'},
  'm': {'ru': 'м'},
  'm2': {'bs': 'm²', 'ru': 'м²'},
  'm3': {'bs': 'm³', 'ru': 'м³'},
  'h': {'de': 'Std.', 'tr': 'saat', 'ru': 'ч'},
};

// Oznaka jedinice (šifra iz API-ja: pcs, kg, m2…) na jeziku narudžbe.
// sr i hr su kao bs; m² i m³ su sa eksponentom na svim jezicima.
String oznakaJedinice(String sifra, String jezik) {
  final j = const {'sr', 'hr'}.contains(jezik) ? 'bs' : jezik;
  final oznake = _oznakeJedinica[sifra];
  return oznake?[j] ??
      switch (sifra) {
        'm2' => 'm²',
        'm3' => 'm³',
        _ => oznake?['bs'] ?? sifra,
      };
}

double _broj(Object? v) => v == null ? 0 : double.tryParse(v.toString()) ?? 0;

// Jedna stavka: artikal repromaterijala i naručena količina. Naziv i JM
// server preuzima od artikla i vraća za prikaz.
class StavkaNarudzbe {
  final int? id;
  final int articleId;
  final String naziv;
  // Naziv na jeziku narudžbe (null za bs/sr/hr).
  final String? prevedenNaziv;
  // Jedinica mjere na jeziku narudžbe (unit_label sa servera).
  final String? oznakaJm;
  final String? sifra;
  final String jm;
  final double kolicina;

  const StavkaNarudzbe({
    this.id,
    required this.articleId,
    required this.naziv,
    this.prevedenNaziv,
    this.oznakaJm,
    this.sifra,
    required this.jm,
    required this.kolicina,
  });

  factory StavkaNarudzbe.fromJson(Map<String, dynamic> json) => StavkaNarudzbe(
    id: json['id'] as int?,
    articleId: json['article_id'] as int,
    naziv: json['name'] as String? ?? '',
    prevedenNaziv: json['translated_name'] as String?,
    oznakaJm: json['unit_label'] as String?,
    sifra: json['article_code'] as String?,
    jm: jmIzApi(json['unit_of_measure'] as String? ?? ''),
    kolicina: _broj(json['quantity']),
  );

  String get nazivZaDobavljaca => prevedenNaziv ?? naziv;

  // JM kako je vidi dobavljač: oznaka sa servera ili ista tabela lokalno.
  String jmZaDobavljaca(String jezik) =>
      oznakaJm ?? oznakaJedinice(jmZaApi(jm), jezik);

  Map<String, dynamic> toJson() => {
    'article_id': articleId,
    'quantity': kolicina,
  };
}

class Narudzba {
  final int? id;
  final String? broj;
  final int? supplierId;
  final String dobavljac;
  final String email;
  final String tekst;
  final String jezik;
  // Poruka koju je dobavljač dobio (null za bs/sr/hr).
  final String? prevedenTekst;
  // Formatirana poruka; za stare narudžbe pravi se iz običnog teksta.
  final BogatiDokument? _dokument;
  final String status;
  final String? greska;
  final DateTime? datum;
  final DateTime? poslano;
  final String? poslao;
  // Naslov mejla iz pregleda prevoda (pravi naslov ima i broj narudžbe).
  final String? naslovMejla;
  final int _brojStavki;
  final List<StavkaNarudzbe> stavke;

  const Narudzba({
    this.id,
    this.broj,
    this.supplierId,
    required this.dobavljac,
    required this.email,
    required this.tekst,
    this.jezik = jezikPodrazumijevani,
    this.prevedenTekst,
    BogatiDokument? dokument,
    this.status = statusNarudzbePoslana,
    this.greska,
    this.datum,
    this.poslano,
    this.poslao,
    this.naslovMejla,
    int? brojStavki,
    this.stavke = const [],
  }) : _brojStavki = brojStavki ?? stavke.length,
       _dokument = dokument;

  BogatiDokument get dokument => _dokument ?? BogatiDokument.izTeksta(tekst);

  factory Narudzba.fromJson(Map<String, dynamic> json) {
    final stavke = json['items'] as List?;
    return Narudzba(
      id: json['id'] as int?,
      broj: json['number']?.toString(),
      supplierId: json['supplier_id'] as int?,
      dobavljac: json['supplier_name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      tekst: json['message'] as String? ?? '',
      jezik: json['language'] as String? ?? jezikPodrazumijevani,
      prevedenTekst: json['translated_message'] as String?,
      dokument: _dokumentIz(json['message_document']),
      status: json['status'] as String? ?? statusNarudzbePoslana,
      greska: json['error_message'] as String?,
      datum: DateTime.tryParse(json['created_at'] as String? ?? '')?.toLocal(),
      poslano: DateTime.tryParse(json['sent_at'] as String? ?? '')?.toLocal(),
      poslao: json['created_by'] as String?,
      brojStavki: json['items_count'] as int?,
      stavke: stavke == null
          ? const []
          : stavke
                .map((e) => StavkaNarudzbe.fromJson(e as Map<String, dynamic>))
                .toList(),
    );
  }

  static BogatiDokument? _dokumentIz(Object? v) {
    try {
      final zapis = v is String ? jsonDecode(v) : v;
      return zapis is List || zapis is Map
          ? BogatiDokument.fromJson(zapis)
          : null;
    } catch (_) {
      return null;
    }
  }

  int get brojStavki => _brojStavki;

  bool get imaPrevod => prevedenTekst != null && prevedenTekst!.isNotEmpty;

  // Poruka kako ju je dobavljač dobio: prevod je običan tekst.
  BogatiDokument get dokumentZaDobavljaca =>
      imaPrevod ? BogatiDokument.izTeksta(prevedenTekst!) : dokument;

  bool get jePoslana => status == statusNarudzbePoslana;
  bool get naCekanju => status == statusNarudzbeNaCekanju;
  bool get imaGresku => status == statusNarudzbeGreska;
}

// Prevod narudžbe prije slanja (POST .../purchase-orders/preview): ništa se
// ne snima. Pri slanju istog teksta i jezika dobavljač dobija ovaj prevod.
class PregledPrevoda {
  final String jezik;
  final String naslov;
  final String? prevedenTekst;
  final List<StavkaNarudzbe> stavke;

  const PregledPrevoda({
    required this.jezik,
    required this.naslov,
    this.prevedenTekst,
    this.stavke = const [],
  });

  factory PregledPrevoda.fromJson(Map<String, dynamic> json) => PregledPrevoda(
    jezik: json['language'] as String? ?? jezikPodrazumijevani,
    naslov: json['subject'] as String? ?? '',
    prevedenTekst: json['translated_message'] as String?,
    stavke: [
      for (final s in (json['items'] as List? ?? const []))
        StavkaNarudzbe.fromJson(s as Map<String, dynamic>),
    ],
  );
}
