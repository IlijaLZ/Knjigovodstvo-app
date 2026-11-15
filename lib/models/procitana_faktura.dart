// Faktura pročitana iz PDF-a ili fotografije:
// POST /companies/{company}/purchase-calculations/parse-invoice.
// Server ništa ne snima; podaci služe samo za popunjavanje forme kalkulacije.
// Polja koja AI nije našao su null (u formi ostaju prazna, ne 0).

double? _broj(Object? v) => v == null ? null : double.tryParse('$v');

DateTime? _datum(Object? v) => v is String ? DateTime.tryParse(v) : null;

String? _tekst(Object? v) {
  final t = v?.toString().trim() ?? '';
  return t.isEmpty ? null : t;
}

List<String> _lista(Object? v) =>
    v is List ? [for (final e in v) '$e'] : const [];

// Kako je server prepoznao artikal stavke (article_match).
const prepoznatPoSifriDobavljaca = 'supplier_code';
const prepoznatPoSifri = 'code';
// Po nazivu: nesigurno, korisnik treba da potvrdi.
const prepoznatPoNazivu = 'name';

// Kodovi upozorenja sa servera.
const upozorenjeDuplikat = 'duplicate_invoice';
const upozorenjeNesigurno = 'uncertain';
const upozorenjeNepoznataJm = 'unit_unknown';

// Upozorenja koja se korisniku ne prikazuju kao tekst: nesigurna polja se
// označavaju žutim, a JM bira sam artikal (nepoznata JM sa fakture nije
// bitna za kalkulaciju).
const _skrivenaUpozorenja = {upozorenjeNesigurno, upozorenjeNepoznataJm};

class UpozorenjeFakture {
  final String kod;
  final String poruka;

  const UpozorenjeFakture({required this.kod, required this.poruka});

  factory UpozorenjeFakture.fromJson(Object? json) {
    if (json is Map) {
      return UpozorenjeFakture(
        kod: '${json['code'] ?? ''}',
        poruka: '${json['message'] ?? ''}',
      );
    }
    return UpozorenjeFakture(kod: '', poruka: '$json');
  }

  bool get zaPrikaz => poruka.isNotEmpty && !_skrivenaUpozorenja.contains(kod);

  static List<UpozorenjeFakture> lista(Object? v) =>
      v is List ? v.map(UpozorenjeFakture.fromJson).toList() : const [];
}

class ProcitanaStavka {
  final int? redniBroj;
  final String? sifraDobavljaca;
  // Naziv preveden na bosanski (isti kao na fakturi ako je na našem jeziku).
  final String? naziv;
  // Naziv tačno kako piše na fakturi.
  final String? originalniNaziv;
  final String? jmNaFakturi;
  final String? jm;
  final double? kolicina;
  final double? cijenaPrijeRabata;
  final double rabat;
  // Fakturna cijena nakon rabata (ide u kalkulaciju).
  final double? fakturnaCijena;
  final double? iznos;
  final int? articleId;
  // supplier_code | code | name, null ako artikal nije pronađen.
  final String? prepoznatPo;
  final List<String> nesigurno;
  final List<UpozorenjeFakture> upozorenja;

  const ProcitanaStavka({
    this.redniBroj,
    this.sifraDobavljaca,
    this.naziv,
    this.originalniNaziv,
    this.jmNaFakturi,
    this.jm,
    this.kolicina,
    this.cijenaPrijeRabata,
    this.rabat = 0,
    this.fakturnaCijena,
    this.iznos,
    this.articleId,
    this.prepoznatPo,
    this.nesigurno = const [],
    this.upozorenja = const [],
  });

