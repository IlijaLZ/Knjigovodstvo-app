import 'work_order.dart';

// Predajnica: gotovi proizvodi predati iz proizvodnje u magacin gotovih
// proizvoda. Izdavanjem se materijal (normativ × količina) skida sa
// magacina proizvodnje u toku, a proizvodi se dodaju u magacin gotovih
// proizvoda. Statusi su isti kao kod radnog naloga (draft / issued).

double? _broj(Object? value) =>
    value == null ? null : double.tryParse(value.toString());

DateTime? _datum(Object? value) =>
    value == null ? null : DateTime.tryParse(value.toString());

class Predajnica {
  final int id;
  final String status;
  final DateTime? datum;
  final String broj;
  final String? izdao;
  final String? potpisao;
  final Skladiste? izvor;
  final Skladiste? odrediste;
  final int? _brojStavki;

  // Vrijednost predatih proizvoda (utrošeni materijal); poznata tek kad je
  // predajnica izdata.
  final double? vrijednost;
  final DateTime? izdatU;
  final DateTime? obrisan;

  // Proizvodi sa materijalima; lista ih ne vraća, samo prikaz/izmjena.
  // Oblik je isti kao stavke trebovanja radnog naloga.
  final List<StavkaTrebovanja> stavke;

  const Predajnica({
    required this.id,
    required this.status,
    this.datum,
    required this.broj,
    this.izdao,
    this.potpisao,
    this.izvor,
    this.odrediste,
    int? brojStavki,
    this.vrijednost,
    this.izdatU,
    this.obrisan,
    this.stavke = const [],
  }) : _brojStavki = brojStavki;

  factory Predajnica.fromJson(Map<String, dynamic> json) {
    final izvor = json['source_warehouse'] as Map<String, dynamic>?;
    final odrediste = json['destination_warehouse'] as Map<String, dynamic>?;
    final stavke = json['items'] as List? ?? const [];

    return Predajnica(
      id: json['id'] as int,
      status: json['status'] as String,
      datum: _datum(json['date']),
      broj: json['receipt_number'] as String? ?? '',
      izdao: json['issued_by'] as String?,
      potpisao: json['signed_by'] as String?,
      izvor: izvor == null ? null : Skladiste.fromJson(izvor),
      odrediste: odrediste == null ? null : Skladiste.fromJson(odrediste),
      brojStavki: json['items_count'] as int?,
      vrijednost: _broj(json['total_value']),
      izdatU: _datum(json['issued_at']),
      obrisan: _datum(json['deleted_at']),
      stavke: stavke
          .map((e) => StavkaTrebovanja.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  bool get jeIzdat => status == statusIzdat;

  bool get jeObrisan => obrisan != null;

  int get brojStavki => _brojStavki ?? stavke.length;
}
