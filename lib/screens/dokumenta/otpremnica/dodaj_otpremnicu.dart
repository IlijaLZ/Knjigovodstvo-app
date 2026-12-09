import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:knjigovodstvo_app/controllers/firma_controller.dart';
import 'package:knjigovodstvo_app/controllers/poslovne_godine_controller.dart';
import 'package:knjigovodstvo_app/models/article.dart';
import 'package:knjigovodstvo_app/models/auth_models.dart';
import 'package:knjigovodstvo_app/models/work_order.dart';
import 'package:knjigovodstvo_app/stampa/pdf_zajednicko.dart';
import 'package:knjigovodstvo_app/stampa/pregled_stampe.dart';
import 'package:knjigovodstvo_app/stampa/otpremnica_pdf.dart';
import 'package:knjigovodstvo_app/models/otpremnica.dart';
import 'package:knjigovodstvo_app/models/stock.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/radni_nalog/dodaj_radni_nalog.dart'
    show HoverIzbor;
import 'package:knjigovodstvo_app/services/otpremnice_service.dart';
import 'package:knjigovodstvo_app/services/purchase_calculations_service.dart';
import 'package:knjigovodstvo_app/services/stocks_service.dart';
import 'package:knjigovodstvo_app/services/work_orders_service.dart'
    show WorkOrdersService;
import 'package:knjigovodstvo_app/widgets/logo.dart';
import 'package:knjigovodstvo_app/widgets/magacin_ui.dart';
import 'package:knjigovodstvo_app/utils/zaokruzivanje.dart';

double _parse(String text) {
  return double.tryParse(text.trim().replaceAll(',', '.')) ?? 0;
}

String _format(double value) {
  return tacanBroj(value).replaceAll('.', ',');
}

// Količine normativa znaju biti male (0,007 kg) pa prikazujemo do 4 decimale
// (koliko ih vraća i API).
String _formatKolicina(double value) {
  var text = value.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return text.replaceAll('.', ',');
}

String _formatDatum(DateTime datum) {
  final d = datum.day.toString().padLeft(2, '0');
  final m = datum.month.toString().padLeft(2, '0');
  return '$d.$m.${datum.year}';
}

void _poruka(BuildContext context, String tekst) {
  final sirina = MediaQuery.sizeOf(context).width;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(tekst),
        behavior: SnackBarBehavior.floating,
        width: sirina < 480 ? null : 440,
        backgroundColor: MagacinBoje.naslov,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
}

const Color _akcent = akcentAplikacije;
const Color _akcentSvijetlo = Color(0xFFE6F4F3);
const Color _akcentTamni = Color(0xFF0B434B);
const Color _nacrt = Color(0xFFB45309);
const Color _nacrtSvijetlo = Color(0xFFFEF3C7);
const Color _izdat = Color(0xFF0369A1);
const Color _izdatSvijetlo = Color(0xFFE0F2FE);

final _decimalFormatter = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

// Jedan gotov proizvod na otpremnici: količina i prodajna cijena.
class _StavkaArtikla {
  final Artikal artikal;
  final TextEditingController kolicina;
  final TextEditingController cijena;

  // Količina na stanju magacina gotovih proizvoda kad je proizvod izabran
  // (samo za upozorenje; server provjerava stanje pri izdavanju).
  final double? naStanju;

  _StavkaArtikla({
    required this.artikal,
    required double kolicina,
    required double cijena,
    this.naStanju,
  }) : kolicina = TextEditingController(text: _formatKolicina(kolicina)),
       cijena = TextEditingController(text: _format(cijena));

  double get kol => _parse(kolicina.text);

  double get cij => _parse(cijena.text);

  double get iznos => kol * cij;

  bool get premaloNaStanju => naStanju != null && kol > naStanju!;

  StavkaOtpremniceZaApi zaApi() =>
      StavkaOtpremniceZaApi(articleId: artikal.id!, kolicina: kol, cijena: cij);

  void dispose() {
    kolicina.dispose();
    cijena.dispose();
  }
}

// Argument rute za "Kopiraj kao novu": forma se puni kupcem, potpisima i
// proizvodima postojeće otpremnice, a snima se kao nova (bez broja, sa
// današnjim datumom).
class KopijaOtpremnice {
  final int dokId;
  const KopijaOtpremnice(this.dokId);
}

// Otpremnica gotovih proizvoda kupcu. Nova (bez argumenta), izmjena
// postojeće (Get.arguments je id) ili kopija (KopijaOtpremnice). Izdata
// otpremnica se samo pregleda.
class DodajOtpremnicu extends StatefulWidget {
  const DodajOtpremnicu({super.key});

  @override
  State<DodajOtpremnicu> createState() => _DodajOtpremnicuState();
}

class _DodajOtpremnicuState extends State<DodajOtpremnicu> {
  final FirmaController _firmaController = Get.find<FirmaController>();
  final OtpremniceService _service = OtpremniceService();
  final WorkOrdersService _kupciService = WorkOrdersService();

  final datumController = TextEditingController();
  final brojController = TextEditingController();
  final izdaoController = TextEditingController();
  final potpisaoController = TextEditingController();

  final List<_StavkaArtikla> stavke = [];

  int? _firmaId;
  int? _dokId;
  Otpremnica? _dok;

  // Id otpremnice koji se kopira (dok se kopija ne snimi) i njegov broj za
  // obavještenje na vrhu forme.
  int? _kopijaOd;
  String? _kopijaBroj;

  DateTime _datum = DateTime.now();
  List<Kupac> _kupci = [];
  int? _kupacId;

  bool _ucitavanje = true;
  String? _greskaUcitavanja;
  bool _cuvanje = false;
  ApiException? _greska;

  // Upozorenja pri učitavanju otpremnice (otpale ručne izmjene, obrisan
  // proizvod); korisnik ih može zatvoriti.
  List<String> _upozorenja = [];

  // Da li je nešto snimljeno, da lista zna da se osvježi.
  bool _promijenjeno = false;

  // Otpremnica iz zaključene poslovne godine se ne može mijenjati.
  bool get _zakljucenaGodina =>
      _dok != null && PoslovneGodineController.zakljucenDatum(_dok!.datum);

  bool get _samoPregled => (_dok?.jeIzdat ?? false) || _zakljucenaGodina;

