import 'work_order.dart';
import '../utils/zaokruzivanje.dart';

// Kartica artikla: GET /companies/{company}/articles/{article}/stock-card.
// Svaki red je jedna promjena na zalihi (ulaz/izlaz) sa saldom nakon nje.

double _broj(Object? value) =>
    value == null ? 0 : double.tryParse(value.toString()) ?? 0;

class PromjenaKartice {
  final int id;
  final DateTime? datum;
  final String vrsta;
  final Skladiste? skladiste;
  final String? vrstaDokumenta;
  final int? dokumentId;
  final String? brojDokumenta;
  final double ulaz;
  final double izlaz;
  final double cijena;
  final double vrijednostUlaz;
  final double vrijednostIzlaz;
  final double saldoKolicina;
  final double saldoVrijednost;

  const PromjenaKartice({
    required this.id,
    this.datum,
    required this.vrsta,
    this.skladiste,
    this.vrstaDokumenta,
    this.dokumentId,
    this.brojDokumenta,
    required this.ulaz,
    required this.izlaz,
    required this.cijena,
    required this.vrijednostUlaz,
    required this.vrijednostIzlaz,
    required this.saldoKolicina,
    required this.saldoVrijednost,
  });

  factory PromjenaKartice.fromJson(Map<String, dynamic> json) {
    final skladiste = json['warehouse'] as Map<String, dynamic>?;

    return PromjenaKartice(
      id: json['id'] as int,
      datum: DateTime.tryParse(json['date'] as String? ?? ''),
      vrsta: json['type'] as String? ?? '',
      skladiste: skladiste == null ? null : Skladiste.fromJson(skladiste),
      vrstaDokumenta: json['document_type'] as String?,
      dokumentId: json['document_id'] as int?,
      brojDokumenta: json['document_number'] as String?,
      ulaz: _broj(json['quantity_in']),
      izlaz: _broj(json['quantity_out']),
      cijena: _broj(json['price']),
      vrijednostUlaz: _broj(json['value_in']),
      vrijednostIzlaz: _broj(json['value_out']),
      saldoKolicina: _broj(json['balance_quantity']),
      saldoVrijednost: _broj(json['balance_value']),
    );
  }

  // Kolona "Prosječna nabavna":
  //  - izlaz (trebovanje, predajnica, otpremnica): `price` sa servera, cijena
  //    po kojoj je izlaz vrednovan (value_out = quantity_out × price);
  //  - ulaz: prosjek poslije promjene, balance_value / balance_quantity sa
  //    servera, odsječeno na 3 decimale (277,075 / 10 = 27,707). Kad je zaliha 0,
  //    prikazuje se `price`.
  double get prosjecnaCijena {
    if (izlaz > 0 || saldoKolicina == 0) return cijena;
    return odsijeci3(saldoVrijednost / saldoKolicina);
  }

  // Naziv promjene za prikaz (šifarnik "Vrsta promjene na zalihi").
  String get nazivDokumenta => nazivVrstePromjene(vrsta);
}

// Server šalje vrstu promjene na engleskom (snake_case); prikazuje se srpski.
String nazivVrstePromjene(String vrsta) => switch (vrsta) {
  'purchase_receipt' => 'Kalkulacija (ulaz)',
  'requisition_issue' || 'work_order_issue' => 'Trebovanje (izlaz)',
  'production_receipt' ||
  'work_order_receipt' => 'Trebovanje (ulaz u proizvodnju)',
  // Predajnica: materijal izlazi iz proizvodnje, proizvod ulazi u magacin.
  'production_consumption' ||
  'production_receipt_issue' => 'Predajnica (utrošak materijala)',
  'finished_goods_receipt' ||
  'production_receipt_receipt' => 'Predajnica (ulaz gotovih proizvoda)',
  'delivery_issue' || 'delivery_note_issue' => 'Otpremnica (izlaz)',
  'opening_balance' => 'Početno stanje',
  'adjustment' || 'stock_adjustment' => 'Korekcija stanja',
  'inventory' || 'stocktake' => 'Popis',
  'return' || 'customer_return' => 'Povrat',
  'supplier_return' => 'Povrat dobavljaču',
  'transfer_in' => 'Prenos (ulaz)',
  'transfer_out' => 'Prenos (izlaz)',
  'write_off' => 'Otpis',
  _ => _naslovIz(vrsta),
};

// Nepoznata vrsta: barem bez donjih crta ("some_type" -> "Some type").
String _naslovIz(String vrsta) {
  final tekst = vrsta.replaceAll('_', ' ').trim();
  if (tekst.isEmpty) return 'Promjena na zalihi';
  return tekst[0].toUpperCase() + tekst.substring(1);
}

// Stanje kartice na dan (meta.opening_balance / meta.closing_balance).
// datum je null kod završnog stanja bez date_to (trenutno stanje).
class StanjeKartice {
  final DateTime? datum;
  final double kolicina;
  final double vrijednost;

  const StanjeKartice({
    this.datum,
    required this.kolicina,
    required this.vrijednost,
  });

  static StanjeKartice? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return StanjeKartice(
      datum: DateTime.tryParse(json['date'] as String? ?? ''),
      kolicina: _broj(json['quantity']),
      vrijednost: _broj(json['value']),
    );
  }

  // Prosječna nabavna cijena stanja (0 kad nema zalihe).
  double get prosjecnaCijena =>
      kolicina == 0 ? 0 : odsijeci3(vrijednost / kolicina);
}

// Jedna stranica kartice sa podacima iz `meta` paginacije.
class StranicaKartice {
  final List<PromjenaKartice> promjene;
  final int stranica;
  final int zadnjaStranica;
  final int ukupno;
  final int? od;
  final int? doBroja;

  // Stanje prije date_from (null bez date_from).
  final StanjeKartice? pocetnoStanje;

  // Stanje na kraju dana date_to; bez date_to trenutno stanje.
  final StanjeKartice? zavrsnoStanje;

  StranicaKartice({
    required this.promjene,
    required this.stranica,
    required this.zadnjaStranica,
    required this.ukupno,
    this.od,
    this.doBroja,
    this.pocetnoStanje,
    this.zavrsnoStanje,
  });
}

// Saldo redova: vrijednosti (value_in, value_out, balance_value) i količinski
// saldo (balance_quantity) dolaze sa servera i ne preračunavaju se, jer
// server računa sa punim prosjekom (bez zaokruživanja cijene).
// Vraća promjene i stanje nakon zadnje promjene (za prenos na sljedeću
// stranicu); bez promjena ostaje [pocetak].
(List<PromjenaKartice>, (double, double)) tekuciSaldo(
  List<PromjenaKartice> promjene,
  (double, double) pocetak,
) {
  if (promjene.isEmpty) return (promjene, pocetak);
  final zadnja = promjene.last;
  return (promjene, (zadnja.saldoKolicina, zadnja.saldoVrijednost));
}