  factory ProcitanaStavka.fromJson(Map<String, dynamic> json) =>
      ProcitanaStavka(
        redniBroj: (json['line'] as num?)?.toInt(),
        sifraDobavljaca: _tekst(json['supplier_code']),
        naziv: _tekst(json['name']),
        originalniNaziv: _tekst(json['original_name']),
        jmNaFakturi: _tekst(json['unit_of_measure']),
        jm: _tekst(json['unit_code']),
        kolicina: _broj(json['quantity']),
        cijenaPrijeRabata: _broj(json['list_price']),
        rabat: _broj(json['discount_percent']) ?? 0,
        fakturnaCijena: _broj(json['invoice_price']),
        iznos: _broj(json['invoice_value']),
        articleId: (json['article_id'] as num?)?.toInt(),
        prepoznatPo: _tekst(json['article_match']),
        nesigurno: _lista(json['uncertain']),
        upozorenja: UpozorenjeFakture.lista(json['warnings']),
      );

  bool nesigurnoPolje(String polje) => nesigurno.contains(polje);

  // Naziv sa fakture, ako se razlikuje od prevedenog.
  String? get drugiNaziv {
    final o = originalniNaziv;
    if (o == null || o.toLowerCase() == (naziv ?? '').toLowerCase()) {
      return null;
    }
    return o;
  }

  bool get prepoznatPoNazivuArtikla =>
      articleId != null && prepoznatPo == prepoznatPoNazivu;
}

class ProcitanaFaktura {
  final String? dobavljacNaziv;
  final String? dobavljacPib;
  final String? dobavljacPdv;
  final String? dobavljacAdresa;
  final int? supplierId;
  final String? brojFakture;
  final DateTime? datum;
  final DateTime? datumPrometa;
  final String? valuta;
  final double prevoz;
  final double spedicija;
  final double carina;
  final double? ukupnoBezPdv;
  final double? pdv;
  final double? ukupnoSaPdv;
  final List<String> nesigurno;
  final List<ProcitanaStavka> stavke;
  final List<UpozorenjeFakture> upozorenja;
  final List<String> napomene;

  const ProcitanaFaktura({
    this.dobavljacNaziv,
    this.dobavljacPib,
    this.dobavljacPdv,
    this.dobavljacAdresa,
    this.supplierId,
    this.brojFakture,
    this.datum,
    this.datumPrometa,
    this.valuta,
    this.prevoz = 0,
    this.spedicija = 0,
    this.carina = 0,
    this.ukupnoBezPdv,
    this.pdv,
    this.ukupnoSaPdv,
    this.nesigurno = const [],
    this.stavke = const [],
    this.upozorenja = const [],
    this.napomene = const [],
  });

  factory ProcitanaFaktura.fromJson(Map<String, dynamic> json) {
    final d = (json['data'] ?? json) as Map<String, dynamic>;
    final dobavljac = d['supplier'] is Map
        ? (d['supplier'] as Map).cast<String, dynamic>()
        : const <String, dynamic>{};
    return ProcitanaFaktura(
      dobavljacNaziv: _tekst(dobavljac['name']),
      dobavljacPib: _tekst(dobavljac['tax_id']),
      dobavljacPdv: _tekst(dobavljac['vat_number']),
      dobavljacAdresa: _tekst(dobavljac['address']),
      supplierId: (dobavljac['supplier_id'] as num?)?.toInt(),
      brojFakture: _tekst(d['invoice_number']),
      datum: _datum(d['date']),
      datumPrometa: _datum(d['delivery_date']),
      valuta: _tekst(d['currency']),
      prevoz: _broj(d['transport_cost']) ?? 0,
      spedicija: _broj(d['forwarding_cost']) ?? 0,
      carina: _broj(d['customs_cost']) ?? 0,
      ukupnoBezPdv: _broj(d['total_without_vat']),
      pdv: _broj(d['vat']),
      ukupnoSaPdv: _broj(d['total_with_vat']),
      nesigurno: _lista(d['uncertain']),
      stavke: [
        for (final s in (d['items'] as List? ?? const []))
          if (s is Map) ProcitanaStavka.fromJson(s.cast<String, dynamic>()),
      ],
      upozorenja: UpozorenjeFakture.lista(d['warnings']),
      napomene: _lista(d['notes']),
    );
  }

  bool get duplikat => upozorenja.any((u) => u.kod == upozorenjeDuplikat);

  bool nesigurnoPolje(String polje) => nesigurno.contains(polje);
}