  @override
  void initState() {
    super.initState();
    _firmaId = _firmaController.izabranaFirma.value?.id;
    final argument = Get.arguments;
    _dokId = argument is int ? argument : null;
    _kopijaOd = argument is KopijaOtpremnice ? argument.dokId : null;
    datumController.text = _formatDatum(_datum);
    _ucitaj();
  }

  @override
  void dispose() {
    datumController.dispose();
    brojController.dispose();
    izdaoController.dispose();
    potpisaoController.dispose();
    for (final stavka in stavke) {
      stavka.dispose();
    }
    super.dispose();
  }

  Future<void> _ucitaj() async {
    final firmaId = _firmaId;
    if (firmaId == null) {
      setState(() {
        _ucitavanje = false;
        _greskaUcitavanja = 'Nije izabrana firma.';
      });
      return;
    }

    setState(() {
      _ucitavanje = true;
      _greskaUcitavanja = null;
    });

    try {
      final kupci = _kupciService.fetchCustomers(firmaId);
      final kopija = _kopijaOd != null;
      final izvorId = _kopijaOd ?? _dokId;
      final dok = izvorId == null
          ? null
          : await _service.fetchOtpremnica(firmaId, izvorId);
      final (noveStavke, upozorenja) = dok == null
          ? (<_StavkaArtikla>[], <String>[])
          : kopija
          ? await _stavkeZaKopiju(firmaId, dok)
          : await _stavkeIz(firmaId, dok);

      final listaKupaca = await kupci;
      if (!mounted) {
        for (final s in noveStavke) {
          s.dispose();
        }
        return;
      }

      setState(() {
        _kupci = listaKupaca;
        _upozorenja = upozorenja;
        if (dok != null) {
          kopija
              ? _postaviKopiju(dok, noveStavke)
              : _postaviDokument(dok, noveStavke);
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _greskaUcitavanja = e.message);
    } finally {
      if (mounted) setState(() => _ucitavanje = false);
    }
  }

  void _postaviDokument(Otpremnica dok, List<_StavkaArtikla> noveStavke) {
    _dok = dok;
    _dokId = dok.id;
    _datum = dok.datum ?? _datum;
    datumController.text = _formatDatum(_datum);
    brojController.text = dok.broj;
    izdaoController.text = dok.izdao ?? '';
    potpisaoController.text = dok.potpisao ?? '';
    _kupacId = dok.customerId;

    // Obrisan kupac se ne vraća u listi, ali ostaje vidljiv na otpremnici.
    if (_kupacId != null && !_kupci.any((k) => k.id == _kupacId)) {
      _kupci = [
        Kupac(id: _kupacId!, naziv: dok.kupac ?? 'Kupac #$_kupacId'),
        ..._kupci,
      ];
    }

    _zamijeniStavke(noveStavke);
  }

  void _zamijeniStavke(List<_StavkaArtikla> noveStavke) {
    for (final stavka in stavke) {
      stavka.dispose();
    }
    stavke
      ..clear()
      ..addAll(noveStavke);
  }

  // Kopija: otpremnica još ne postoji na serveru. Broj se unosi ponovo (mora biti
  // jedinstven), datum je današnji.
  void _postaviKopiju(Otpremnica izvor, List<_StavkaArtikla> noveStavke) {
    _dok = null;
    _dokId = null;
    _kopijaBroj = izvor.broj;
    _datum = DateTime.now();
    datumController.text = _formatDatum(_datum);
    brojController.clear();
    izdaoController.text = izvor.izdao ?? '';
    potpisaoController.text = izvor.potpisao ?? '';

    final kupacId = izvor.customerId;
    final kupacPostoji = _kupci.any((k) => k.id == kupacId);
    _kupacId = kupacPostoji ? kupacId : null;
    if (kupacId != null && !kupacPostoji) {
      _upozorenja = [
        ..._upozorenja,
        'Kupac ${izvor.kupac ?? '#$kupacId'} više ne postoji u šifarniku. '
            'Izaberite kupca za novu otpremnicu.',
      ];
    }

    _zamijeniStavke(noveStavke);
  }

  // Proizvodi, količine i cijene za kopiju.
  Future<(List<_StavkaArtikla>, List<String>)> _stavkeZaKopiju(
    int firmaId,
    Otpremnica izvor,
  ) async => (_stavkeOd(izvor), <String>[]);

  // Iz pregleda (izdat ili zaključen otpremnica) forma prelazi u kopiju.
  void _kopirajKaoNovi() {
    final izvor = _dokId;
    if (izvor == null || _cuvanje) return;
    setState(() {
      _kopijaOd = izvor;
      _greska = null;
      _upozorenja = [];
    });
    _ucitaj();
  }

  Future<(List<_StavkaArtikla>, List<String>)> _stavkeIz(
    int firmaId,
    Otpremnica dok,
  ) async => (_stavkeOd(dok), <String>[]);

  List<_StavkaArtikla> _stavkeOd(Otpremnica o) => [
    for (final s in o.stavke)
      _StavkaArtikla(
        artikal: Artikal(
          id: s.articleId,
          tip: tipGotovProizvod,
          sifra: s.sifra,
          naziv: s.naziv,
          jm: s.jm,
        ),
        kolicina: s.kolicina,
        cijena: s.cijena,
      ),
  ];

  Future<void> _izaberiDatum() async {
    if (_samoPregled) return;

    final izabran = await showDatePicker(
      context: context,
      // Datumi iz zaključenih poslovnih godina se ne nude.
      initialDate: PoslovneGodineController.zakljucenDatum(_datum)
          ? DateTime.now()
          : _datum,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      selectableDayPredicate: (d) =>
          !PoslovneGodineController.zakljucenDatum(d),
    );
    if (izabran == null) return;

    setState(() {
      _datum = izabran;
      datumController.text = _formatDatum(izabran);
    });
  }

  Future<void> _dodajArtikal() async {
    final firmaId = _firmaId;
    if (firmaId == null) return;

    final rezultat = await showDialog<_IzborProizvoda>(
      context: context,
      barrierColor: const Color(0x800F172A),
      builder: (context) => _DodajProizvodDialog(firmaId: firmaId),
    );
    if (rezultat == null || !mounted) return;

    setState(() {
      final postojeca = stavke
          .where((s) => s.artikal.id == rezultat.artikal.id)
          .firstOrNull;

      // Isti proizvod dodat ponovo -> povećava se količina, cijena ostaje.
      if (postojeca != null) {
        postojeca.kolicina.text = _formatKolicina(
          postojeca.kol + rezultat.kolicina,
        );
      } else {
        stavke.add(
          _StavkaArtikla(
            artikal: rezultat.artikal,
            kolicina: rezultat.kolicina,
            cijena: rezultat.cijena,
            naStanju: rezultat.naStanju,
          ),
        );
      }
    });
  }

  void _obrisiArtikal(_StavkaArtikla stavka) {
    setState(() {
      stavke.remove(stavka);
      stavka.dispose();
    });
  }

  // Lokalna provjera prije slanja; ostalo provjerava server (422).
  String? _provjeri() {
    if (_kupacId == null) return 'Izaberite kupca.';
    if (brojController.text.trim().isEmpty) {
      return 'Unesite broj otpremnice.';
    }
    if (stavke.isEmpty) return 'Dodajte bar jedan artikal.';
    if (stavke.any((s) => s.kol <= 0)) {
      return 'Količina svakog artikla mora biti veća od 0.';
    }
    if (stavke.any((s) => s.cij <= 0)) {
      return 'Unesite prodajnu cijenu za svaki artikal.';
    }
    return null;
  }

  // Snima otpremnica (kreira ili mijenja) i vraća ga; null ako nije uspjelo.
  Future<Otpremnica?> _sacuvaj() async {
    final firmaId = _firmaId;
    if (firmaId == null) return null;

    final greska = _provjeri();
    if (greska != null) {
      _poruka(context, greska);
      return null;
    }

    setState(() {
      _cuvanje = true;
      _greska = null;
    });

    try {
      final items = stavke.map((s) => s.zaApi()).toList();
      final dok = _dokId == null
          ? await _service.createOtpremnica(
              firmaId,
              customerId: _kupacId!,
              date: _datum,
              deliveryNumber: brojController.text.trim(),
              issuedBy: izdaoController.text,
              signedBy: potpisaoController.text,
              items: items,
            )
          : await _service.updateOtpremnica(
              firmaId,
              _dokId!,
              customerId: _kupacId,
              date: _datum,
              deliveryNumber: brojController.text.trim(),
              issuedBy: izdaoController.text,
              signedBy: potpisaoController.text,
              items: items,
            );

      _promijenjeno = true;
      _dok = dok;
      _dokId = dok.id;
      // Kopija je sad pravi otpremnica; "Pokušaj ponovo" ne smije kopirati opet.
      _kopijaOd = null;
      _kopijaBroj = null;
      return dok;
    } on ApiException catch (e) {
      if (mounted) setState(() => _greska = e);
      return null;
    } finally {
      if (mounted) setState(() => _cuvanje = false);
    }
  }

  Future<void> _sacuvajIZatvori() async {
    final dok = await _sacuvaj();
    if (dok == null || !mounted) return;

    Get.back(result: true);
  }

  Future<void> _sacuvajIIzdaj() async {
    final potvrda = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x800F172A),
      builder: (context) => const PotvrdaDijalog(
        naslov: 'Sačuvaj i izdaj otpremnicu?',
        tekst:
            'Otpremnica se snima i izdaje: proizvodi se skidaju sa magacina '
            'gotovih proizvoda, a iznos ulazi u prihod. Poslije izdavanja '
            'otpremnica se ne može mijenjati ni brisati.',
        dugme: 'Izdaj',
        ikona: Icons.outbox_rounded,
        opasno: false,
      ),
    );
    if (potvrda != true || !mounted) return;

    final dok = await _sacuvaj();
    if (dok == null || !mounted) return;

    setState(() {
      _cuvanje = true;
      _greska = null;
    });

    try {
      final izdat = await _service.issueOtpremnica(_firmaId!, dok.id);
      final (noveStavke, upozorenja) = await _stavkeIz(_firmaId!, izdat);
      if (!mounted) return;
      setState(() {
        _upozorenja = upozorenja;
        _postaviDokument(izdat, noveStavke);
      });
      _poruka(context, 'Otpremnica ${izdat.broj} je izdata.');
    } on ApiException catch (e) {
      // Otpremnica je sačuvan, ali nije izdat (npr. nema dovoljno zalihe).
      if (mounted) setState(() => _greska = e);
    } finally {
      if (mounted) setState(() => _cuvanje = false);
    }
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------

  static const _stilUnosa = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: MagacinBoje.naslov,
  );

