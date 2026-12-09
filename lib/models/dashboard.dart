import 'purchase_calculation.dart';
import 'work_order.dart';

// Podaci za početnu stranu (GET /companies/{company}/dashboard).

int _cijeli(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

// Sažetak jednog skladišta firme.
class SkladisteNaPocetnoj {
  final int id;
  final String naziv;
  final String tip;

  // Broj artikala sa količinom većom od 0.
  final int brojArtikala;

  // Ukupna vrijednost stanja (server šalje string sa 3 decimale).
  final double vrijednost;

  const SkladisteNaPocetnoj({
    required this.id,
    required this.naziv,
    required this.tip,
    required this.brojArtikala,
    required this.vrijednost,
  });

  factory SkladisteNaPocetnoj.fromJson(Map<String, dynamic> json) {
    return SkladisteNaPocetnoj(
      id: _cijeli(json['warehouse_id']),
      naziv: json['warehouse_name'] as String? ?? '',
      tip: json['warehouse_type'] as String? ?? '',
      brojArtikala: _cijeli(json['articles_count']),
      vrijednost: double.tryParse('${json['total_value']}') ?? 0,
    );
  }
}

// Ukupan broj, broj nacrta i zadnjih 5 dokumenata jedne vrste.
class SazetakDokumenata<T> {
  final int ukupno;
  final int nacrti;
  final List<T> zadnji;

  const SazetakDokumenata({
    required this.ukupno,
    required this.nacrti,
    required this.zadnji,
  });

  factory SazetakDokumenata.fromJson(
    Map<String, dynamic>? json,
    T Function(Map<String, dynamic>) element,
  ) {
    final j = json ?? const <String, dynamic>{};
    return SazetakDokumenata(
      ukupno: _cijeli(j['total']),
      nacrti: _cijeli(j['drafts']),
      zadnji: ((j['latest'] as List?) ?? const [])
          .map((e) => element(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// Prihod, rashod i poslovni rezultat za period (tekuća poslovna godina).
// Prihod: prodajna vrijednost izdatih otpremnica. Rashod: nabavna vrijednost
// (po prosječnoj cijeni) proizvoda otpremljenih tim otpremnicama.
class FinansijePocetne {
  final double prihod;
  final double rashod;
  final double rezultat;
  final DateTime? od;
  final DateTime? doDatuma;

  const FinansijePocetne({
    required this.prihod,
    required this.rashod,
    required this.rezultat,
    this.od,
    this.doDatuma,
  });

  factory FinansijePocetne.fromJson(Map<String, dynamic> json) {
    final prihod = double.tryParse('${json['revenue']}') ?? 0;
    final rashod = double.tryParse('${json['expenses']}') ?? 0;
    return FinansijePocetne(
      prihod: prihod,
      rashod: rashod,
      rezultat: double.tryParse('${json['result']}') ?? prihod - rashod,
      od: DateTime.tryParse('${json['date_from']}'),
      doDatuma: DateTime.tryParse('${json['date_to']}'),
    );
  }
}

class PregledPocetne {
  // Sva skladišta firme, po `warehouse_id`.
  final List<SkladisteNaPocetnoj> skladista;
  final SazetakDokumenata<RadniNalog> radniNalozi;
  final SazetakDokumenata<Kalkulacija> kalkulacije;
  final int dobavljaci;
  final int kupci;

  // Isti broj kao `meta.total` na /articles/low-stock.
  final int niskeZalihe;

  // Null dok server ne vrati `finances`.
  final FinansijePocetne? finansije;

  const PregledPocetne({
    required this.skladista,
    required this.radniNalozi,
    required this.kalkulacije,
    required this.dobavljaci,
    required this.kupci,
    required this.niskeZalihe,
    this.finansije,
  });

  factory PregledPocetne.fromJson(Map<String, dynamic> json) {
    return PregledPocetne(
      skladista: ((json['warehouses'] as List?) ?? const [])
          .map((e) => SkladisteNaPocetnoj.fromJson(e as Map<String, dynamic>))
          .toList(),
      radniNalozi: SazetakDokumenata.fromJson(
        json['work_orders'] as Map<String, dynamic>?,
        RadniNalog.fromJson,
      ),
      kalkulacije: SazetakDokumenata.fromJson(
        json['purchase_calculations'] as Map<String, dynamic>?,
        Kalkulacija.fromJson,
      ),
      dobavljaci: _cijeli(json['suppliers_count']),
      kupci: _cijeli(json['customers_count']),
      niskeZalihe: _cijeli(json['low_stock_count']),
      finansije: json['finances'] is Map<String, dynamic>
          ? FinansijePocetne.fromJson(json['finances'] as Map<String, dynamic>)
          : null,
    );
  }
}
