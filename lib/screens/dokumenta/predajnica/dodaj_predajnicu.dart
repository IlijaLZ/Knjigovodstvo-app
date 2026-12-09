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
import 'package:knjigovodstvo_app/stampa/predajnica_pdf.dart';
import 'package:knjigovodstvo_app/models/predajnica.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/radni_nalog/dodaj_radni_nalog.dart'
    show DodajProizvodDialog;
import 'package:knjigovodstvo_app/services/articles_service.dart';
import 'package:knjigovodstvo_app/services/predajnice_service.dart';
import 'package:knjigovodstvo_app/services/purchase_calculations_service.dart';
import 'package:knjigovodstvo_app/services/stocks_service.dart';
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

// Jedan gotov proizvod na predajnici sa svojim materijalima (normativ × količina).
// Izdato prati traženu količinu dok ga korisnik ručno ne promijeni; samo
// ručno unesene količine se šalju serveru.
class _StavkaArtikla {
  final Artikal artikal;
  final TextEditingController kolicina;

  // Ključ = id stavke normativa (bom_item_id).
  final Map<int, TextEditingController> izdato = {};
  final Set<int> rucno = {};

  // Vrijednost utroška koju je server obračunao pri izdavanju (`value`).
  final Map<int, double> izdataVrijednost;

  // Prosječna cijena materijala u Proizvodnji u toku koju je server poslao
  // za ovu predajnicu (`average_price`), po id-u stavke normativa.
  final Map<int, double> cijenaIzPredajnice;

  // Prosjek u Proizvodnji u toku po artiklu materijala (iz stanja magacina),
  // zajednička mapa forme; za materijale bez `average_price` (nova stavka).
  final Map<int, double> cijeneProizvodnje;

  _StavkaArtikla({
    required this.artikal,
    required double kolicina,
    required this.cijeneProizvodnje,
    Map<int, double> izdatoRucno = const {},
    this.izdataVrijednost = const {},
    this.cijenaIzPredajnice = const {},
  }) : kolicina = TextEditingController(text: _formatKolicina(kolicina)) {
    for (final normativ in materijali) {
      izdato[normativ.id!] = TextEditingController();
    }
    izdatoRucno.forEach((bomItemId, vrijednost) {
      final controller = izdato[bomItemId];
      if (controller == null) return;
      rucno.add(bomItemId);
      controller.text = _formatKolicina(vrijednost);
    });
    osvjeziIzdato();
  }

  Iterable<Normativ> get materijali =>
      artikal.normativi.where((n) => n.id != null);

  double get kol => _parse(kolicina.text);

  double trazeno(Normativ normativ) => normativ.kolicina * kol;

  void osvjeziIzdato() {
    for (final normativ in materijali) {
      if (!rucno.contains(normativ.id)) {
        izdato[normativ.id]!.text = _formatKolicina(trazeno(normativ));
      }
    }
  }

  // Cijena materijala = prosjek u Proizvodnji u toku, ne `average_purchase_
  // price` artikla (to je prosjek Magacina repromaterijala). Materijal kojeg
  // nema u proizvodnji nema prosjek (0).
  double cijena(Normativ normativ) =>
      cijenaIzPredajnice[normativ.id] ??
      cijeneProizvodnje[normativ.materialId] ??
      0;

  double vrijednost(Normativ normativ) =>
      izdataVrijednost[normativ.id] ??
      _parse(izdato[normativ.id]!.text) * cijena(normativ);

  // Vrijednost svog materijala izdatog za ovaj proizvod.
  double get vrijednostMaterijala =>
      materijali.fold(0, (suma, n) => suma + vrijednost(n));

  // Cijena koštanja po komadu: izdati materijal / količina. Prati ručno
  // izdate količine (izdato 5 -> 3 smanjuje cijenu). Bez materijala ili
  // količine ostaje cijena iz šifarnika.
  double get cijenaKostanja {
    if (materijali.isEmpty || kol <= 0) return artikal.cijenaNormativa;
    return vrijednostMaterijala / kol;
  }

  StavkaNaloga zaApi() => StavkaNaloga(
    articleId: artikal.id!,
    kolicina: kol,
    izdato: {for (final id in rucno) id: _parse(izdato[id]!.text)},
  );

  void dispose() {
    kolicina.dispose();
    for (final controller in izdato.values) {
      controller.dispose();
    }
  }
}