  static const _brojStil = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: MagacinBoje.tekst,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  InputDecoration _dekoracija({
    String? hint,
    IconData? ikona,
    String? greska,
    Widget? suffix,
  }) {
    final d = dekoracijaPolja(
      hint: hint,
      ikona: ikona,
      errorText: greska,
      suffix: suffix,
    );
    // Izdata otpremnica: polja su samo za čitanje, malo tamnija.
    return _samoPregled ? d.copyWith(fillColor: const Color(0xFFF1F5F9)) : d;
  }

  Widget _polje(
    String oznaka,
    TextEditingController controller, {
    IconData? ikona,
    String? hint,
    String? poljeApi,
    bool obavezno = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OznakaPolja(oznaka, obavezno: obavezno && !_samoPregled),
        TextField(
          controller: controller,
          readOnly: _samoPregled,
          enabled: !_cuvanje || _samoPregled,
          onChanged: (_) {
            // Greška sa servera za ovo polje nestaje čim se ono mijenja.
            if (poljeApi != null && _greska?.fieldError(poljeApi) != null) {
              setState(() => _greska = null);
            }
          },
          style: _stilUnosa,
          decoration: _dekoracija(
            hint: _samoPregled ? null : hint,
            ikona: ikona,
            greska: poljeApi == null ? null : _greska?.fieldError(poljeApi),
          ),
        ),
      ],
    );
  }

  Widget _datumPolje() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OznakaPolja('Datum', obavezno: !_samoPregled),
        TextField(
          controller: datumController,
          readOnly: true,
          onTap: _samoPregled || _cuvanje ? null : _izaberiDatum,
          mouseCursor: _samoPregled ? null : SystemMouseCursors.click,
          style: _stilUnosa,
          decoration: _dekoracija(
            ikona: Icons.event_outlined,
            greska: _greska?.fieldError('date'),
            suffix: _samoPregled
                ? null
                : const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: MagacinBoje.priguseno,
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildKupac() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        OznakaPolja('Kupac', obavezno: !_samoPregled),
        DropdownButtonFormField<int>(
          // Key prati učitavanje da bi se prikazala vrijednost postojećeg otpremnice.
          key: ValueKey('kupac-$_kupacId-${_kupci.length}'),
          initialValue: _kupacId,
          isExpanded: true,
          borderRadius: BorderRadius.circular(12),
          dropdownColor: Colors.white,
          style: _stilUnosa,
          icon: _samoPregled
              ? const SizedBox.shrink()
              : const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: MagacinBoje.priguseno,
                ),
          forceErrorText: _greska?.fieldError('customer_id'),
          decoration: _dekoracija(ikona: Icons.person_outline_rounded),
          hint: Text(
            _kupci.isEmpty ? 'Nema unesenih kupaca' : 'Izaberite kupca',
            style: const TextStyle(color: MagacinBoje.svijetlo),
          ),
          items: _kupci
              .map(
                (k) => DropdownMenuItem(
                  value: k.id,
                  child: Text(
                    k.grad == null ? k.naziv : '${k.naziv} (${k.grad})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _samoPregled || _cuvanje
              ? null
              : (id) => setState(() {
                  _kupacId = id;
                  _greska = null;
                }),
        ),
      ],
    );
  }

  // Malo polje za broj u redu tabele (količina, izdato).
  Widget _malaPolje(
    TextEditingController controller, {
    required ValueChanged<String> onChanged,
    String? jedinica,
    bool istaknuto = false,
  }) {
    if (_samoPregled) {
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: controller.text,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: MagacinBoje.naslov,
              ),
            ),
            if (jedinica != null)
              TextSpan(
                text: ' $jedinica',
                style: const TextStyle(color: MagacinBoje.priguseno),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _brojStil.copyWith(fontSize: 13.5),
      );
    }
    return TextField(
      controller: controller,
      onChanged: onChanged,
      enabled: !_cuvanje,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [_decimalFormatter],
      style: _brojStil.copyWith(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: istaknuto ? _nacrt : MagacinBoje.naslov,
      ),
      decoration: dekoracijaPolja().copyWith(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
        suffixText: jedinica,
        suffixStyle: const TextStyle(
          fontSize: 12,
          color: MagacinBoje.priguseno,
        ),
        fillColor: istaknuto ? const Color(0xFFFFFBEB) : null,
        enabledBorder: istaknuto
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: hoverNijansa(_nacrt, 0.45)),
              )
            : OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: MagacinBoje.linija),
              ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _akcent, width: 1.6),
        ),
      ),
    );
  }

  // Bijela kartica sa naslovom sekcije.
  Widget _kartica({
    required String naslov,
    required IconData ikona,
    required Widget dijete,
    Widget? desno,
    String? opis,
    EdgeInsets padding = const EdgeInsets.all(20),
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: MagacinBoje.linija),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 16, opis == null ? 14 : 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: _akcentSvijetlo,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(ikona, size: 17, color: _akcent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        naslov,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: MagacinBoje.naslov,
                        ),
                      ),
                      if (opis != null)
                        Text(
                          opis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: MagacinBoje.priguseno,
                          ),
                        ),
                    ],
                  ),
                ),
                ?desno,
              ],
            ),
          ),
          const Divider(height: 1, color: MagacinBoje.linijaSvijetla),
          Padding(padding: padding, child: dijete),
        ],
      ),
    );
  }

  Widget _prazno(IconData ikona, String naslov, String opis, {Widget? akcija}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: _akcentSvijetlo,
              shape: BoxShape.circle,
            ),
            child: Icon(ikona, color: _akcent, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            naslov,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: MagacinBoje.naslov,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            opis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: MagacinBoje.priguseno),
          ),
          if (akcija != null) ...[const SizedBox(height: 16), akcija],
        ],
      ),
    );
  }

  Widget _zaglavljeKolona(List<(String, int)> kolone, double sirinaAkcija) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: MagacinBoje.zaglavlje,
        border: Border(bottom: BorderSide(color: MagacinBoje.linijaSvijetla)),
      ),
      child: Row(
        children: [
          for (int i = 0; i < kolone.length; i++)
            _celija(
              kolone,
              i,
              Text(
                kolone[i].$1.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.priguseno,
                ),
              ),
            ),
          if (sirinaAkcija > 0) SizedBox(width: sirinaAkcija),
        ],
      ),
    );
  }

  Widget _celija(List<(String, int)> kolone, int i, Widget dijete) {
    return Expanded(
      flex: kolone[i].$2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Align(
          alignment: i <= 1 ? Alignment.centerLeft : Alignment.centerRight,
          child: dijete,
        ),
      ),
    );
  }

  Widget _proizvodNaziv(Artikal a, {int maxLines = 1}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          a.naziv,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: MagacinBoje.naslov,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          idArtikla(a.id),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            color: MagacinBoje.priguseno,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  // ---- Podaci o otpremnici ----------------------------------------------

  Widget _buildPodaci() {
    return _kartica(
      naslov: 'Podaci o otpremnici',
      ikona: Icons.assignment_outlined,
      dijete: LayoutBuilder(
        builder: (context, c) {
          final siroko = c.maxWidth >= 560;
          final datum = _datumPolje();
          final broj = _polje(
            'Broj otpremnice',
            brojController,
            ikona: Icons.tag_rounded,
            hint: 'npr. OT-001',
            poljeApi: 'delivery_number',
            obavezno: true,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (siroko)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: datum),
                    const SizedBox(width: 14),
                    Expanded(child: broj),
                  ],
                )
              else ...[
                datum,
                const SizedBox(height: 16),
                broj,
              ],
              const SizedBox(height: 16),
              _buildKupac(),
            ],
          );
        },
      ),
    );
  }

  // ---- Proizvodi ------------------------------------------------------

  static const List<(String, int)> _koloneProizvoda = [
    ('#', 4),
    ('Proizvod', 30),
    ('Količina', 18),
    ('Cijena', 16),
    ('Iznos', 14),
  ];

  double get _ukupno => stavke.fold(0, (z, s) => z + s.iznos);

  Widget _nazivSaStanjem(_StavkaArtikla s, {int maxLines = 1}) {
    if (s.naStanju == null || _samoPregled) {
      return _proizvodNaziv(s.artikal, maxLines: maxLines);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _proizvodNaziv(s.artikal, maxLines: maxLines),
        const SizedBox(height: 2),
        Text(
          'Na stanju: ${_formatKolicina(s.naStanju!)} ${s.artikal.jm}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: s.premaloNaStanju ? FontWeight.w700 : FontWeight.w500,
            color: s.premaloNaStanju
                ? MagacinBoje.crvena
                : MagacinBoje.priguseno,
          ),
        ),
      ],
    );
  }

  Widget _buildProizvodi() {
    final dodaj = GlatkoDugme(
      tekst: 'Dodaj proizvod',
      ikona: Icons.add_rounded,
      visina: 40,
      onTap: _cuvanje ? null : _dodajArtikal,
    );

    Widget sadrzaj;
    if (stavke.isEmpty) {
      sadrzaj = _prazno(
        Icons.inventory_2_outlined,
        'Još nema proizvoda',
        _samoPregled
            ? 'Otpremnica nema proizvoda.'
            : 'Dodajte gotove proizvode iz magacina koje otpremate kupcu.',
        akcija: _samoPregled ? null : dodaj,
      );
    } else {
      sadrzaj = LayoutBuilder(
        builder: (context, c) {
          final sirinaAkcija = _samoPregled ? 0.0 : 52.0;
          if (c.maxWidth >= 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _zaglavljeKolona(_koloneProizvoda, sirinaAkcija),
                for (int i = 0; i < stavke.length; i++)
                  _redProizvoda(i, sirinaAkcija),
                _ukupnoRed(),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < stavke.length; i++) _karticaProizvoda(i),
              _ukupnoRed(),
            ],
          );
        },
      );
    }

    return _kartica(
      naslov: 'Proizvodi',
      ikona: Icons.inventory_2_outlined,
      opis: stavke.isEmpty ? null : 'Iz magacina gotovih proizvoda',
      desno: _samoPregled || stavke.isEmpty ? null : dodaj,
      padding: EdgeInsets.zero,
      dijete: sadrzaj,
    );
  }

  Widget _redProizvoda(int i, double sirinaAkcija) {
    final s = stavke[i];
    return HoverRed(
      akcent: _akcent,
      visina: 64,
      builder: (hover) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            _celija(
              _koloneProizvoda,
              0,
              Text(
                '${i + 1}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: MagacinBoje.svijetlo,
                ),
              ),
            ),
            _celija(_koloneProizvoda, 1, _nazivSaStanjem(s)),
            _celija(
              _koloneProizvoda,
              2,
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: _malaPolje(
                  s.kolicina,
                  jedinica: s.artikal.jm,
                  istaknuto: s.premaloNaStanju,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            _celija(
              _koloneProizvoda,
              3,
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: _malaPolje(
                  s.cijena,
                  jedinica: '€',
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            _celija(
              _koloneProizvoda,
              4,
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${_format(s.iznos)} €',
                  style: _brojStil.copyWith(
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.naslov,
                  ),
                ),
              ),
            ),
            if (sirinaAkcija > 0)
              SizedBox(
                width: sirinaAkcija,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: IkonaAkcija(
                    ikona: Icons.delete_outline_rounded,
                    poruka: 'Ukloni',
                    boja: MagacinBoje.crvena,
                    onTap: _cuvanje ? null : () => _obrisiArtikal(s),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _karticaProizvoda(int i) {
    final s = stavke[i];

    Widget oznaka(String tekst) => Text(
      tekst,
      style: const TextStyle(
        fontSize: 9.5,
        letterSpacing: 0.7,
        fontWeight: FontWeight.w800,
        color: MagacinBoje.svijetlo,
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MagacinBoje.linijaSvijetla)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _nazivSaStanjem(s, maxLines: 2)),
              if (!_samoPregled) ...[
                const SizedBox(width: 8),
                IkonaAkcija(
                  ikona: Icons.delete_outline_rounded,
                  poruka: 'Ukloni',
                  boja: MagacinBoje.crvena,
                  onTap: _cuvanje ? null : () => _obrisiArtikal(s),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    oznaka('KOLIČINA'),
                    const SizedBox(height: 4),
                    _malaPolje(
                      s.kolicina,
                      jedinica: s.artikal.jm,
                      istaknuto: s.premaloNaStanju,
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    oznaka('CIJENA'),
                    const SizedBox(height: 4),
                    _malaPolje(
                      s.cijena,
                      jedinica: '€',
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              oznaka('IZNOS'),
              const Spacer(),
              Text(
                '${_format(s.iznos)} €',
                style: _brojStil.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.naslov,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ukupnoRed() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 18, 12),
      decoration: const BoxDecoration(
        color: _akcentSvijetlo,
        border: Border(top: BorderSide(color: MagacinBoje.linija)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Ukupno',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _akcentTamni,
              ),
            ),
          ),
          Text(
            '${_format(_ukupno)} €',
            style: _brojStil.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: _akcentTamni,
            ),
          ),
        ],
      ),
    );
  }

  // ---- Desna kolona: tok materijala, potpisi, sažetak ----------------

  Widget _buildTok() {
    final izvor = _dok?.izvor?.naziv ?? 'Magacin gotovih proizvoda';
    final odrediste =
        _kupci.where((k) => k.id == _kupacId).firstOrNull?.naziv ??
        _dok?.kupac ??
        'Kupac';

    Widget mjesto(String oznaka, String naziv, String tip) {
      final tema = TemaSkladista.za(tip);
      return Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tema.svijetla,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(tema.ikona, color: tema.boja, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  oznaka.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 9.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.svijetlo,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  naziv,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: MagacinBoje.naslov,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return _kartica(
      naslov: 'Tok robe',
      ikona: Icons.swap_vert_rounded,
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          mjesto('Izdaje', izvor, _dok?.izvor?.tip ?? 'finished_goods'),
          Padding(
            padding: const EdgeInsets.only(left: 11, top: 4, bottom: 4),
            child: Row(
              children: [
                Container(width: 2, height: 22, color: MagacinBoje.linija),
                const SizedBox(width: 18),
                const Icon(
                  Icons.arrow_downward_rounded,
                  size: 15,
                  color: MagacinBoje.svijetlo,
                ),
              ],
            ),
          ),
          mjesto('Prima', odrediste, 'customer'),
        ],
      ),
    );
  }

  Widget _buildPotpisi() {
    return _kartica(
      naslov: 'Potpisi',
      ikona: Icons.draw_outlined,
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _polje(
            'Izdao',
            izdaoController,
            ikona: Icons.edit_document,
            hint: 'Ime i prezime',
            poljeApi: 'issued_by',
          ),
          const SizedBox(height: 14),
          _polje(
            'Potpisao',
            potpisaoController,
            ikona: Icons.draw_outlined,
            hint: 'Ime i prezime',
            poljeApi: 'signed_by',
          ),
        ],
      ),
    );
  }

  Widget _buildSazetak() {
    Widget red(String naziv, String vrijednost) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                naziv,
                style: const TextStyle(fontSize: 13, color: MagacinBoje.tekst),
              ),
            ),
            Text(
              vrijednost,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: MagacinBoje.naslov,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    return _kartica(
      naslov: 'Sažetak',
      ikona: Icons.functions_rounded,
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          red('Proizvoda', '${stavke.length}'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [akcentTamni, _akcent],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Za naplatu',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${_format(_ukupno)} €',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: mint,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpozorenja() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: MagacinBoje.narandzastaSvijetlo,
        border: Border.all(color: hoverNijansa(MagacinBoje.narandzasta, 0.3)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final poruka in _upozorenja)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: MagacinBoje.narandzasta,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            poruka,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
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
          IconButton(
            tooltip: 'Zatvori',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _upozorenja = []),
            icon: const Icon(Icons.close_rounded, size: 18),
            color: MagacinBoje.priguseno,
          ),
        ],
      ),
    );
  }

  // Greške servera koje nisu vezane za polje forme (stavke, zaliha...).
  Widget? _buildGreske() {
    final greska = _greska;
    if (greska == null) return null;

    const poljaForme = {
      'customer_id',
      'delivery_number',
      'date',
      'issued_by',
      'signed_by',
    };
    final poruke = greska.fieldErrors.entries
        .where((e) => !poljaForme.contains(e.key))
        .expand((e) => e.value)
        .toList();
    if (poruke.isEmpty && greska.fieldErrors.isEmpty) {
      poruke.add(greska.message);
    }
    if (poruke.isEmpty) return null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MagacinBoje.crvenaSvijetlo,
        border: Border.all(color: hoverNijansa(MagacinBoje.crvena, 0.3)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final poruka in poruke)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: MagacinBoje.crvena,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      poruka,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MagacinBoje.crvena,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ---- Gornja traka i akcije -----------------------------------------

  void _nazad() {
    if (!_cuvanje) Get.back(result: _promijenjeno);
  }

  Widget _statusOznaka() {
    final n = _dok;
    final (String tekst, Color boja, Color pozadina, IconData ikona) = n == null
        ? ('Novi', akcentTamni, mint, Icons.fiber_new_rounded)
        : n.jeIzdat
        ? ('Izdata', _izdat, _izdatSvijetlo, Icons.outbox_rounded)
        : ('Nacrt', _nacrt, _nacrtSvijetlo, Icons.edit_note_rounded);
    return Container(
      padding: const EdgeInsets.fromLTRB(7, 4, 10, 4),
      decoration: BoxDecoration(
        color: pozadina,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ikona, size: 14, color: boja),
          const SizedBox(width: 5),
          Text(
            tekst,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: boja,
            ),
          ),
        ],
      ),
    );
  }

  // Štampa se snimljeno stanje sa servera; nacrt se prvo sačuva da bi
  // odštampani otpremnica odgovarao onome što je na ekranu.
  Future<void> _stampaj() async {
    final dok = _samoPregled ? _dok : await _sacuvaj();
    if (dok == null || !mounted) return;

    final broj = dok.broj.trim();
    final firma = _firmaController.izabranaFirma.value;
    await prikaziPregledStampe(
      context,
      naslov: 'Otpremnica $broj',
      nazivFajla: pdfNazivFajla('otpremnica_${broj.isEmpty ? dok.id : broj}'),
      napravi: (format) =>
          napraviOtpremnicuPdf(otpremnica: dok, firma: firma, format: format),
    );
  }

  List<Widget> _dugmadAkcija({required bool kompaktno}) {
    final stampaj = kompaktno
        ? IkonaAkcija(
            ikona: Icons.print_outlined,
            poruka: 'Štampaj',
            boja: _akcent,
            onTap: _cuvanje ? null : _stampaj,
          )
        : GlatkoDugme(
            tekst: 'Štampaj',
            ikona: Icons.print_outlined,
            vrsta: VrstaDugmeta.sekundarno,
            visina: 42,
            onTap: _cuvanje ? null : _stampaj,
          );
    final kopiraj = kompaktno
        ? IkonaAkcija(
            ikona: Icons.copy_all_rounded,
            poruka: 'Kopiraj kao novu',
            boja: _akcent,
            onTap: _cuvanje ? null : _kopirajKaoNovi,
          )
        : GlatkoDugme(
            tekst: 'Kopiraj kao novu',
            ikona: Icons.copy_all_rounded,
            vrsta: VrstaDugmeta.sekundarno,
            visina: 42,
            onTap: _cuvanje ? null : _kopirajKaoNovi,
          );
    // Nov otpremnica (još nije snimljen) se ne štampa.
    final nov = _dokId == null;
    if (_samoPregled) {
      return [
        if (!nov) ...[kopiraj, stampaj],
      ];
    }
    if (kompaktno) return [if (!nov) stampaj];
    return [
      if (!nov) stampaj,
      GlatkoDugme(
        tekst: 'Odustani',
        vrsta: VrstaDugmeta.sekundarno,
        visina: 42,
        onTap: _cuvanje ? null : _nazad,
      ),
      GlatkoDugme(
        tekst: 'Sačuvaj',
        ikona: Icons.save_outlined,
        vrsta: VrstaDugmeta.sekundarno,
        visina: 42,
        ucitavanje: _cuvanje,
        onTap: _cuvanje ? null : _sacuvajIZatvori,
      ),
      GlatkoDugme(
        tekst: 'Sačuvaj i izdaj',
        ikona: Icons.outbox_rounded,
        visina: 42,
        onTap: _cuvanje ? null : _sacuvajIIzdaj,
      ),
    ];
  }

  Widget _gornjaTraka({required bool siroko}) {
    final n = _dok;
    final naslov = n != null
        ? 'Otpremnica ${n.broj}'
        : _kopijaBroj != null
        ? 'Kopija otpremnice $_kopijaBroj'
        : 'Nova otpremnica';

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: MagacinBoje.linija)),
        boxShadow: [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: siroko ? 20 : 8,
            vertical: 10,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Nazad',
                onPressed: _cuvanje ? null : _nazad,
                style: IconButton.styleFrom(
                  foregroundColor: MagacinBoje.naslov,
                  hoverColor: const Color(0xFFF1F5F9),
                ),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'OTPREMNICA',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.3,
                        fontWeight: FontWeight.w800,
                        color: _akcent.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            naslov,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: siroko ? 19 : 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: MagacinBoje.naslov,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _statusOznaka(),
                      ],
                    ),
                  ],
                ),
              ),
              if (!_ucitavanje && _greskaUcitavanja == null)
                for (final d in _dugmadAkcija(kompaktno: !siroko)) ...[
                  const SizedBox(width: 8),
                  d,
                ],
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

  // Traka sa dugmadima na dnu (uzak ekran).
  Widget _donjaTraka() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: MagacinBoje.linija)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: GlatkoDugme(
                tekst: 'Sačuvaj',
                ikona: Icons.save_outlined,
                vrsta: VrstaDugmeta.sekundarno,
                ucitavanje: _cuvanje,
                onTap: _cuvanje ? null : _sacuvajIZatvori,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GlatkoDugme(
                tekst: 'Izdaj',
                ikona: Icons.outbox_rounded,
                onTap: _cuvanje ? null : _sacuvajIIzdaj,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForma(double sirina) {
    final greske = _buildGreske();
    final dvijeKolone = sirina >= 1100;

    final glavno = [
      _buildPodaci(),
      const SizedBox(height: 20),
      _buildProizvodi(),
    ];
    final strana = [
      _buildTok(),
      const SizedBox(height: 20),
      _buildSazetak(),
      const SizedBox(height: 20),
      _buildPotpisi(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_samoPregled) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _izdatSvijetlo,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: hoverNijansa(_izdat, 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline_rounded, color: _izdat),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _zakljucenaGodina
                        ? 'Poslovna godina ${_dok!.datum!.year} je '
                              'zaključena. Otpremnica se više ne može '
                              'mijenjati.'
                        : 'Otpremnica je izdata i više se ne može mijenjati.',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF075985),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (_kopijaBroj != null && _dokId == null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _akcentSvijetlo,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: hoverNijansa(_akcent, 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.copy_all_rounded, color: _akcent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Kopija otpremnice ${_kopijaBroj!.isEmpty ? '' : '$_kopijaBroj '}'
                    '— unesite broj nove otpremnice.',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: _akcentTamni,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        if (greske != null) ...[greske, const SizedBox(height: 20)],
        if (_upozorenja.isNotEmpty) ...[
          _buildUpozorenja(),
          const SizedBox(height: 20),
        ],
        if (dvijeKolone)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: glavno,
                ),
              ),
              const SizedBox(width: 20),
              SizedBox(
                width: 340,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: strana,
                ),
              ),
            ],
          )
        else ...[
          ...glavno,
          const SizedBox(height: 20),
          if (sirina >= 720)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildTok()),
                const SizedBox(width: 20),
                Expanded(child: _buildSazetak()),
              ],
            )
          else ...[
            _buildTok(),
            const SizedBox(height: 20),
            _buildSazetak(),
          ],
        ],
        if (!dvijeKolone) ...[const SizedBox(height: 20), _buildPotpisi()],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_cuvanje) Get.back(result: _promijenjeno);
      },
      child: Scaffold(
        backgroundColor: MagacinBoje.pozadina,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final siroko = w >= 1000;
            final razmak = w < 600 ? 12.0 : 24.0;

            final Widget sadrzaj;
            if (_ucitavanje) {
              sadrzaj = const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: ZecRacuna(tekst: 'Učitavam dokument…')),
              );
            } else if (_greskaUcitavanja != null) {
              sadrzaj = Padding(
                padding: const EdgeInsets.symmetric(vertical: 64),
                child: Column(
                  children: [
                    const ZecStanja(
                      poza: PozaZeca.lezi,
                      ikona: Icons.error_outline_rounded,
                      boja: MagacinBoje.crvena,
                      pozadina: MagacinBoje.crvenaSvijetlo,
                      visina: 60,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _greskaUcitavanja!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: MagacinBoje.naslov,
                      ),
                    ),
                    const SizedBox(height: 16),
                    GlatkoDugme(
                      tekst: 'Pokušaj ponovo',
                      ikona: Icons.refresh_rounded,
                      vrsta: VrstaDugmeta.sekundarno,
                      onTap: _ucitaj,
                    ),
                  ],
                ),
              );
            } else {
              sadrzaj = _buildForma(w - 2 * razmak);
            }

            final mozeCuvati =
                !_ucitavanje && _greskaUcitavanja == null && !_samoPregled;

            return Column(
              children: [
                _gornjaTraka(siroko: siroko),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(razmak),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1400),
                        child: sadrzaj,
                      ),
                    ),
                  ),
                ),
                if (!siroko && mozeCuvati) _donjaTraka(),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ======================================================================
