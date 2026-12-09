import 'package:flutter/material.dart';

import '../../../models/article.dart';
import '../../../models/auth_models.dart';
import '../../../models/partner.dart';
import '../../../models/procitana_faktura.dart';
import '../../../services/articles_service.dart';
import '../../../widgets/magacin_ui.dart';
import 'package:knjigovodstvo_app/utils/zaokruzivanje.dart';

// Pregled fakture pročitane iz PDF-a/fotografije prije preuzimanja u
// kalkulaciju: podaci zaglavlja, upozorenja servera, napomene AI-ja i
// stavke. Nesigurno pročitana polja su žuta; stavke bez prepoznatog artikla
// korisnik povezuje ručno. Ništa se ne snima: rezultat samo popunjava formu.

const _zuta = Color(0xFFFEF3C7);
const _zutaOkvir = Color(0xFFF59E0B);
const _zutaTekst = Color(0xFF92400E);

// Nazivi polja iz `uncertain` za prikaz korisniku.
const _naziviPolja = {
  'quantity': 'količina',
  'list_price': 'cijena',
  'discount_percent': 'rabat',
  'invoice_price': 'cijena nakon rabata',
  'invoice_value': 'iznos',
  'unit_of_measure': 'JM',
  'unit_code': 'JM',
  'supplier_code': 'šifra',
  'name': 'naziv',
  'invoice_number': 'broj fakture',
  'date': 'datum',
  'delivery_date': 'datum prometa',
  'transport_cost': 'prevoz',
  'forwarding_cost': 'špedicija',
  'customs_cost': 'carina',
  'total_without_vat': 'ukupno bez PDV-a',
  'vat': 'PDV',
  'total_with_vat': 'ukupno sa PDV-om',
};

String nazivPolja(String polje) =>
    _naziviPolja[polje] ??
    (polje.startsWith('supplier') ? 'dobavljač' : polje.replaceAll('_', ' '));

