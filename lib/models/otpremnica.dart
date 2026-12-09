import 'article.dart';
import 'work_order.dart';

// Otpremnica: gotovi proizvodi otpremljeni kupcu. Izdavanjem se proizvodi
// skidaju sa magacina gotovih proizvoda (po prosječnoj cijeni), a prodajna
// vrijednost ulazi u prihod. Statusi su isti kao kod radnog naloga.

double? _broj(Object? value) =>
    value == null ? null : double.tryParse(value.toString());

DateTime? _datum(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString());

class StavkaOtpremnice {
  final int id;
  final int articleId;
  final String sifra;
  final String naziv;
  final String jm;
  final double kolicina;

  // Prodajna cijena po jedinici mjere.
  final double cijena;

  // Nabavna vrijednost (prosječna cijena × količina); tek kad je izdata.
  final double? vrijednostKostanja;

  const StavkaOtpremnice({
    required this.id,
    required this.articleId,
    required this.sifra,
    required this.naziv,
    required this.jm,
    required this.kolicina,
    required this.cijena,
    this.vrijednostKostanja,
  });

  factory StavkaOtpremnice.fromJson(Map<String, dynamic> json) {
    return StavkaOtpremnice(
      id: json['id'] as int,
      articleId: json['article_id'] as int,
      sifra: json['article_code'] as String? ?? '',
      naziv: json['article_name'] as String,
      jm: jmIzApi(json['unit_of_measure'] as String),
      kolicina: _broj(json['quantity']) ?? 0,
      cijena: _broj(json['price']) ?? 0,
      vrijednostKostanja: _broj(json['cost_value']),
    );
  }

  double get iznos => kolicina * cijena;
}

class Otpremnica {
  final int id;
  final String status;
  final DateTime? datum;
  final int? customerId;
  final String? kupac;
  final String broj;
  final String? izdao;
  final String? potpisao;
  final Skladiste? izvor;
  final int? _brojStavki;
  final double? _ukupno;
  final DateTime? izdatU;
  final DateTime? obrisan;

  // Lista ih ne vraća, samo prikaz/izmjena.
  final List<StavkaOtpremnice> stavke;

  const Otpremnica({
    required this.id,
    required this.status,
    this.datum,
    this.customerId,
    this.kupac,
    required this.broj,
    this.izdao,
    this.potpisao,
    this.izvor,
    int? brojStavki,
    double? ukupno,
    this.izdatU,
    this.obrisan,
    this.stavke = const [],
  }) : _brojStavki = brojStavki,
       _ukupno = ukupno;

  factory Otpremnica.fromJson(Map<String, dynamic> json) {
    final izvor = json['source_warehouse'] as Map<String, dynamic>?;
    final stavke = json['items'] as List? ?? const [];

    return Otpremnica(
      id: json['id'] as int,
      status: json['status'] as String,
      datum: _datum(json['date']),
      customerId: json['customer_id'] as int?,
      kupac: json['customer_name'] as String?,
      broj: json['delivery_number'] as String? ?? '',
      izdao: json['issued_by'] as String?,
      potpisao: json['signed_by'] as String?,
      izvor: izvor == null ? null : Skladiste.fromJson(izvor),
      brojStavki: json['items_count'] as int?,
      ukupno: _broj(json['total_value']),
      izdatU: _datum(json['issued_at']),
      obrisan: _datum(json['deleted_at']),
      stavke: stavke
          .map((e) => StavkaOtpremnice.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  bool get jeIzdat => status == statusIzdat;

  bool get jeObrisan => obrisan != null;

  int get brojStavki => _brojStavki ?? stavke.length;

  // Prodajna vrijednost otpremnice.
  double get ukupno => _ukupno ?? stavke.fold(0, (s, st) => s + st.iznos);
}

// Stavka koja se šalje pri kreiranju/izmjeni otpremnice.
class StavkaOtpremniceZaApi {
  final int articleId;
  final double kolicina;
  final double cijena;

  const StavkaOtpremniceZaApi({
    required this.articleId,
    required this.kolicina,
    required this.cijena,
  });

  Map<String, dynamic> toJson() => {
    'article_id': articleId,
    'quantity': kolicina,
    'price': cijena,
  };
}