// DIJALOG: gotov proizvod sa stanja magacina gotovih proizvoda, količina
// i prodajna cijena.
// GET /companies/{company}/stocks?warehouse_id=<gotovi proizvodi>&search=
// ======================================================================
class _IzborProizvoda {
  final Artikal artikal;
  final double kolicina;
  final double cijena;
  final double naStanju;

  const _IzborProizvoda(
    this.artikal,
    this.kolicina,
    this.cijena,
    this.naStanju,
  );
}

class _DodajProizvodDialog extends StatefulWidget {
  final int firmaId;

  const _DodajProizvodDialog({required this.firmaId});

  @override
  State<_DodajProizvodDialog> createState() => _DodajProizvodDialogState();
}

class _DodajProizvodDialogState extends State<_DodajProizvodDialog> {
  final StocksService _stanja = StocksService();
  final pretragaController = TextEditingController();
  final kolicinaController = TextEditingController(text: '1');
  final cijenaController = TextEditingController();

  int? _magacinId;
  List<StanjeArtikla> _rezultati = [];
  StanjeArtikla? _izabrano;
  bool _ucitavanje = false;
  String? _greska;
  Timer? _timer;
  int _zahtjev = 0;

  @override
  void initState() {
    super.initState();
    _trazi();
  }

  @override
  void dispose() {
    _timer?.cancel();
    pretragaController.dispose();
    kolicinaController.dispose();
    cijenaController.dispose();
    super.dispose();
  }