String _iznos(double? v) {
  if (v == null) return '—';
  final dijelovi = tacanBroj(v.abs()).split('.');
  final cijeli = dijelovi[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '${v < 0 ? '-' : ''}$cijeli,${dijelovi[1]}';
}

String _kol(double? v) {
  if (v == null) return '—';
  var t = v.toStringAsFixed(4);
  t = t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return t.replaceAll('.', ',');
}

String _datum(DateTime? d) {
  if (d == null) return '—';
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  return '$dd.$mm.${d.year}.';
}

// Artikal, količina i cijena koje korisnik izabere za stavku fakture.
class IzborStavke {
  final Artikal artikal;
  final double kolicina;
  final double cijena;

  const IzborStavke(this.artikal, this.kolicina, this.cijena);
}

// Stavka spremna za kalkulaciju.
class PreuzetaStavka {
  final Artikal artikal;
  final double kolicina;
  final double cijena;
  final String? sifraDobavljaca;
  final List<String> zaProvjeru;

  const PreuzetaStavka({
    required this.artikal,
    required this.kolicina,
    required this.cijena,
    this.sifraDobavljaca,
    this.zaProvjeru = const [],
  });
}

class RezultatFakture {
  final ProcitanaFaktura faktura;
  final List<PreuzetaStavka> stavke;
  // Dobavljač iz šifarnika (pronađen ili upravo kreiran iz fakture); null ako
  // ga korisnik treba izabrati u formi.
  final Partner? dobavljac;

  const RezultatFakture(this.faktura, this.stavke, {this.dobavljac});
}

// Šta korisnik treba provjeriti na stavci: upozorenja servera i nesigurno
// pročitana polja.
List<String> zaProvjeruStavke(
  ProcitanaStavka s, {
  bool artikalPotvrdjen = true,
}) => [
  if (!artikalPotvrdjen)
    'Artikal je prepoznat po nazivu, provjerite da li je ispravan.',
  for (final u in s.upozorenja)
    if (u.zaPrikaz) u.poruka,
  if (s.nesigurno.isNotEmpty)
    'Nesigurno pročitano: ${s.nesigurno.map(nazivPolja).toSet().join(', ')}',
];

class PregledFaktureDialog extends StatefulWidget {
  final int firmaId;
  final ProcitanaFaktura faktura;
  final String nazivFajla;
  final List<Partner> dobavljaci;

  // Otvara izbor artikla za stavku (sa pročitanom količinom i cijenom).
  final Future<IzborStavke?> Function(
    ProcitanaStavka stavka,
    IzborStavke? trenutni,
  )
  izaberiArtikal;

  // Kreira dobavljača iz podataka sa fakture (naziv, PIB, PDV, adresa) kad
  // ga nema u šifarniku. null: dugme se ne prikazuje.
  final Future<Partner> Function(ProcitanaFaktura faktura)? kreirajDobavljaca;

  const PregledFaktureDialog({
    super.key,
    required this.firmaId,
    required this.faktura,
    required this.nazivFajla,
    required this.dobavljaci,
    required this.izaberiArtikal,
    this.kreirajDobavljaca,
  });

  @override
  State<PregledFaktureDialog> createState() => _PregledFaktureDialogState();
}

class _PregledFaktureDialogState extends State<PregledFaktureDialog> {
  final ArticlesService _artikli = ArticlesService();

  late final List<Artikal?> _artikal;
  late final List<double?> _kolicina;
  late final List<double?> _cijena;
  late final List<bool> _ukljucena;
  // Artikal prepoznat po nazivu korisnik treba da potvrdi.
  late final List<bool> _potvrdjen;
  bool _ucitavanjeArtikala = true;

  // Dobavljač iz šifarnika: pronađen po fakturi ili kreiran dugmetom.
  Partner? _dobavljac;
  bool _kreiranjeDobavljaca = false;
  String? _greskaDobavljaca;

  List<ProcitanaStavka> get _stavke => widget.faktura.stavke;

  @override
  void initState() {
    super.initState();
    final n = _stavke.length;
    _artikal = List.filled(n, null);
    _kolicina = [for (final s in _stavke) s.kolicina];
    _cijena = [for (final s in _stavke) s.fakturnaCijena];
    _ukljucena = List.filled(n, true);
    _potvrdjen = [for (final s in _stavke) !s.prepoznatPoNazivuArtikla];
    _dobavljac = widget.dobavljaci
        .where((d) => d.id == widget.faktura.supplierId)
        .firstOrNull;
    _ucitajArtikle();
  }

  Future<void> _kreirajDobavljaca() async {
    final kreiraj = widget.kreirajDobavljaca;
    if (kreiraj == null || _kreiranjeDobavljaca) return;
    setState(() {
      _kreiranjeDobavljaca = true;
      _greskaDobavljaca = null;
    });
    try {
      final novi = await kreiraj(widget.faktura);
      if (mounted) setState(() => _dobavljac = novi);
    } on ApiException catch (e) {
      if (mounted) setState(() => _greskaDobavljaca = e.message);
    } catch (e) {
      debugPrint('Kreiranje dobavljača nije uspjelo: $e');
      if (mounted) {
        setState(() => _greskaDobavljaca = 'Dobavljač se ne može kreirati.');
      }
    } finally {
      if (mounted) setState(() => _kreiranjeDobavljaca = false);
    }
  }

  // Podaci prepoznatih artikala (šifra, naziv, JM) — server vraća samo id.
  Future<void> _ucitajArtikle() async {
    final idjevi = {
      for (final s in _stavke)
        if (s.articleId != null) s.articleId!,
    };
    final poId = <int, Artikal>{};
    await Future.wait(
      idjevi.map((id) async {
        try {
          poId[id] = await _artikli.fetchArticle(widget.firmaId, id);
        } catch (_) {
          // Artikal se ne može učitati: korisnik ga bira ručno.
        }
      }),
    );
    if (!mounted) return;
    setState(() {
      for (var i = 0; i < _stavke.length; i++) {
        final id = _stavke[i].articleId;
        if (id != null) _artikal[i] = poId[id];
      }
      _ucitavanjeArtikala = false;
    });
  }

  bool _spremna(int i) =>
      _artikal[i] != null && (_kolicina[i] ?? 0) > 0 && _cijena[i] != null;

  int get _brojZaPreuzimanje => [
    for (var i = 0; i < _stavke.length; i++)
      if (_ukljucena[i] && _spremna(i)) i,
  ].length;

  Future<void> _izaberi(int i) async {
    final a = _artikal[i];
    final trenutni = a == null || _kolicina[i] == null || _cijena[i] == null
        ? null
        : IzborStavke(a, _kolicina[i]!, _cijena[i]!);
    final izbor = await widget.izaberiArtikal(_stavke[i], trenutni);
    if (izbor == null || !mounted) return;
    setState(() {
      _artikal[i] = izbor.artikal;
      _kolicina[i] = izbor.kolicina;
      _cijena[i] = izbor.cijena;
      _ukljucena[i] = true;
      _potvrdjen[i] = true;
    });
  }

  void _preuzmi() {
    Navigator.of(context).pop(
      RezultatFakture(widget.faktura, dobavljac: _dobavljac, [
        for (var i = 0; i < _stavke.length; i++)
          if (_ukljucena[i] && _spremna(i))
            PreuzetaStavka(
              artikal: _artikal[i]!,
              kolicina: _kolicina[i]!,
              cijena: _cijena[i]!,
              sifraDobavljaca: _stavke[i].sifraDobavljaca,
              zaProvjeru: zaProvjeruStavke(
                _stavke[i],
                artikalPotvrdjen: _potvrdjen[i],
              ),
            ),
      ]),
    );
  }

  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final velicina = MediaQuery.sizeOf(context);
    final usko = velicina.width < 640;

    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.all(usko ? 12 : 32),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 920,
          maxHeight: velicina.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _naslov(),
            const Divider(height: 1, color: MagacinBoje.linija),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(usko ? 14 : 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.faktura.duplikat) ...[
                      _duplikat(),
                      const SizedBox(height: 14),
                    ],
                    _zaglavlje(usko),
                    ..._upozorenja(),
                    ..._napomene(),
                    const SizedBox(height: 18),
                    _naslovStavki(),
                    const SizedBox(height: 10),
                    if (_stavke.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Na fakturi nisu pronađene stavke.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: MagacinBoje.priguseno),
                        ),
                      )
                    else
                      for (var i = 0; i < _stavke.length; i++) _stavka(i),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: MagacinBoje.linija),
            _podnozje(usko),
          ],
        ),
      ),
    );
  }

  Widget _naslov() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 18, 12, 16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: akcentSvijetlo,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.document_scanner_rounded,
              color: akcentAplikacije,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pročitana faktura',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.naslov,
                  ),
                ),
                Text(
                  widget.nazivFajla,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: MagacinBoje.priguseno,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Zatvori',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
            color: MagacinBoje.priguseno,
          ),
        ],
      ),
    );
  }

  Widget _duplikat() {
    final poruka = widget.faktura.upozorenja
        .firstWhere((u) => u.kod == upozorenjeDuplikat)
        .poruka;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MagacinBoje.crvenaSvijetlo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MagacinBoje.crvena.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.copy_all_rounded, color: MagacinBoje.crvena),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ova faktura je već unesena',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.crvena,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  poruka.isEmpty
                      ? 'Kalkulacija za ovu fakturu već postoji (može biti i '
                            'obrisana).'
                      : poruka,
                  style: const TextStyle(
                    fontSize: 13,
                    color: MagacinBoje.naslov,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _podatak(String oznaka, String vrijednost, {bool nesigurno = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: nesigurno ? _zuta : MagacinBoje.pozadina,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: nesigurno ? _zutaOkvir : MagacinBoje.linijaSvijetla,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  oznaka.toUpperCase(),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w700,
                    color: nesigurno ? _zutaTekst : MagacinBoje.priguseno,
                  ),
                ),
              ),
              if (nesigurno) ...[
                const SizedBox(width: 4),
                const Tooltip(
                  message: 'Nesigurno pročitano, provjerite',
                  child: Icon(Icons.help_rounded, size: 13, color: _zutaOkvir),
                ),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Text(
            vrijednost,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: MagacinBoje.naslov,
            ),
          ),
        ],
      ),
    );
  }

  Widget _zaglavlje(bool usko) {
    final f = widget.faktura;
    bool nes(String polje) => f.nesigurnoPolje(polje);
    final nadjen = _dobavljac;
    final mozeKreirati =
        widget.kreirajDobavljaca != null && f.dobavljacNaziv != null;
    final valuta = f.valuta == null ? '' : ' ${f.valuta}';

    final dobavljac = nadjen != null
        ? _podatak(
            'Dobavljač',
            nadjen.naziv,
            nesigurno: f.nesigurno.any((p) => p.startsWith('supplier')),
          )
        : Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MagacinBoje.narandzastaSvijetlo,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: MagacinBoje.narandzasta.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mozeKreirati
                      ? 'DOBAVLJAČ NIJE U ŠIFARNIKU'
                      : 'DOBAVLJAČ NIJE PRONAĐEN — IZABERITE GA U FORMI',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.narandzasta,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    f.dobavljacNaziv ?? 'Naziv nije pročitan',
                    if (f.dobavljacPib != null) 'PIB ${f.dobavljacPib}',
                    if (f.dobavljacPdv != null) 'PDV ${f.dobavljacPdv}',
                    if (f.dobavljacAdresa != null) f.dobavljacAdresa!,
                  ].join(' · '),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: MagacinBoje.naslov,
                  ),
                ),
                if (mozeKreirati) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: _kreiranjeDobavljaca
                            ? null
                            : _kreirajDobavljaca,
                        style: FilledButton.styleFrom(
                          backgroundColor: MagacinBoje.narandzasta,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: _kreiranjeDobavljaca
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.person_add_alt_1_rounded,
                                size: 18,
                              ),
                        label: const Text('Dodaj kao dobavljača'),
                      ),
                      const Text(
                        'ili ga izaberite u formi',
                        style: TextStyle(
                          fontSize: 12,
                          color: MagacinBoje.priguseno,
                        ),
                      ),
                    ],
                  ),
                ],
                if (_greskaDobavljaca != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _greskaDobavljaca!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          );

    final troskovi = [
      if (f.prevoz > 0) 'prevoz ${_iznos(f.prevoz)}',
      if (f.spedicija > 0) 'špedicija ${_iznos(f.spedicija)}',
      if (f.carina > 0) 'carina ${_iznos(f.carina)}',
    ];

    final polja = [
      _podatak(
        'Broj fakture',
        f.brojFakture ?? '—',
        nesigurno: nes('invoice_number'),
      ),
      _podatak('Datum', _datum(f.datum), nesigurno: nes('date')),
      _podatak(
        'Datum prometa',
        _datum(f.datumPrometa),
        nesigurno: nes('delivery_date'),
      ),
      _podatak(
        'Zavisni troškovi',
        troskovi.isEmpty ? 'nema' : troskovi.join(', '),
        nesigurno:
            nes('transport_cost') ||
            nes('forwarding_cost') ||
            nes('customs_cost'),
      ),
      _podatak(
        'Ukupno bez PDV-a',
        '${_iznos(f.ukupnoBezPdv)}$valuta',
        nesigurno: nes('total_without_vat'),
      ),
      _podatak(
        'Ukupno sa PDV-om',
        '${_iznos(f.ukupnoSaPdv)}$valuta',
        nesigurno: nes('total_with_vat') || nes('vat'),
      ),
    ];

    final kolone = usko ? 2 : 3;
    final redovi = <Widget>[];
    for (var i = 0; i < polja.length; i += kolone) {
      final red = polja.skip(i).take(kolone).toList();
      redovi.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < kolone; j++) ...[
                if (j > 0) const SizedBox(width: 8),
                Expanded(child: j < red.length ? red[j] : const SizedBox()),
              ],
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [dobavljac, ...redovi],
    );
  }

  // Upozorenja na nivou fakture (bez duplikata, on je gore istaknut).
  List<Widget> _upozorenja() {
    final lista = widget.faktura.upozorenja
        .where((u) => u.kod != upozorenjeDuplikat && u.zaPrikaz)
        .toList();
    if (lista.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: MagacinBoje.narandzastaSvijetlo,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final u in lista)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 17,
                      color: MagacinBoje.narandzasta,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        u.poruka,
                        style: const TextStyle(
                          fontSize: 13,
                          color: MagacinBoje.naslov,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _napomene() {
    final napomene = widget.faktura.napomene;
    if (napomene.isEmpty) return const [];
    return [
      const SizedBox(height: 10),
      Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4),
          childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          leading: const Icon(
            Icons.sticky_note_2_outlined,
            color: MagacinBoje.priguseno,
          ),
          title: Text(
            'Napomene pri čitanju (${napomene.length})',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: MagacinBoje.naslov,
            ),
          ),
          children: [
            for (final n in napomene)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '•  ',
                      style: TextStyle(color: MagacinBoje.priguseno),
                    ),
                    Expanded(
                      child: Text(
                        n,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MagacinBoje.tekst,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _naslovStavki() {
    final bezArtikla = [
      for (var i = 0; i < _stavke.length; i++)
        if (!_ucitavanjeArtikala && _artikal[i] == null) i,
    ].length;
    return Row(
      children: [
        Text(
          'Stavke (${_stavke.length})',
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: MagacinBoje.naslov,
          ),
        ),
        const SizedBox(width: 10),
        if (_ucitavanjeArtikala)
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (bezArtikla > 0)
          Flexible(
            child: Text(
              '$bezArtikla bez prepoznatog artikla',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: MagacinBoje.narandzasta,
              ),
            ),
          ),
      ],
    );
  }

  // Vrijednost stavke; žuta ako je nesigurno pročitana.
  Widget _vrijednost(String tekst, bool nesigurno, {bool jaka = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: nesigurno
          ? BoxDecoration(
              color: _zuta,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _zutaOkvir),
            )
          : null,
      child: Text(
        tekst,
        style: TextStyle(
          fontSize: 13,
          fontWeight: jaka ? FontWeight.w800 : FontWeight.w600,
          color: nesigurno ? _zutaTekst : MagacinBoje.naslov,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _stavka(int i) {
    final s = _stavke[i];
    final artikal = _artikal[i];
    final spremna = _spremna(i);
    bool nes(String p) => s.nesigurnoPolje(p);
    final upozorenja = [
      for (final u in s.upozorenja)
        if (u.zaPrikaz) u.poruka,
    ];

    final jm = s.jmNaFakturi ?? s.jm ?? '';
    final opis = [
      if (s.redniBroj != null) '${s.redniBroj}.',
      s.naziv ?? 'Naziv nije pročitan',
    ].join(' ');

    // Pročitana cijena/količina se mogu razlikovati od izabranih.
    final kolicina = _kolicina[i];
    final cijena = _cijena[i];

    return Opacity(
      opacity: _ukljucena[i] ? 1 : 0.5,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(4, 8, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: upozorenja.isNotEmpty
                ? MagacinBoje.crvena.withValues(alpha: 0.4)
                : MagacinBoje.linija,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: _ukljucena[i],
              activeColor: akcentAplikacije,
              onChanged: (v) => setState(() => _ukljucena[i] = v ?? false),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 8),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        opis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: nes('name') ? _zutaTekst : MagacinBoje.naslov,
                        ),
                      ),
                      if (s.sifraDobavljaca != null)
                        _vrijednost(s.sifraDobavljaca!, nes('supplier_code')),
                    ],
                  ),
                  if (s.drugiNaziv != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        s.drugiNaziv!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: MagacinBoje.priguseno,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      _vrijednost(
                        '${_kol(kolicina)} $jm'.trim(),
                        nes('quantity') ||
                            nes('unit_of_measure') ||
                            kolicina == null,
                      ),
                      const Text(
                        '×',
                        style: TextStyle(color: MagacinBoje.priguseno),
                      ),
                      _vrijednost(
                        _iznos(cijena),
                        nes('invoice_price') ||
                            nes('list_price') ||
                            cijena == null,
                      ),
                      if (s.rabat != 0)
                        _vrijednost(
                          '(rabat ${_kol(s.rabat)}%)',
                          nes('discount_percent'),
                        ),
                      const Text(
                        '=',
                        style: TextStyle(color: MagacinBoje.priguseno),
                      ),
                      _vrijednost(
                        _iznos(s.iznos),
                        nes('invoice_value'),
                        jaka: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _artikalStavke(i, artikal, spremna),
                  for (final u in upozorenja)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 15,
                            color: MagacinBoje.crvena,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              u,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: MagacinBoje.crvena,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _artikalStavke(int i, Artikal? artikal, bool spremna) {
    if (_ucitavanjeArtikala && _stavke[i].articleId != null) {
      return const Text(
        'Učitavam artikal…',
        style: TextStyle(fontSize: 12.5, color: MagacinBoje.priguseno),
      );
    }

    final nedostaje = [
      if (artikal == null) 'artikal nije prepoznat',
      if ((_kolicina[i] ?? 0) <= 0) 'nema količine',
      if (_cijena[i] == null) 'nema cijene',
    ];

    final potvrdi = artikal != null && !_potvrdjen[i];
    final boja = potvrdi
        ? _zutaTekst
        : (spremna ? MagacinBoje.zelena : MagacinBoje.narandzasta);

    final red = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Icon(
          potvrdi
              ? Icons.help_rounded
              : (spremna ? Icons.link_rounded : Icons.link_off_rounded),
          size: 17,
          color: potvrdi ? _zutaOkvir : boja,
        ),
        Text(
          artikal != null
              ? '${potvrdi ? 'Po nazivu: ' : ''}'
                    '${artikal.sifra} · ${artikal.naziv}'
                    '${nedostaje.isEmpty ? '' : ' — ${nedostaje.join(', ')}'}'
              : 'Artikal nije prepoznat',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: boja,
          ),
        ),
        if (potvrdi)
          TextButton.icon(
            onPressed: () => setState(() => _potvrdjen[i] = true),
            style: TextButton.styleFrom(
              foregroundColor: MagacinBoje.zelena,
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.check_rounded, size: 16),
            label: const Text('Potvrdi'),
          ),
        TextButton.icon(
          onPressed: () => _izaberi(i),
          style: TextButton.styleFrom(
            foregroundColor: akcentAplikacije,
            visualDensity: VisualDensity.compact,
          ),
          icon: Icon(
            artikal == null ? Icons.search_rounded : Icons.edit_rounded,
            size: 16,
          ),
          label: Text(artikal == null ? 'Izaberi artikal' : 'Izmijeni'),
        ),
      ],
    );

    if (!potvrdi) return red;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
      decoration: BoxDecoration(
        color: _zuta,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _zutaOkvir),
      ),
      child: red,
    );
  }

  Widget _podnozje(bool usko) {
    final broj = _brojZaPreuzimanje;
    final ukupno = _stavke.length;
    final info = Text(
      ukupno == 0
          ? ''
          : '$broj od $ukupno stavki spremno'
                '${broj < ukupno ? ' — ostale dopunite ili isključite' : ''}',
      style: const TextStyle(fontSize: 12.5, color: MagacinBoje.priguseno),
    );
    final otkazi = TextButton(
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Otkaži'),
    );
    final preuzmi = GlatkoDugme(
      tekst: broj == 0
          ? 'Preuzmi zaglavlje'
          : 'Preuzmi $broj ${broj == 1 ? 'stavku' : 'stavki'}',
      ikona: Icons.download_done_rounded,
      visina: 42,
      onTap: _ucitavanjeArtikala ? null : _preuzmi,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(usko ? 14 : 22, 12, usko ? 14 : 16, 14),
      child: usko
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 8),
                Row(
                  children: [
                    otkazi,
                    const SizedBox(width: 8),
                    Expanded(child: preuzmi),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: info),
                otkazi,
                const SizedBox(width: 8),
                preuzmi,
              ],
            ),
    );
  }
}