// Argument rute za "Kopiraj kao novu": forma se puni potpisima i
// proizvodima postojeće predajnice, a snima se kao nova (bez broja, sa
// današnjim datumom, materijal po trenutnom normativu i cijenama).
class KopijaPredajnice {
  final int dokId;
  const KopijaPredajnice(this.dokId);
}

// Predajnica gotovih proizvoda iz proizvodnje u magacin gotovih proizvoda.
// Nova (bez argumenta), izmjena postojeće (Get.arguments je id) ili kopija
// (KopijaPredajnice). Izdata predajnica se samo pregleda.
class DodajPredajnicu extends StatefulWidget {
  const DodajPredajnicu({super.key});

  @override
  State<DodajPredajnicu> createState() => _DodajPredajnicuState();
}

class _DodajPredajnicuState extends State<DodajPredajnicu> {
  final FirmaController _firmaController = Get.find<FirmaController>();
  final PredajniceService _service = PredajniceService();
  final ArticlesService _articlesService = ArticlesService();

  final datumController = TextEditingController();
  final brojController = TextEditingController();
  final izdaoController = TextEditingController();
  final potpisaoController = TextEditingController();

  final List<_StavkaArtikla> stavke = [];

  int? _firmaId;
  int? _dokId;
  Predajnica? _dok;

  // Id predajnice koji se kopira (dok se kopija ne snimi) i njegov broj za
  // obavještenje na vrhu forme.
  int? _kopijaOd;
  String? _kopijaBroj;

  DateTime _datum = DateTime.now();

  bool _ucitavanje = true;
  String? _greskaUcitavanja;
  bool _cuvanje = false;
  ApiException? _greska;

  // Upozorenja pri učitavanju predajnice (otpale ručne izmjene, obrisan
  // proizvod); korisnik ih može zatvoriti.
  List<String> _upozorenja = [];

  // Da li je nešto snimljeno, da lista zna da se osvježi.
  bool _promijenjeno = false;

  // Predajnica iz zaključene poslovne godine se ne može mijenjati.
  bool get _zakljucenaGodina =>
      _dok != null && PoslovneGodineController.zakljucenDatum(_dok!.datum);

  bool get _samoPregled => (_dok?.jeIzdat ?? false) || _zakljucenaGodina;