  void _promjenaPretrage(String _) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 350), _trazi);
  }

  Future<void> _trazi() async {
    final zahtjev = ++_zahtjev;
    setState(() {
      _ucitavanje = true;
      _greska = null;
    });

    try {
      _magacinId ??= (await PurchaseCalculationsService().fetchWarehouses(
        widget.firmaId,
      )).where((m) => m.tip == 'finished_goods').firstOrNull?.id;
      if (_magacinId == null) {
        throw ApiException('Firma nema magacin gotovih proizvoda.');
      }
      final stranica = await _stanja.fetchStocks(
        widget.firmaId,
        warehouseId: _magacinId,
        search: pretragaController.text,
        perPage: 20,
      );
      if (!mounted || zahtjev != _zahtjev) return;
      // Otprema se samo ono što je na stanju.
      setState(
        () => _rezultati = stranica.stanja
            .where((s) => s.kolicina > 0 && !s.artikal.jeObrisan)
            .toList(),
      );
    } on ApiException catch (e) {
      if (!mounted || zahtjev != _zahtjev) return;
      setState(() {
        _rezultati = [];
        _greska = e.message;
      });
    } finally {
      if (mounted && zahtjev == _zahtjev) {
        setState(() => _ucitavanje = false);
      }
    }
  }

  bool get _mozeDodati =>
      _izabrano != null &&
      _parse(kolicinaController.text) > 0 &&
      _parse(cijenaController.text) > 0;

  void _potvrdi() {
    final s = _izabrano;
    if (s == null || !_mozeDodati) return;
    Navigator.of(context).pop(
      _IzborProizvoda(
        s.artikal,
        _parse(kolicinaController.text),
        _parse(cijenaController.text),
        s.kolicina,
      ),
    );
  }

  Widget _lista() {
    if (_greska != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          _greska!,
          style: const TextStyle(color: MagacinBoje.crvena),
        ),
      );
    }
    if (_ucitavanje && _rezultati.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: akcentAplikacije,
            ),
          ),
        ),
      );
    }
    if (_rezultati.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Nema gotovih proizvoda na stanju.',
            textAlign: TextAlign.center,
            style: TextStyle(color: MagacinBoje.priguseno),
          ),
        ),
      );
    }

    final tema = TemaSkladista.za('finished_goods');
    return AnimatedOpacity(
      duration: hoverTrajanje,
      opacity: _ucitavanje ? 0.55 : 1,
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.all(6),
        itemCount: _rezultati.length,
        separatorBuilder: (_, _) => const SizedBox(height: 2),
        itemBuilder: (context, index) {
          final stanje = _rezultati[index];
          final artikal = stanje.artikal;
          final izabran = artikal.id == _izabrano?.artikal.id;
          return HoverIzbor(
            izabran: izabran,
            onTap: () => setState(() => _izabrano = stanje),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: tema.svijetla,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(tema.ikona, size: 17, color: tema.tamna),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artikal.naziv,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: MagacinBoje.naslov,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          idArtikla(artikal.id),
                          'Na stanju ${_formatKolicina(stanje.kolicina)} '
                              '${artikal.jm}',
                          'Prosj. cijena ${_format(stanje.prosjecnaCijena)} €',
                        ].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: MagacinBoje.priguseno,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedOpacity(
                  duration: hoverTrajanje,
                  opacity: izabran ? 1 : 0,
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: akcentAplikacije,
                    size: 20,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sadrzaj() {
    final jm = _izabrano?.artikal.jm;
    final polje = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: MagacinBoje.naslov,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: pretragaController,
          autofocus: true,
          onChanged: _promjenaPretrage,
          style: polje,
          decoration: dekoracijaPolja(
            hint: 'Pretraži gotove proizvode na stanju…',
            ikona: Icons.search_rounded,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          constraints: const BoxConstraints(maxHeight: 260),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: MagacinBoje.linija),
          ),
          child: _lista(),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const OznakaPolja('Količina', obavezno: true),
                  TextField(
                    controller: kolicinaController,
                    inputFormatters: [_decimalFormatter],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _potvrdi(),
                    style: polje,
                    decoration: dekoracijaPolja(
                      hint: '1',
                      ikona: Icons.scale_outlined,
                    ).copyWith(suffixText: jm),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const OznakaPolja('Prodajna cijena', obavezno: true),
                  TextField(
                    controller: cijenaController,
                    inputFormatters: [_decimalFormatter],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _potvrdi(),
                    style: polje,
                    decoration: dekoracijaPolja(
                      hint: '0,00',
                      ikona: Icons.sell_outlined,
                    ).copyWith(suffixText: jm == null ? '€' : '€ / $jm'),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_izabrano != null &&
            _parse(kolicinaController.text) > _izabrano!.kolicina) ...[
          const SizedBox(height: 10),
          Text(
            'Na stanju je samo ${_formatKolicina(_izabrano!.kolicina)} '
            '${_izabrano!.artikal.jm}.',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: MagacinBoje.crvena,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final usko = MediaQuery.sizeOf(context).width < 600;

    final naslov = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: const Color(0xFFE6F4F3),
            borderRadius: BorderRadius.circular(13),
          ),
          child: const Icon(
            Icons.add_box_outlined,
            color: akcentAplikacije,
            size: 22,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Dodaj proizvod',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.naslov,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Izaberite gotov proizvod sa stanja, količinu i cijenu.',
                style: TextStyle(fontSize: 13, color: MagacinBoje.priguseno),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Zatvori',
          onPressed: () => Navigator.of(context).pop(),
          style: IconButton.styleFrom(foregroundColor: MagacinBoje.priguseno),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );

    final odustani = GlatkoDugme(
      tekst: 'Odustani',
      vrsta: VrstaDugmeta.sekundarno,
      onTap: () => Navigator.of(context).pop(),
    );
    final dodaj = GlatkoDugme(
      tekst: 'Dodaj',
      ikona: Icons.check_rounded,
      onTap: _mozeDodati ? _potvrdi : null,
    );

    if (usko) {
      return Dialog.fullscreen(
        backgroundColor: Colors.white,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
                child: naslov,
              ),
              const Divider(height: 1, color: MagacinBoje.linija),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
                  child: _sadrzaj(),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: MagacinBoje.linija)),
                ),
                child: Row(
                  children: [
                    Expanded(child: odustani),
                    const SizedBox(width: 10),
                    Expanded(flex: 2, child: dodaj),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 14, 16),
              child: naslov,
            ),
            const Divider(height: 1, color: MagacinBoje.linija),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
                child: _sadrzaj(),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
              decoration: const BoxDecoration(
                color: MagacinBoje.zaglavlje,
                border: Border(top: BorderSide(color: MagacinBoje.linija)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [odustani, const SizedBox(width: 10), dodaj],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
