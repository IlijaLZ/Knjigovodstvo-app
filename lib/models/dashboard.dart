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

  // Ukupna vrijednost stanja (server šalje string sa 2 decimale).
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

class PregledPocetne {
  // Sva skladišta firme, po `warehouse_id`.
  final List<SkladisteNaPocetnoj> skladista;
  final SazetakDokumenata<RadniNalog> radniNalozi;
  final SazetakDokumenata<Kalkulacija> kalkulacije;
  final int dobavljaci;
  final int kupci;

  // Isti broj kao `meta.total` na /articles/low-stock.
  final int niskeZalihe;

  const PregledPocetne({
    required this.skladista,
    required this.radniNalozi,
    required this.kalkulacije,
    required this.dobavljaci,
    required this.kupci,
    required this.niskeZalihe,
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
    );
  }
}