  @override
  void initState() {
    super.initState();
    _firmaId = _firmaController.izabranaFirma.value?.id;
    final argument = Get.arguments;
    _dokId = argument is int ? argument : null;
    _kopijaOd = argument is KopijaPredajnice ? argument.dokId : null;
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
      await _ucitajCijeneProizvodnje(firmaId);
      final kopija = _kopijaOd != null;
      final izvorId = _kopijaOd ?? _dokId;
      final dok = izvorId == null
          ? null
          : await _service.fetchPredajnica(firmaId, izvorId);
      final (noveStavke, upozorenja) = dok == null
          ? (<_StavkaArtikla>[], <String>[])
          : kopija
          ? await _stavkeZaKopiju(firmaId, dok)
          : await _stavkeIz(firmaId, dok);

      if (!mounted) {
        for (final s in noveStavke) {
          s.dispose();
        }
        return;
      }

      setState(() {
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

  // Prosječne cijene artikala u Proizvodnji u toku (trenutno stanje), po id-u
  // artikla. Koriste se za materijale bez `average_price` (nova predajnica,
  // novo dodat proizvod).
  final Map<int, double> _cijeneProizvodnje = {};

  // Cijena proizvoda po komadu kao u tabeli: materijal po normativu ×
  // prosjek u Proizvodnji u toku. null dok normativ nije učitan.
  double? _cijenaPoKomadu(Artikal artikal) {
    final normativi = artikal.normativi.where((n) => n.materialId != null);
    if (normativi.isEmpty) return null;
    return normativi.fold<double>(
      0,
      (suma, n) => suma + n.kolicina * (_cijeneProizvodnje[n.materialId] ?? 0),
    );
  }

  Future<void> _ucitajCijeneProizvodnje(int firmaId) async {
    final skladista = await PurchaseCalculationsService().fetchWarehouses(
      firmaId,
    );
    final proizvodnja = skladista.where((s) => s.tip == 'production');
    if (proizvodnja.isEmpty) return;
    final cijene = <int, double>{};
    var stranica = 1;
    var zadnja = 1;
    do {
      final r = await StocksService().fetchStocks(
        firmaId,
        warehouseId: proizvodnja.first.id,
        page: stranica,
        perPage: 100,
      );
      for (final st in r.stanja) {
        final id = st.artikal.id;
        if (id != null) cijene[id] = st.prosjecnaCijena;
      }
      zadnja = r.zadnjaStranica;
      stranica++;
    } while (stranica <= zadnja);
    _cijeneProizvodnje
      ..clear()
      ..addAll(cijene);
  }

  void _postaviDokument(Predajnica dok, List<_StavkaArtikla> noveStavke) {
    _dok = dok;
    _dokId = dok.id;
    _datum = dok.datum ?? _datum;
    datumController.text = _formatDatum(_datum);
    brojController.text = dok.broj;
    izdaoController.text = dok.izdao ?? '';
    potpisaoController.text = dok.potpisao ?? '';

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

  // Kopija: predajnica još ne postoji na serveru. Broj se unosi ponovo (mora biti
  // jedinstven), datum je današnji.
  void _postaviKopiju(Predajnica izvor, List<_StavkaArtikla> noveStavke) {
    _dok = null;
    _dokId = null;
    _kopijaBroj = izvor.broj;
    _datum = DateTime.now();
    datumController.text = _formatDatum(_datum);
    brojController.clear();
    izdaoController.text = izvor.izdao ?? '';
    potpisaoController.text = izvor.potpisao ?? '';

    _zamijeniStavke(noveStavke);
  }

  // Proizvodi i količine za kopiju, sa trenutnim normativom i cijenama.
  // Ručno izmijenjene i stvarno izdate količine se ne prenose.
  Future<(List<_StavkaArtikla>, List<String>)> _stavkeZaKopiju(
    int firmaId,
    Predajnica izvor,
  ) async {
    final stavkeDok = izvor.stavke;
    final upozorenja = <String>[];

    final artikli = await Future.wait(
      stavkeDok.map((s) async {
        try {
          return await _articlesService.fetchArticle(firmaId, s.articleId);
        } on ApiException catch (e) {
          if (e.statusCode == 404) return null;
          rethrow;
        }
      }),
    );

    final stavke = <_StavkaArtikla>[];
    for (var i = 0; i < stavkeDok.length; i++) {
      final s = stavkeDok[i];
      final artikal = artikli[i];
      if (artikal == null) {
        upozorenja.add(
          'Proizvod ${s.naziv} više ne postoji u šifarniku, pa nije kopiran.',
        );
        continue;
      }
      stavke.add(
        _StavkaArtikla(
          artikal: artikal,
          kolicina: s.kolicina,
          cijeneProizvodnje: _cijeneProizvodnje,
        ),
      );
    }

    final imaRucnih =
        !izvor.jeIzdat &&
        stavkeDok.any((s) => s.materijali.any((m) => m.izdato != null));
    if (imaRucnih) {
      upozorenja.add(
        'Ručno upisane utrošene količine iz predajnice ${izvor.broj} nisu '
        'kopirane; materijal je obračunat po normativu.',
      );
    }

    return (stavke, upozorenja);
  }

  // Iz pregleda (izdat ili zaključen predajnica) forma prelazi u kopiju.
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

  // Stavke predajnice iz predajnice. Artikli se učitavaju zbog cijena i aktuelnog
  // normativa; ako artikal više ne postoji (404), normativ se gradi iz
  // predajnice. Uz stavke vraća upozorenja za korisnika (ručne izmjene koje
  // su otpale, nepoznate cijene).
  Future<(List<_StavkaArtikla>, List<String>)> _stavkeIz(
    int firmaId,
    Predajnica dok,
  ) async {
    final stavkeDok = dok.stavke;
    final izdat = dok.jeIzdat;
    final upozorenja = <String>[];

    final artikli = await Future.wait(
      stavkeDok.map((s) async {
        // Za izdata predajnica važi normativ kako je bio pri izdavanju.
        if (izdat) return null;
        try {
          return await _articlesService.fetchArticle(firmaId, s.articleId);
        } on ApiException catch (e) {
          // Samo obrisan artikal ide na normativ iz predajnice. Greška mreže
          // ili servera prekida učitavanje (uz "Pokušaj ponovo"), inače bi
          // materijali bili prikazani sa cijenom 0.
          if (e.statusCode == 404) return null;
          rethrow;
        }
      }),
    );

    for (var i = 0; i < stavkeDok.length; i++) {
      final s = stavkeDok[i];
      final artikal = artikli[i];
      if (izdat) continue;

      if (artikal == null) {
        upozorenja.add(
          'Proizvod ${s.naziv} više ne postoji u šifarniku. Prikazan je '
          'normativ iz predajnice.',
        );
        continue;
      }

      // U predajnici u pripremi `izdato` postoji samo za ručne izmjene. Ako je
      // sirovina u međuvremenu izbačena iz normativa, izmjena otpada.
      final uNormativu = artikal.normativi
          .where((n) => n.id != null)
          .map((n) => n.id)
          .toSet();
      for (final m in s.materijali) {
        if (m.izdato == null || uNormativu.contains(m.bomItemId)) continue;
        upozorenja.add(
          '${s.naziv}: sirovina ${m.naziv} više nije u normativu, pa je '
          'ručno upisana količina (${_formatKolicina(m.izdato!)} ${m.jm}) '
          'uklonjena. Promjena se snima kad sačuvate dok.',
        );
      }
    }

    final stavke = List.generate(stavkeDok.length, (i) {
      final s = stavkeDok[i];
      final artikal =
          artikli[i] ??
          Artikal(
            id: s.articleId,
            tip: tipGotovProizvod,
            sifra: s.sifra,
            naziv: s.naziv,
            jm: s.jm,
            normativi: s.materijali
                .map(
                  (m) => Normativ(
                    id: m.bomItemId,
                    materialId: m.materialId,
                    naziv: m.naziv,
                    // Cijena po kojoj je materijal utrošen (Proizvodnja u toku).
                    cijena: m.prosjecnaCijena ?? 0,
                    kolicina: m.norma,
                    jm: m.jm,
                  ),
                )
                .toList(),
          );

      return _StavkaArtikla(
        artikal: artikal,
        kolicina: s.kolicina,
        cijeneProizvodnje: _cijeneProizvodnje,
        cijenaIzPredajnice: {
          for (final m in s.materijali)
            if (m.prosjecnaCijena != null) m.bomItemId: m.prosjecnaCijena!,
        },
        izdatoRucno: {
          for (final m in s.materijali)
            if (m.izdato != null) m.bomItemId: m.izdato!,
        },
        // Samo kod izdate predajnice: u izradi je `value` trenutni prosjek ×
        // količina, pa se računa iz izdate količine koju korisnik mijenja.
        izdataVrijednost: {
          if (izdat)
            for (final m in s.materijali)
              if ((m.vrijednostUtroska ?? m.vrijednost) != null)
                m.bomItemId: (m.vrijednostUtroska ?? m.vrijednost)!,
        },
      );
    });

    return (stavke, upozorenja);
  }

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

    final rezultat = await showDialog<(Artikal, double)>(
      context: context,
      barrierColor: const Color(0x800F172A),
      builder: (context) => DodajProizvodDialog(
        firmaId: firmaId,
        cijenaPoKomadu: _cijenaPoKomadu,
      ),
    );
    if (rezultat == null || !mounted) return;

    final (artikal, kolicina) = rezultat;

    setState(() {
      final postojeca = stavke
          .where((s) => s.artikal.id == artikal.id)
          .firstOrNull;

      // Isti artikal dodat ponovo -> samo se povećava količina
      // (API ne dozvoljava ponavljanje proizvoda na predajnici).
      if (postojeca != null) {
        postojeca.kolicina.text = _formatKolicina(postojeca.kol + kolicina);
        postojeca.osvjeziIzdato();
      } else {
        stavke.add(
          _StavkaArtikla(
            artikal: artikal,
            kolicina: kolicina,
            cijeneProizvodnje: _cijeneProizvodnje,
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
    if (brojController.text.trim().isEmpty) {
      return 'Unesite broj predajnice.';
    }
    if (stavke.isEmpty) return 'Dodajte bar jedan artikal.';
    if (stavke.any((s) => s.kol <= 0)) {
      return 'Količina svakog artikla mora biti veća od 0.';
    }
    return null;
  }

  // Snima predajnica (kreira ili mijenja) i vraća ga; null ako nije uspjelo.
  Future<Predajnica?> _sacuvaj() async {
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
          ? await _service.createPredajnica(
              firmaId,
              date: _datum,
              receiptNumber: brojController.text.trim(),
              issuedBy: izdaoController.text,
              signedBy: potpisaoController.text,
              items: items,
            )
          : await _service.updatePredajnica(
              firmaId,
              _dokId!,
              date: _datum,
              receiptNumber: brojController.text.trim(),
              issuedBy: izdaoController.text,
              signedBy: potpisaoController.text,
              items: items,
            );

      _promijenjeno = true;
      _dok = dok;
      _dokId = dok.id;
      // Kopija je sad pravi predajnica; "Pokušaj ponovo" ne smije kopirati opet.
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
        naslov: 'Sačuvaj i izdaj predajnicu?',
        tekst:
            'Predajnica se snima i izdaje: materijal se skida sa proizvodnje '
            'u toku po prosječnoj cijeni, a gotovi proizvodi se dodaju u '
            'magacin gotovih proizvoda. Poslije izdavanja predajnica se ne '
            'može mijenjati ni brisati.',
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
      final izdat = await _service.issuePredajnica(_firmaId!, dok.id);
      final (noveStavke, upozorenja) = await _stavkeIz(_firmaId!, izdat);
      if (!mounted) return;
      setState(() {
        _upozorenja = upozorenja;
        _postaviDokument(izdat, noveStavke);
      });
      _poruka(context, 'Predajnica ${izdat.broj} je izdata.');
    } on ApiException catch (e) {
      // Predajnica je sačuvan, ali nije izdat (npr. nema dovoljno zalihe).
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
    // Izdata predajnica: polja su samo za čitanje, malo tamnija.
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

  // ---- Podaci o predajnici ----------------------------------------------

  Widget _buildPodaci() {
    return _kartica(
      naslov: 'Podaci o predajnici',
      ikona: Icons.assignment_outlined,
      dijete: LayoutBuilder(
        builder: (context, c) {
          final siroko = c.maxWidth >= 560;
          final datum = _datumPolje();
          final broj = _polje(
            'Broj predajnice',
            brojController,
            ikona: Icons.tag_rounded,
            hint: 'npr. PR-001',
            poljeApi: 'receipt_number',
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
            ],
          );
        },
      ),
    );
  }

  // ---- Proizvodi ------------------------------------------------------

  static const List<(String, int)> _koloneProizvoda = [
    ('#', 4),
    ('Proizvod', 34),
    ('Količina', 18),
    ('Cijena koštanja', 16),
  ];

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
            ? 'Predajnica nema proizvoda.'
            : 'Dodajte gotove proizvode predate iz proizvodnje. Utrošeni '
                  'materijal se računa iz njihovog normativa.',
        akcija: _samoPregled ? null : dodaj,
      );
    } else {
      sadrzaj = LayoutBuilder(
        builder: (context, c) {
          final sirinaAkcija = _samoPregled ? 0.0 : 52.0;
          if (c.maxWidth >= 560) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _zaglavljeKolona(_koloneProizvoda, sirinaAkcija),
                for (int i = 0; i < stavke.length; i++)
                  _redProizvoda(i, sirinaAkcija),
              ],
            );
          }
          return Column(
            children: [
              for (int i = 0; i < stavke.length; i++) _karticaProizvoda(i),
            ],
          );
        },
      );
    }

    return _kartica(
      naslov: 'Proizvodi',
      ikona: Icons.inventory_2_outlined,
      opis: stavke.isEmpty ? null : 'Gotovi proizvodi predati u magacin',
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
            _celija(_koloneProizvoda, 1, _proizvodNaziv(s.artikal)),
            _celija(
              _koloneProizvoda,
              2,
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _malaPolje(
                    s.kolicina,
                    jedinica: s.artikal.jm,
                    onChanged: (_) => setState(s.osvjeziIzdato),
                  ),
                ),
              ),
            ),
            _celija(
              _koloneProizvoda,
              3,
              Text(
                '${_format(s.cijenaKostanja)} €',
                style: _brojStil.copyWith(
                  fontWeight: FontWeight.w700,
                  color: MagacinBoje.naslov,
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
              Expanded(child: _proizvodNaziv(s.artikal, maxLines: 2)),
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
                    const Text(
                      'KOLIČINA',
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 0.7,
                        fontWeight: FontWeight.w800,
                        color: MagacinBoje.svijetlo,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: 150,
                        child: _malaPolje(
                          s.kolicina,
                          jedinica: s.artikal.jm,
                          onChanged: (_) => setState(s.osvjeziIzdato),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'CIJENA KOŠTANJA',
                    style: TextStyle(
                      fontSize: 9.5,
                      letterSpacing: 0.7,
                      fontWeight: FontWeight.w800,
                      color: MagacinBoje.svijetlo,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_format(s.cijenaKostanja)} €',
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
        ],
      ),
    );
  }

  // ---- Trebovani materijali ------------------------------------------

  static const List<(String, int)> _koloneMaterijala = [
    ('#', 4),
    ('Materijal', 30),
    ('Norma', 12),
    ('Po normativu', 14),
    ('Utrošeno', 22),
    ('Cijena', 12),
    ('Vrijednost', 14),
  ];

  double get _ukupnoMaterijal {
    double ukupno = 0;
    for (final s in stavke) {
      for (final n in s.materijali) {
        ukupno += s.vrijednost(n);
      }
    }
    return ukupno;
  }

  int get _brojMaterijala => stavke.fold(0, (z, s) => z + s.materijali.length);

  // Polje "izdato" sa dugmetom za vraćanje na traženu količinu.
  Widget _izdatoPolje(_StavkaArtikla s, Normativ n) {
    final id = n.id!;
    final rucno = s.rucno.contains(id);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: _malaPolje(
            s.izdato[id]!,
            jedinica: _samoPregled ? n.jm : null,
            istaknuto: rucno && !_samoPregled,
            onChanged: (_) => setState(() => s.rucno.add(id)),
          ),
        ),
        if (!_samoPregled)
          SizedBox(
            width: 34,
            child: AnimatedOpacity(
              duration: hoverTrajanje,
              opacity: rucno ? 1 : 0,
              child: IgnorePointer(
                ignoring: !rucno,
                child: IconButton(
                  tooltip: 'Vrati na količinu po normativu',
                  visualDensity: VisualDensity.compact,
                  color: _nacrt,
                  onPressed: () => setState(() {
                    s.rucno.remove(id);
                    s.osvjeziIzdato();
                  }),
                  icon: const Icon(Icons.undo_rounded, size: 18),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMaterijali() {
    if (stavke.isEmpty) {
      return _kartica(
        naslov: 'Utrošeni materijal',
        ikona: Icons.move_down_rounded,
        padding: EdgeInsets.zero,
        dijete: _prazno(
          Icons.category_outlined,
          'Nema materijala',
          'Materijal se prikazuje automatski kad dodate proizvod.',
        ),
      );
    }

    return _kartica(
      naslov: 'Utrošeni materijal',
      ikona: Icons.move_down_rounded,
      opis: 'Iz proizvodnje u toku, po normativu proizvoda',
      padding: EdgeInsets.zero,
      dijete: LayoutBuilder(
        builder: (context, c) =>
            c.maxWidth >= 640 ? _tabelaMaterijala() : _karticeMaterijala(),
      ),
    );
  }

  Widget _tabelaMaterijala() {
    final redovi = <Widget>[];
    var rb = 0;

    for (final s in stavke) {
      // Red grupe: proizvod za koji je materijal.
      redovi.add(
        Container(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          decoration: const BoxDecoration(
            color: Color(0xFFF4FAFA),
            border: Border(
              bottom: BorderSide(color: MagacinBoje.linijaSvijetla),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.subdirectory_arrow_right_rounded,
                size: 15,
                color: _akcent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${s.artikal.naziv}  ·  ${_formatKolicina(s.kol)} ${s.artikal.jm}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _akcentTamni,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      for (final n in s.materijali) {
        rb++;
        final broj = rb;
        redovi.add(
          HoverRed(
            akcent: _akcent,
            visina: 58,
            builder: (hover) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  _celija(
                    _koloneMaterijala,
                    0,
                    Text(
                      '$broj',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: MagacinBoje.svijetlo,
                      ),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    1,
                    Text(
                      n.naziv,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: MagacinBoje.naslov,
                      ),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    2,
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_formatKolicina(n.kolicina)} ${n.jm}',
                        style: _brojStil.copyWith(color: MagacinBoje.priguseno),
                      ),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    3,
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_formatKolicina(s.trazeno(n))} ${n.jm}',
                        style: _brojStil.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    4,
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: _izdatoPolje(s, n),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    5,
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_format(s.cijena(n))} €',
                        style: _brojStil,
                      ),
                    ),
                  ),
                  _celija(
                    _koloneMaterijala,
                    6,
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${_format(s.vrijednost(n))} €',
                        style: _brojStil.copyWith(
                          fontWeight: FontWeight.w800,
                          color: MagacinBoje.naslov,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _zaglavljeKolona(_koloneMaterijala, 0),
        ...redovi,
        _ukupnoRed(),
      ],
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
              'Ukupna vrijednost materijala',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _akcentTamni,
              ),
            ),
          ),
          Text(
            '${_format(_ukupnoMaterijal)} €',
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

  Widget _karticeMaterijala() {
    Widget metrika(String naziv, String vrijednost, {bool jaka = false}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            naziv.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              letterSpacing: 0.7,
              fontWeight: FontWeight.w800,
              color: MagacinBoje.svijetlo,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              vrijednost,
              style: _brojStil.copyWith(
                fontWeight: jaka ? FontWeight.w800 : FontWeight.w600,
                color: jaka ? MagacinBoje.naslov : MagacinBoje.tekst,
              ),
            ),
          ),
        ],
      );
    }

    final dijelovi = <Widget>[];
    for (final s in stavke) {
      dijelovi.add(
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          color: const Color(0xFFF4FAFA),
          child: Text(
            '${s.artikal.naziv}  ·  ${_formatKolicina(s.kol)} ${s.artikal.jm}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _akcentTamni,
            ),
          ),
        ),
      );
      for (final n in s.materijali) {
        dijelovi.add(
          Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: MagacinBoje.linijaSvijetla),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  n.naziv,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: MagacinBoje.naslov,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: metrika(
                        'Norma',
                        '${_formatKolicina(n.kolicina)} ${n.jm}',
                      ),
                    ),
                    Expanded(
                      child: metrika(
                        'Po normativu',
                        '${_formatKolicina(s.trazeno(n))} ${n.jm}',
                      ),
                    ),
                    Expanded(
                      child: metrika(
                        'Vrijednost',
                        '${_format(s.vrijednost(n))} €',
                        jaka: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      'UTROŠENO',
                      style: TextStyle(
                        fontSize: 9.5,
                        letterSpacing: 0.7,
                        fontWeight: FontWeight.w800,
                        color: MagacinBoje.svijetlo,
                      ),
                    ),
                    const Spacer(),
                    SizedBox(width: 170, child: _izdatoPolje(s, n)),
                  ],
                ),
              ],
            ),
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [...dijelovi, _ukupnoRed()],
    );
  }

  // ---- Desna kolona: tok materijala, potpisi, sažetak ----------------

  Widget _buildTok() {
    final izvor = _dok?.izvor?.naziv ?? 'Proizvodnja u toku';
    final odrediste = _dok?.odrediste?.naziv ?? 'Magacin gotovih proizvoda';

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
          mjesto('Izdaje', izvor, _dok?.izvor?.tip ?? 'production'),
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
          mjesto('Prima', odrediste, _dok?.odrediste?.tip ?? 'finished_goods'),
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
          red('Stavki materijala', '$_brojMaterijala'),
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
                    'Vrijednost materijala',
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
                      '${_format(_ukupnoMaterijal)} €',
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

    const poljaForme = {'receipt_number', 'date', 'issued_by', 'signed_by'};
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
  // odštampani predajnica odgovarao onome što je na ekranu.
  Future<void> _stampaj() async {
    final dok = _samoPregled ? _dok : await _sacuvaj();
    if (dok == null || !mounted) return;

    final broj = dok.broj.trim();
    final firma = _firmaController.izabranaFirma.value;
    await prikaziPregledStampe(
      context,
      naslov: 'Predajnica $broj',
      nazivFajla: pdfNazivFajla('predajnica_${broj.isEmpty ? dok.id : broj}'),
      napravi: (format) =>
          napraviPredajnicuPdf(predajnica: dok, firma: firma, format: format),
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
    // Nov predajnica (još nije snimljen) se ne štampa.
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
        ? 'Predajnica ${n.broj}'
        : _kopijaBroj != null
        ? 'Kopija predajnice $_kopijaBroj'
        : 'Nova predajnica';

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
                      'PREDAJNICA',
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
      const SizedBox(height: 20),
      _buildMaterijali(),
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
                              'zaključena. Predajnica se više ne može '
                              'mijenjati.'
                        : 'Predajnica je izdata i više se ne može mijenjati.',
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
                    'Kopija predajnice ${_kopijaBroj!.isEmpty ? '' : '$_kopijaBroj '}'
                    '— unesite broj nove predajnice. Materijal je obračunat po '
                    'trenutnom normativu i cijenama.',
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
