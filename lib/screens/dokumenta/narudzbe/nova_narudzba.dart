import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../controllers/auth_controller.dart';
import '../../../controllers/firma_controller.dart';
import '../../../models/article.dart';
import '../../../models/auth_models.dart';
import '../../../models/company.dart';
import '../../../models/narudzba.dart';
import '../../../models/partner.dart';
import '../../../services/articles_service.dart';
import '../../../services/narudzbe_service.dart';
import '../../../services/partners_service.dart';
import '../../../services/purchase_calculations_service.dart';
import '../../../stampa/pdf_zajednicko.dart';
import '../../../widgets/bogati_tekst/bogati_editor.dart';
import '../../../widgets/logo.dart';
import '../../../widgets/magacin_ui.dart';
import '../../../widgets/zec_jezik.dart';
import 'narudzba_ui.dart';

// Nova narudžba dobavljaču (bez argumenata), pregled poslane (argument:
// id narudžbe) ili nova narudžba popunjena podacima postojeće
// (argument: KopijaNarudzbe). Nakon slanja vraća true.

class KopijaNarudzbe {
  final int id;
  const KopijaNarudzbe(this.id);
}

const Color _akcent = akcentAplikacije;
const Color _akcentSvijetlo = akcentSvijetlo;
const int _maxZnakova = 5000;

final RegExp _mejlRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

double? _parsirajKolicinu(String tekst) {
  final t = tekst.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

class _Stavka {
  final Key kljuc = UniqueKey();
  final TextEditingController kolicina;
  Artikal? artikal;

  _Stavka({this.artikal, String kolicina = ''})
    : kolicina = TextEditingController(text: kolicina);

  void dispose() => kolicina.dispose();
}

class NovaNarudzbaScreen extends StatefulWidget {
  const NovaNarudzbaScreen({super.key});

  @override
  State<NovaNarudzbaScreen> createState() => _NovaNarudzbaScreenState();
}

class _NovaNarudzbaScreenState extends State<NovaNarudzbaScreen> {
  final NarudzbeService _service = NarudzbeService();
  final PurchaseCalculationsService _kalkulacije =
      PurchaseCalculationsService();
  final PartnersService _partneri = PartnersService();
  final Company? _firma = Get.find<FirmaController>().izabranaFirma.value;

  // Pregled poslane narudžbe (samo čitanje).
  int? _pregledId;
  Narudzba? _narudzba;
  bool _poslanoPonovo = false;
  int? _kopijaId;

  bool _ucitavanje = true;
  String? _greskaUcitavanja;

  List<Partner> _dobavljaci = [];
  Partner? _dobavljac;
  final TextEditingController _email = TextEditingController();
  bool _zapamtiMejl = false;
  String _jezik = jezikPodrazumijevani;
  final List<_Stavka> _stavke = [_Stavka()];
  late final BogatiKontroler _poruka;
  String _pocetnaPoruka = '';

  bool _saljem = false;
  String? _greskaForme;

  // Prevod uživo (strani jezik): zadnji pregled sa servera i ključ
  // (jezik + stavke + poruka) za koji važi.
  PregledPrevoda? _prevod;
  String? _kljucPrevoda;
  String? _kljucZahtjeva;
  Timer? _tajmerPrevoda;
  bool _prevodiSe = false;
  String? _greskaPrevoda;
  int _zahtjevPrevoda = 0;
  bool _prikaziOriginal = false;
  Map<String, List<String>> _greskePolja = const {};

  bool get _samoPregled => _pregledId != null;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is int) _pregledId = args;
    if (args is KopijaNarudzbe) _kopijaId = args.id;
    _poruka = BogatiKontroler(dokument: _standardna());
    _email.addListener(() => setState(() {}));
    _poruka.addListener(_zakaziPrevod);
    _ucitaj();
  }

  // Svaka izmjena forme provjeri treba li novi prevod (zahtjev ide samo kad
  // se jezik, stavke ili poruka promijene).
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _zakaziPrevod();
  }

  @override
  void dispose() {
    _tajmerPrevoda?.cancel();
    _email.dispose();
    _poruka.dispose();
    for (final s in _stavke) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _ucitaj() async {
    final firma = _firma;
    setState(() {
      _ucitavanje = true;
      _greskaUcitavanja = null;
    });
    if (firma == null) {
      setState(() {
        _ucitavanje = false;
        _greskaUcitavanja = 'Nije izabrana firma.';
      });
      return;
    }
    try {
      if (_pregledId != null) {
        _narudzba = await _service.fetchNarudzba(firma.id, _pregledId!);
      } else {
        final dobavljaci = await _kalkulacije.fetchSuppliers(firma.id);
        _dobavljaci = dobavljaci.where((d) => !d.jeObrisan).toList();
        if (_kopijaId != null) {
          _popuniIzKopije(await _service.fetchNarudzba(firma.id, _kopijaId!));
        }
        _pocetnaPoruka = _poruka.text;
      }
    } on ApiException catch (e) {
      _greskaUcitavanja = e.message;
    }
    if (mounted) setState(() => _ucitavanje = false);
  }

  void _popuniIzKopije(Narudzba n) {
    var d = _dobavljaci.where((x) => x.id == n.supplierId).firstOrNull;
    if (d == null && n.supplierId != null) {
      d = Partner(id: n.supplierId!, naziv: n.dobavljac, email: n.email);
      _dobavljaci = [d, ..._dobavljaci];
    }
    _dobavljac = d;
    _email.text = n.email;
    _jezik = jezikZaIzbor(n.jezik);
    for (final s in _stavke) {
      s.dispose();
    }
    _stavke
      ..clear()
      ..addAll([
        for (final s in n.stavke)
          _Stavka(
            artikal: Artikal(
              id: s.articleId,
              sifra: '',
              naziv: s.naziv,
              jm: s.jm,
            ),
            kolicina: pdfKolicina(s.kolicina),
          ),
      ]);
    if (_stavke.isEmpty) _stavke.add(_Stavka());
    _poruka.postaviDokument(n.dokument);
  }

  bool get _imaIzmjena =>
      !_samoPregled &&
      (_dobavljac != null ||
          _stavke.any(
            (s) => s.artikal != null || s.kolicina.text.trim().isNotEmpty,
          ) ||
          _poruka.text != _pocetnaPoruka);

  Future<void> _nazad() async {
    if (_saljem) return;
    if (_imaIzmjena) {
      final odbaci = await showDialog<bool>(
        context: context,
        builder: (_) => const PotvrdaDijalog(
          naslov: 'Odbaciti narudžbu?',
          tekst: 'Narudžba nije poslana. Uneseni podaci biće izgubljeni.',
          dugme: 'Odbaci',
          ikona: Icons.delete_outline_rounded,
          opasno: true,
        ),
      );
      if (odbaci != true) return;
    }
    Get.back(result: _poslanoPonovo);
  }

  // ---------------------------------------------------------------------
  // Predlošci i ubacivanje u poruku
  // ---------------------------------------------------------------------

  String get _nazivFirme => _firma?.name ?? '';

  String get _imeKorisnika {
    if (!Get.isRegistered<AuthController>()) return '';
    return Get.find<AuthController>().user.value?.name ?? '';
  }

  String get _potpis => [
    'Srdačan pozdrav,',
    if (_imeKorisnika.isNotEmpty) _imeKorisnika,
    if (_nazivFirme.isNotEmpty) '**$_nazivFirme**',
  ].join('\n');

  List<String> get _redoviArtikala => [
    for (final s in _stavke)
      if (s.artikal != null)
        '$oznakaListe${s.artikal!.naziv}'
            '${_parsirajKolicinu(s.kolicina.text) == null ? '' : ' — ${s.kolicina.text.trim()} ${s.artikal!.jm}'}',
  ];

  BogatiDokument _standardna() => BogatiDokument.izPredloska(
    'Poštovani,\n\n'
    'molimo Vas da nam isporučite artikle navedene u narudžbi '
    '(PDF u prilogu).\n'
    'Molimo potvrdu prijema narudžbe i okvirni **rok isporuke**.\n\n'
    '$_potpis',
  );

  List<PredlozakTeksta> get _predlosci => [
    PredlozakTeksta(
      'Standardna narudžba',
      'Kratka, uljudna poruka uz PDF narudžbe',
      Icons.mail_outline_rounded,
      _standardna,
    ),
    PredlozakTeksta(
      'Narudžba sa spiskom',
      'Artikli i količine i u samom tekstu mejla',
      Icons.format_list_bulleted_rounded,
      () {
        final spisak = _redoviArtikala;
        return BogatiDokument.izPredloska(
          'Poštovani,\n\n'
          'naručujemo sljedeće artikle:\n\n'
          '${spisak.isEmpty ? '$oznakaListe…' : spisak.join('\n')}\n\n'
          'Narudžba u PDF formatu je u prilogu. Molimo potvrdu i '
          '**rok isporuke**.\n\n'
          '$_potpis',
        );
      },
    ),
    PredlozakTeksta(
      'Hitna narudžba',
      'Istaknut zahtjev za isporuku što prije',
      Icons.bolt_rounded,
      () => BogatiDokument.izPredloska(
        '# Hitna narudžba\n'
        'Poštovani,\n\n'
        '> **Molimo isporuku u najkraćem mogućem roku.**\n\n'
        'U prilogu je narudžba repromaterijala. Molimo da nam što prije '
        'potvrdite raspoloživost robe i tačan termin isporuke.\n\n'
        'Hvala na razumijevanju.\n\n'
        '$_potpis',
      ),
    ),
    PredlozakTeksta(
      'Upit za ponudu',
      'Traži cijenu, rok isporuke i uslove plaćanja',
      Icons.request_quote_outlined,
      () => BogatiDokument.izPredloska(
        'Poštovani,\n\n'
        'molimo Vas za **ponudu** za artikle iz priložene narudžbe:\n\n'
        '${oznakaListe}cijenu po jedinici mjere\n'
        '${oznakaListe}rok isporuke\n'
        '${oznakaListe}uslove plaćanja\n\n'
        'Unaprijed hvala.\n\n'
        '$_potpis',
      ),
    ),
  ];

  // Ubačeni spisak počinje u novom redu ako kursor nije na početku reda.
  String _uNovomRedu(String tekst) {
    final sel = _poruka.selection;
    final p = sel.isValid ? sel.start : _poruka.text.length;
    final naPocetku = p == 0 || _poruka.text[p - 1] == '\n';
    return naPocetku ? tekst : '\n$tekst';
  }

  List<UbacivanjeTeksta> get _ubacivanja => [
    UbacivanjeTeksta(
      'Spisak artikala',
      Icons.format_list_bulleted_rounded,
      () => _uNovomRedu(
        _redoviArtikala.isEmpty ? '$oznakaListe…' : _redoviArtikala.join('\n'),
      ),
    ),
    UbacivanjeTeksta(
      'Naziv dobavljača',
      Icons.storefront_outlined,
      () => _dobavljac?.naziv ?? '',
      stil: const StilZnaka(podebljano: true),
    ),
    UbacivanjeTeksta(
      'Naziv naše firme',
      Icons.business_rounded,
      () => _nazivFirme,
      stil: const StilZnaka(podebljano: true),
    ),
    UbacivanjeTeksta(
      'Današnji datum',
      Icons.today_rounded,
      () => datumNarudzbe(DateTime.now(), saVremenom: false),
    ),
    UbacivanjeTeksta(
      'Rok isporuke (+7 dana)',
      Icons.local_shipping_outlined,
      () =>
          'Molimo isporuku najkasnije do '
          '${datumNarudzbe(DateTime.now().add(const Duration(days: 7)), saVremenom: false)}.',
    ),
    UbacivanjeTeksta(
      'Potpis',
      Icons.draw_outlined,
      () => _uNovomRedu(_potpis.replaceAll('**', '')),
    ),
  ];

  // ---------------------------------------------------------------------
  // Forma
  // ---------------------------------------------------------------------

  void _izaberiDobavljaca(int? id) {
    final d = _dobavljaci.where((x) => x.id == id).firstOrNull;
    setState(() {
      _dobavljac = d;
      _email.text = d?.email ?? '';
      _zapamtiMejl = false;
      _greskaForme = null;
      _greskePolja = const {};
    });
    if (d != null) _ucitajJezikDobavljaca(d.id);
  }

  // Jezik zadnje narudžbe ovom dobavljaču (pamti se na ovom uređaju).
  String _kljucJezika(int dobavljacId) =>
      'narudzba_jezik_${_firma?.id}_$dobavljacId';

  Future<void> _ucitajJezikDobavljaca(int dobavljacId) async {
    try {
      final p = await SharedPreferences.getInstance();
      final jezik = p.getString(_kljucJezika(dobavljacId));
      if (!mounted || _dobavljac?.id != dobavljacId) return;
      setState(() => _jezik = jezikZaIzbor(jezik));
    } catch (_) {}
  }

  Future<void> _zapamtiJezik(int dobavljacId, String jezik) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kljucJezika(dobavljacId), jezik);
    } catch (_) {}
  }

  bool get _mejlIzmijenjen {
    final d = _dobavljac;
    if (d == null) return false;
    final novi = _email.text.trim();
    return novi.isNotEmpty && novi != (d.email ?? '').trim();
  }

  void _dodajStavku() => setState(() => _stavke.add(_Stavka()));

  void _ukloniStavku(_Stavka s) {
    setState(() {
      _stavke.remove(s);
      s.dispose();
      if (_stavke.isEmpty) _stavke.add(_Stavka());
    });
  }

  (List<StavkaNarudzbe>, String?) _pripremiStavke() {
    final rezultat = <StavkaNarudzbe>[];
    final vidjeni = <int>{};
    for (var i = 0; i < _stavke.length; i++) {
      final s = _stavke[i];
      final kolicina = _parsirajKolicinu(s.kolicina.text);
      if (s.artikal == null && s.kolicina.text.trim().isEmpty) continue;
      if (s.artikal == null) {
        return (const [], 'Izaberite artikal u redu ${i + 1}.');
      }
      if (kolicina == null || kolicina <= 0) {
        return (const [], 'Unesite količinu veću od nule u redu ${i + 1}.');
      }
      if (!vidjeni.add(s.artikal!.id!)) {
        return (
          const [],
          'Artikal „${s.artikal!.naziv}“ je naveden više puta — '
              'saberite količine u jedan red.',
        );
      }
      rezultat.add(
        StavkaNarudzbe(
          articleId: s.artikal!.id!,
          naziv: s.artikal!.naziv,
          jm: s.artikal!.jm,
          kolicina: kolicina,
        ),
      );
    }
    if (rezultat.isEmpty) return (const [], 'Dodajte bar jedan artikal.');
    return (rezultat, null);
  }

  // ---------------------------------------------------------------------
  // Prevod uživo
  // ---------------------------------------------------------------------

  // Ključ onoga što bi se prevelo; null kad prevod ne treba (naš jezik)
  // ili još nije moguć (nema ispravnih stavki).
  String? get _kljuc {
    if (_samoPregled || !jezikSePrevodi(_jezik)) return null;
    final (stavke, greska) = _pripremiStavke();
    if (greska != null) return null;
    final s = stavke.map((x) => '${x.articleId}:${x.kolicina}').join(',');
    return '$_jezik|$s|${_poruka.text}';
  }

  bool get _imaSvjezPrevod => _kljuc != null && _kljuc == _kljucPrevoda;

  // Slanje čeka dok se prevod ne osvježi (da dobavljač dobije baš prevod
  // iz pregleda); ako prevod nije dostupan, slanje je ipak moguće.
  bool get _cekaPrevod =>
      _kljuc != null &&
      !_imaSvjezPrevod &&
      ((_tajmerPrevoda?.isActive ?? false) || _prevodiSe);

  void _zakaziPrevod() {
    if (_ucitavanje || !mounted) return;
    final k = _kljuc;
    if (k == null) {
      _tajmerPrevoda?.cancel();
      _kljucZahtjeva = null;
      return;
    }
    if (k == _kljucZahtjeva) return;
    _kljucZahtjeva = k;
    _greskaPrevoda = null;
    _tajmerPrevoda?.cancel();
    _tajmerPrevoda = Timer(const Duration(seconds: 1), _prevedi);
  }

  Future<void> _prevedi() async {
    final firma = _firma;
    final k = _kljuc;
    if (firma == null || k == null) return;
    _tajmerPrevoda?.cancel();
    _kljucZahtjeva = k;
    final (stavke, _) = _pripremiStavke();
    final zahtjev = ++_zahtjevPrevoda;
    super.setState(() => _prevodiSe = true);
    try {
      final r = await _service.pregled(
        firma.id,
        supplierId: _dobavljac?.id,
        jezik: _jezik,
        poruka: _poruka.text,
        stavke: stavke,
      );
      // Važi samo odgovor na zadnji zahtjev.
      if (!mounted || zahtjev != _zahtjevPrevoda) return;
      _prevod = r;
      _kljucPrevoda = k;
      _greskaPrevoda = null;
    } on ApiException catch (e) {
      if (!mounted || zahtjev != _zahtjevPrevoda) return;
      _greskaPrevoda = switch (e.statusCode) {
        429 => 'Previše pregleda — prevod se osvježava za minut.',
        502 => 'Prevod trenutno nije dostupan.',
        _ => e.message,
      };
    } finally {
      if (mounted && zahtjev == _zahtjevPrevoda) {
        super.setState(() => _prevodiSe = false);
        // Pregled u editoru (i preko cijelog ekrana) se iscrta iznova.
        _poruka.osvjezi();
      }
    }
  }

  // Narudžba iz trenutnog stanja forme (za PDF i pregled mejla). Za strani
  // jezik nosi zadnji prevod (osim kad se traži original).
  Narudzba _izForme([BogatiDokument? dokument, bool original = false]) {
    final (stavke, _) = _pripremiStavke();
    final d = dokument ?? _poruka.dokument;
    final p = _prevod;
    final prevod =
        !original && p != null && p.jezik == _jezik && jezikSePrevodi(_jezik)
        ? p
        : null;
    final prevodi = {
      for (final x in prevod?.stavke ?? const <StavkaNarudzbe>[])
        x.articleId: x,
    };
    return Narudzba(
      supplierId: _dobavljac?.id,
      dobavljac: _dobavljac?.naziv ?? '',
      email: _email.text.trim(),
      tekst: d.obicanTekst,
      jezik: _jezik,
      prevedenTekst: prevod?.prevedenTekst,
      naslovMejla: prevod?.naslov,
      dokument: d,
      stavke: [
        for (final x in stavke)
          StavkaNarudzbe(
            articleId: x.articleId,
            naziv: x.naziv,
            jm: x.jm,
            kolicina: x.kolicina,
            prevedenNaziv: prevodi[x.articleId]?.prevedenNaziv,
            oznakaJm: prevodi[x.articleId]?.oznakaJm,
            sifra: prevodi[x.articleId]?.sifra,
          ),
      ],
      datum: DateTime.now(),
      poslao: _imeKorisnika.isEmpty ? null : _imeKorisnika,
    );
  }

  // PDF prije slanja: za strani jezik prvo se osvježi prevod.
  Future<void> _pregledPdf() async {
    if (_kljuc != null && !_imaSvjezPrevod) await _prevedi();
    if (!mounted) return;
    await pregledNarudzbePdf(context, _izForme(), _firma);
  }

  // Kalkulino prevodilac iznad poruke u pregledu mejla.
  Widget? _trakaPrevoda() {
    if (_samoPregled || !jezikSePrevodi(_jezik)) return null;
    final jezik = nazivJezika(_jezik).toLowerCase();

    final (stanje, tekst) = _kljuc == null
        ? (
            StanjePrevodioca.mirno,
            'Dodajte artikle i količine pa prevodim na $jezik.',
          )
        : _cekaPrevod
        ? (
            StanjePrevodioca.prevodi,
            _prevod == null ? 'Prevodim na $jezik' : 'Osvježavam prevod',
          )
        : _greskaPrevoda != null && !_imaSvjezPrevod
        ? (
            StanjePrevodioca.greska,
            '$_greskaPrevoda Prikazujem original; slanje i dalje radi.',
          )
        : (
            StanjePrevodioca.spremno,
            _prikaziOriginal
                ? 'Ovo je original — dobavljač dobija prevod na $jezik.'
                : 'Preveo sam na $jezik — ovo dobija dobavljač.',
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 16, 0),
      child: ZecPrevodilac(
        jezik: _jezik,
        stanje: stanje,
        tekst: tekst,
        akcija: stanje == StanjePrevodioca.spremno
            ? TextButton.icon(
                onPressed: () {
                  setState(() => _prikaziOriginal = !_prikaziOriginal);
                  _poruka.osvjezi();
                },
                icon: Icon(
                  _prikaziOriginal
                      ? Icons.translate_rounded
                      : Icons.notes_rounded,
                  size: 16,
                ),
                label: Text(
                  _prikaziOriginal ? 'Prikaži prevod' : 'Prikaži original',
                ),
                style: TextButton.styleFrom(
                  foregroundColor: MagacinBoje.zelena,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  textStyle: const TextStyle(fontWeight: FontWeight.w800),
                ),
              )
            : null,
      ),
    );
  }

  String? _provjeri() {
    final (_, greska) = _pripremiStavke();
    if (_dobavljac == null) return 'Izaberite dobavljača.';
    if (!_mejlRegex.hasMatch(_email.text.trim())) {
      return 'Unesite ispravan e-mail dobavljača.';
    }
    if (greska != null) return greska;
    if (_poruka.text.length > _maxZnakova) {
      return 'Poruka je preduga (najviše $_maxZnakova znakova).';
    }
    // Ograničenja backenda za message_document.
    final redovi = _poruka.dokument.redovi;
    if (redovi.length > 500) {
      return 'Poruka ima previše redova (najviše 500).';
    }
    if (redovi.any((r) => r.dijelovi.length > 200)) {
      return 'Jedan red poruke ima previše različitih formatiranja — '
          'uklonite dio formatiranja.';
    }
    return null;
  }

  Future<void> _posalji() async {
    final firma = _firma;
    if (firma == null || _saljem) return;
    final greska = _provjeri();
    if (greska != null) {
      setState(() {
        _greskaForme = greska;
        _greskePolja = const {};
      });
      return;
    }
    final narudzba = _izForme();

    final potvrda = await showDialog<bool>(
      context: context,
      builder: (_) => PotvrdaDijalog(
        naslov: 'Poslati narudžbu?',
        tekst:
            'Narudžba sa ${narudzba.stavke.length} '
            '${narudzba.stavke.length == 1 ? 'artiklom' : 'artikala'} biće '
            'poslana dobavljaču ${narudzba.dobavljac} na ${narudzba.email}, '
            'sa PDF-om u prilogu.',
        dugme: 'Pošalji',
        ikona: Icons.send_rounded,
        opasno: false,
      ),
    );
    if (potvrda != true || !mounted) return;

    setState(() {
      _saljem = true;
      _greskaForme = null;
      _greskePolja = const {};
    });

    final poruke = ScaffoldMessenger.of(context);
    try {
      if (_zapamtiMejl && _mejlIzmijenjen) {
        final azuriran = await _partneri.updatePartner(
          firma.id,
          VrstaPartnera.dobavljac,
          _dobavljac!.id,
          {'email': narudzba.email},
        );
        _dobavljaci = [
          for (final d in _dobavljaci) d.id == azuriran.id ? azuriran : d,
        ];
        _dobavljac = azuriran;
      }

      final poslana = await _service.posalji(
        firma.id,
        supplierId: narudzba.supplierId!,
        email: narudzba.email,
        jezik: _jezik,
        poruka: narudzba.dokument,
        stavke: narudzba.stavke,
      );

      _zapamtiJezik(narudzba.supplierId!, _jezik);
      poruke.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 440,
          backgroundColor: poslana.imaGresku
              ? MagacinBoje.crvena
              : MagacinBoje.naslov,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          content: Text(
            poslana.imaGresku
                ? 'Narudžba je sačuvana, ali mejl nije poslan'
                      '${poslana.greska == null ? '.' : ': ${poslana.greska}'}'
                : 'Narudžba ${poslana.broj ?? ''} je poslana na '
                      '${poslana.email}.',
          ),
        ),
      );
      _saljem = false;
      Get.back(result: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _greskaForme = e.message;
        _greskePolja = e.fieldErrors;
        _saljem = false;
      });
    }
  }

  Future<void> _posaljiPonovo() async {
    final firma = _firma;
    final n = _narudzba;
    if (firma == null || n?.id == null || _saljem) return;
    final izbor = await dijalogPonovnogSlanja(context, n!);
    if (izbor == null || !mounted) return;
    final (email, jezik) = izbor;
    setState(() => _saljem = true);
    final poruke = ScaffoldMessenger.of(context);
    try {
      final r = await _service.posaljiPonovo(
        firma.id,
        n.id!,
        email: email == n.email ? null : email,
        jezik: jezik == jezikZaIzbor(n.jezik) ? null : jezik,
      );
      if (!mounted) return;
      setState(() {
        _narudzba = r;
        _poslanoPonovo = true;
      });
      poruke.showSnackBar(
        SnackBar(
          content: Text(
            r.imaGresku
                ? 'Mejl ni ovaj put nije poslan'
                      '${r.greska == null ? '.' : ': ${r.greska}'}'
                : 'Narudžba ${r.broj ?? ''} je poslana na ${r.email}.',
          ),
        ),
      );
    } on ApiException catch (e) {
      poruke.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saljem = false);
    }
  }

  // ---------------------------------------------------------------------
  // UI: kartice
  // ---------------------------------------------------------------------

  Widget _kartica({
    required String naslov,
    required IconData ikona,
    required Widget dijete,
    String? opis,
    Widget? desno,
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

  Widget _poljeDobavljac() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const OznakaPolja('Dobavljač', obavezno: true),
        DropdownButtonFormField<int>(
          key: ValueKey('dob-${_dobavljac?.id}-${_dobavljaci.length}'),
          initialValue: _dobavljac?.id,
          isExpanded: true,
          borderRadius: BorderRadius.circular(12),
          dropdownColor: Colors.white,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: MagacinBoje.priguseno,
          ),
          decoration: dekoracijaPolja(
            ikona: Icons.storefront_outlined,
            errorText: _greskePolja['supplier_id']?.first,
          ),
          hint: Text(
            _dobavljaci.isEmpty
                ? 'Nema unesenih dobavljača'
                : 'Izaberite dobavljača',
            style: const TextStyle(color: MagacinBoje.svijetlo),
          ),
          items: [
            for (final d in _dobavljaci)
              DropdownMenuItem(
                value: d.id,
                child: Text(
                  d.grad == null || d.grad!.isEmpty
                      ? d.naziv
                      : '${d.naziv} (${d.grad})',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: _saljem ? null : _izaberiDobavljaca,
        ),
      ],
    );
  }

  Widget _poljeEmail() {
    final d = _dobavljac;
    final bezMejla = d != null && (d.email ?? '').trim().isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const OznakaPolja('E-mail za narudžbu', obavezno: true),
        TextField(
          controller: _email,
          enabled: d != null && !_saljem,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: dekoracijaPolja(
            hint: d == null
                ? 'Prvo izaberite dobavljača'
                : bezMejla
                ? 'Dobavljač nema mejl — unesite ga'
                : 'npr. nabavka@dobavljac.ba',
            ikona: Icons.alternate_email_rounded,
            errorText: _greskePolja['email']?.first,
            suffix: _mejlIzmijenjen && (d?.email ?? '').isNotEmpty
                ? IconButton(
                    tooltip: 'Vrati mejl dobavljača',
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    onPressed: () => setState(() {
                      _email.text = d!.email ?? '';
                      _zapamtiMejl = false;
                    }),
                  )
                : null,
          ),
        ),
        if (_mejlIzmijenjen)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _saljem
                  ? null
                  : () => setState(() => _zapamtiMejl = !_zapamtiMejl),
              child: Row(
                children: [
                  Checkbox(
                    value: _zapamtiMejl,
                    activeColor: _akcent,
                    visualDensity: VisualDensity.compact,
                    onChanged: _saljem
                        ? null
                        : (v) => setState(() => _zapamtiMejl = v ?? false),
                  ),
                  const Expanded(
                    child: Text(
                      'Sačuvaj ovaj mejl kod dobavljača',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: MagacinBoje.tekst,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _karticaDobavljac(bool siroko) {
    return _kartica(
      naslov: 'Dobavljač',
      ikona: Icons.storefront_rounded,
      opis: 'Kome se šalje narudžba',
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (siroko)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _poljeDobavljac()),
                const SizedBox(width: 16),
                Expanded(child: _poljeEmail()),
              ],
            )
          else ...[
            _poljeDobavljac(),
            const SizedBox(height: 14),
            _poljeEmail(),
          ],
          const SizedBox(height: 14),
          if (siroko)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: _poljeJezika()),
                const SizedBox(width: 16),
                Expanded(child: _opisJezika()),
              ],
            )
          else ...[
            _poljeJezika(),
            const SizedBox(height: 8),
            _opisJezika(),
          ],
        ],
      ),
    );
  }

  Widget _poljeJezika() => PoljeJezika(
    vrijednost: _jezik,
    errorText: _greskePolja['language']?.first,
    onChanged: _saljem ? null : (v) => setState(() => _jezik = v),
  );

  // Kalkulino sa zastavom izabranog jezika objašnjava šta će se desiti.
  Widget _opisJezika() {
    final prevod = jezikSePrevodi(_jezik);
    return ZecPrevodilac(
      jezik: _jezik,
      stanje: StanjePrevodioca.mirno,
      visinaZeca: 96,
      tekst: prevod
          ? 'Pišite na našem jeziku — sve ću prevesti na '
                '${nazivJezika(_jezik).toLowerCase()}.'
          : 'Šaljem bez prevoda, tačno kako napišete.',
    );
  }

  Widget _redStavke(int i, bool siroko) {
    final s = _stavke[i];
    final firma = _firma!;

    final artikal = _ArtikalPolje(
      key: ValueKey('art-${s.kljuc}'),
      companyId: firma.id,
      artikal: s.artikal,
      enabled: !_saljem,
      errorText: _greskePolja['items.$i.article_id']?.first,
      onIzaberi: (a) => setState(() {
        s.artikal = a;
        _greskaForme = null;
      }),
    );

    final jm = Container(
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: s.artikal == null ? MagacinBoje.zaglavlje : _akcentSvijetlo,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MagacinBoje.linija),
      ),
      child: Text(
        s.artikal?.jm ?? 'JM',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: s.artikal == null ? MagacinBoje.svijetlo : _akcent,
        ),
      ),
    );

    final kolicina = TextField(
      controller: s.kolicina,
      enabled: !_saljem,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      decoration: dekoracijaPolja(
        hint: '0',
        errorText: _greskePolja['items.$i.quantity']?.first,
      ),
      onChanged: (_) => setState(() => _greskaForme = null),
    );

    final ukloni = IkonaAkcija(
      ikona: Icons.delete_outline_rounded,
      poruka: 'Ukloni red',
      boja: MagacinBoje.crvena,
      onTap: _saljem ? null : () => _ukloniStavku(s),
    );

    final broj = SizedBox(
      width: 26,
      child: Text(
        '${i + 1}.',
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: MagacinBoje.svijetlo,
        ),
      ),
    );

    if (siroko) {
      return Padding(
        key: s.kljuc,
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.only(top: 15), child: broj),
            Expanded(child: artikal),
            const SizedBox(width: 10),
            SizedBox(width: 76, child: jm),
            const SizedBox(width: 10),
            SizedBox(width: 150, child: kolicina),
            const SizedBox(width: 10),
            Padding(padding: const EdgeInsets.only(top: 7), child: ukloni),
          ],
        ),
      );
    }

    return Container(
      key: s.kljuc,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MagacinBoje.pozadina,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: MagacinBoje.linijaSvijetla),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              broj,
              const Text(
                'Artikal',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: MagacinBoje.priguseno,
                ),
              ),
              const Spacer(),
              ukloni,
            ],
          ),
          const SizedBox(height: 8),
          artikal,
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 76, child: jm),
              const SizedBox(width: 10),
              Expanded(child: kolicina),
            ],
          ),
        ],
      ),
    );
  }

  Widget _karticaArtikli(bool siroko) {
    final izabrano = _stavke.where((s) => s.artikal != null).length;
    return _kartica(
      naslov: 'Artikli',
      ikona: Icons.category_rounded,
      opis: 'Repromaterijal i količine — JM se preuzima od artikla',
      desno: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: izabrano == 0 ? MagacinBoje.zaglavlje : _akcentSvijetlo,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          '$izabrano',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: izabrano == 0 ? MagacinBoje.svijetlo : _akcent,
          ),
        ),
      ),
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (siroko)
            const Padding(
              padding: EdgeInsets.only(left: 26, bottom: 6, right: 44),
              child: Row(
                children: [
                  Expanded(child: _NaslovKolone('Artikal repromaterijala')),
                  SizedBox(width: 10),
                  SizedBox(width: 76, child: _NaslovKolone('JM')),
                  SizedBox(width: 10),
                  SizedBox(
                    width: 150,
                    child: _NaslovKolone('Količina', desno: true),
                  ),
                ],
              ),
            ),
          for (var i = 0; i < _stavke.length; i++) _redStavke(i, siroko),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _saljem ? null : _dodajStavku,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Dodaj artikal'),
              style: TextButton.styleFrom(
                foregroundColor: _akcent,
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _karticaPoruka() {
    return _kartica(
      naslov: 'Poruka dobavljaču',
      ikona: Icons.edit_note_rounded,
      opis:
          'Tekst mejla — formatirajte, ubacite podatke ili izaberite predložak',
      padding: const EdgeInsets.all(16),
      dijete: BogatiEditor(
        kontroler: _poruka,
        hint: 'Napišite poruku dobavljaču…',
        enabled: !_saljem,
        errorText: _greskePolja['message']?.first,
        maxZnakova: _maxZnakova,
        predlosci: _predlosci,
        ubacivanja: _ubacivanja,
        pregled: (d) => PregledMejla(
          narudzba: _izForme(d, _prikaziOriginal),
          firma: _firma,
          traka: _trakaPrevoda(),
        ),
      ),
    );
  }

  Widget _red(String oznaka, String vrijednost, {Color? boja}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 86,
          child: Text(
            oznaka,
            style: const TextStyle(
              fontSize: 12.5,
              color: MagacinBoje.priguseno,
            ),
          ),
        ),
        Expanded(
          child: Text(
            vrijednost,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: boja ?? MagacinBoje.naslov,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sazetak() {
    final (stavke, _) = _pripremiStavke();
    final rijeci = RegExp(r'\S+').allMatches(_poruka.text).length;
    final greska = _provjeri();
    return _kartica(
      naslov: 'Sažetak',
      ikona: Icons.fact_check_outlined,
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _red('Dobavljač', _dobavljac?.naziv ?? '—'),
          _red('E-mail', _email.text.trim().isEmpty ? '—' : _email.text.trim()),
          _red('Artikala', '${stavke.length}'),
          _red('Jezik', nazivJezika(_jezik)),
          if (jezikSePrevodi(_jezik))
            _red(
              'Prevod',
              _kljuc == null
                  ? '—'
                  : _cekaPrevod
                  ? 'Prevodim…'
                  : _imaSvjezPrevod
                  ? 'Spreman'
                  : _greskaPrevoda != null
                  ? 'Nije dostupan'
                  : '—',
              boja: _imaSvjezPrevod
                  ? MagacinBoje.zelena
                  : _greskaPrevoda != null
                  ? MagacinBoje.narandzasta
                  : null,
            ),
          _red('Poruka', '$rijeci ${rijeci == 1 ? 'riječ' : 'riječi'}'),
          _red('Prilog', 'Narudzba.pdf', boja: MagacinBoje.crvena),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: hoverTrajanje,
            child: Container(
              key: ValueKey(greska == null),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: greska == null
                    ? MagacinBoje.zelenaSvijetlo
                    : MagacinBoje.narandzastaSvijetlo,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    greska == null
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 18,
                    color: greska == null
                        ? MagacinBoje.zelena
                        : MagacinBoje.narandzasta,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _saljem
                          ? 'Šaljem…${jezikSePrevodi(_jezik) ? ' Prevod traje nekoliko sekundi.' : ''}'
                          : greska ?? 'Narudžba je spremna za slanje.',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: greska == null
                            ? const Color(0xFF065F46)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          GlatkoDugme(
            tekst: 'Pregled PDF-a',
            ikona: Icons.picture_as_pdf_outlined,
            vrsta: VrstaDugmeta.sekundarno,
            onTap: _saljem ? null : _pregledPdf,
          ),
          const SizedBox(height: 10),
          _dugmeSlanja('Pošalji dobavljaču'),
        ],
      ),
    );
  }

  // Dok traje slanje (i prevod) dugme piše „Šaljem…“ i ne prima klik.
  // Dok se prevod osvježava piše „Prevodim…“, da se ne pošalje tekst
  // različit od onog u pregledu.
  Widget _dugmeSlanja(String tekst) => GlatkoDugme(
    tekst: _saljem
        ? 'Šaljem…'
        : _cekaPrevod
        ? 'Prevodim…'
        : tekst,
    ikona: _saljem || _cekaPrevod
        ? Icons.hourglass_top_rounded
        : Icons.send_rounded,
    onTap: _saljem || _cekaPrevod || _greskaUcitavanja != null
        ? null
        : _posalji,
  );

  Widget _greska(String tekst) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: MagacinBoje.crvenaSvijetlo,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: hoverNijansa(MagacinBoje.crvena, 0.3)),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded, color: MagacinBoje.crvena),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            tekst,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: MagacinBoje.crvena,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _forma(double sirina) {
    final dvijeKolone = sirina >= 1100;
    final siroko = sirina >= 640;
    final glavno = [
      if (_kopijaId != null) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _akcentSvijetlo,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hoverNijansa(_akcent, 0.3)),
          ),
          child: const Row(
            children: [
              Icon(Icons.copy_all_rounded, color: _akcent),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Kopija ranije narudžbe — provjerite količine i poruku '
                  'prije slanja.',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: akcentTamni,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
      if (_greskaForme != null) ...[
        _greska(_greskaForme!),
        const SizedBox(height: 20),
      ],
      _karticaDobavljac(siroko),
      const SizedBox(height: 20),
      _karticaArtikli(siroko),
      const SizedBox(height: 20),
      _karticaPoruka(),
    ];

    if (!dvijeKolone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [...glavno, const SizedBox(height: 20), _sazetak()],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: glavno,
          ),
        ),
        const SizedBox(width: 20),
        SizedBox(width: 340, child: _sazetak()),
      ],
    );
  }

  // Pregled poslane narudžbe.
  Widget _pregledNarudzbe(double sirina) {
    final n = _narudzba!;
    final podaci = _kartica(
      naslov: 'Podaci narudžbe',
      ikona: Icons.receipt_long_rounded,
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [StatusNarudzbe(n)]),
          const SizedBox(height: 10),
          _red('Broj', n.broj ?? '—'),
          _red('Poslano', datumNarudzbe(n.poslano ?? n.datum)),
          _red('Dobavljač', n.dobavljac),
          _red('E-mail', n.email),
          _red('Jezik', nazivJezika(n.jezik)),
          _red('Artikala', '${n.brojStavki}'),
          if (n.poslao != null) _red('Poslao', n.poslao!),
          if (n.greska != null) ...[
            const SizedBox(height: 10),
            _greska(n.greska!),
          ],
          const SizedBox(height: 16),
          GlatkoDugme(
            tekst: 'Štampa / PDF',
            ikona: Icons.print_outlined,
            vrsta: VrstaDugmeta.sekundarno,
            onTap: () => pregledNarudzbePdf(context, n, _firma),
          ),
          const SizedBox(height: 10),
          GlatkoDugme(
            tekst: 'Preuzmi PDF',
            ikona: Icons.download_rounded,
            vrsta: VrstaDugmeta.sekundarno,
            onTap: () => preuzmiNarudzbuPdf(context, n, _firma),
          ),
          const SizedBox(height: 10),
          GlatkoDugme(
            tekst: 'Kopiraj kao novu',
            ikona: Icons.copy_all_rounded,
            // Lista otvara kopiju, pa se i ona osvježi nakon slanja.
            onTap: () => Get.back(result: KopijaNarudzbe(n.id!)),
          ),
          const SizedBox(height: 10),
          GlatkoDugme(
            tekst: _saljem ? 'Šaljem…' : 'Pošalji ponovo',
            ikona: _saljem
                ? Icons.hourglass_top_rounded
                : Icons.refresh_rounded,
            vrsta: n.imaGresku ? VrstaDugmeta.opasno : VrstaDugmeta.sekundarno,
            onTap: _saljem ? null : _posaljiPonovo,
          ),
        ],
      ),
    );
    final mejl = _kartica(
      naslov: 'Poslani mejl',
      ikona: Icons.outgoing_mail,
      opis: 'Ovako je dobavljač primio narudžbu',
      padding: const EdgeInsets.all(16),
      dijete: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PregledMejla(narudzba: n, firma: _firma),
          // Prevedena narudžba: ispod i original koji je korisnik napisao.
          if (n.imaPrevod) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                const Icon(
                  Icons.translate_rounded,
                  size: 16,
                  color: MagacinBoje.priguseno,
                ),
                const SizedBox(width: 6),
                Text(
                  'ORIGINAL (POSLATO KAO: ${nazivJezika(n.jezik).toUpperCase()})',
                  style: const TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                    color: MagacinBoje.priguseno,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: MagacinBoje.zaglavlje,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: MagacinBoje.linija),
              ),
              child: BogatiPrikaz(dokument: n.dokument),
            ),
          ],
        ],
      ),
    );

    if (sirina < 1000) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [podaci, const SizedBox(height: 20), mejl],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: mejl),
        const SizedBox(width: 20),
        SizedBox(width: 340, child: podaci),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Trake
  // ---------------------------------------------------------------------

  Widget _gornjaTraka({required bool siroko}) {
    final n = _narudzba;
    final naslov = _samoPregled
        ? (n?.broj == null ? 'Narudžba' : 'Narudžba ${n!.broj}')
        : _kopijaId != null
        ? 'Kopija narudžbe'
        : 'Nova narudžba';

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
                onPressed: _saljem ? null : _nazad,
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
                      'NARUDŽBA DOBAVLJAČU',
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
                        if (n != null) ...[
                          const SizedBox(width: 10),
                          StatusNarudzbe(n),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (siroko && !_samoPregled && !_ucitavanje) ...[
                GlatkoDugme(
                  tekst: 'Pregled PDF-a',
                  ikona: Icons.picture_as_pdf_outlined,
                  vrsta: VrstaDugmeta.sekundarno,
                  onTap: _saljem || _greskaUcitavanja != null
                      ? null
                      : _pregledPdf,
                ),
                const SizedBox(width: 10),
                _dugmeSlanja('Pošalji dobavljaču'),
              ],
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }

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
                tekst: 'PDF',
                ikona: Icons.picture_as_pdf_outlined,
                vrsta: VrstaDugmeta.sekundarno,
                onTap: _saljem ? null : _pregledPdf,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: _dugmeSlanja('Pošalji')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _nazad();
      },
      child: Scaffold(
        backgroundColor: MagacinBoje.pozadina,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final siroko = w >= 900;
            final razmak = w < 600 ? 12.0 : 24.0;

            final Widget sadrzaj;
            if (_ucitavanje) {
              sadrzaj = const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: ZecRacuna(tekst: 'Učitavam…')),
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
            } else if (_samoPregled) {
              sadrzaj = _pregledNarudzbe(w - 2 * razmak);
            } else {
              sadrzaj = ListenableBuilder(
                listenable: _poruka,
                builder: (context, _) => _forma(w - 2 * razmak),
              );
            }

            final mozeSlati =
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
                if (!siroko && mozeSlati) _donjaTraka(),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NaslovKolone extends StatelessWidget {
  final String tekst;
  final bool desno;

  const _NaslovKolone(this.tekst, {this.desno = false});

  @override
  Widget build(BuildContext context) => Text(
    tekst.toUpperCase(),
    textAlign: desno ? TextAlign.right : TextAlign.left,
    style: const TextStyle(
      fontSize: 10.5,
      letterSpacing: 0.8,
      fontWeight: FontWeight.w800,
      color: MagacinBoje.priguseno,
    ),
  );
}

// ======================================================================
// Izbor artikla repromaterijala sa pretragom na serveru
// ======================================================================

class _ArtikalPolje extends StatefulWidget {
  final int companyId;
  final Artikal? artikal;
  final bool enabled;
  final String? errorText;
  final ValueChanged<Artikal?> onIzaberi;

  const _ArtikalPolje({
    super.key,
    required this.companyId,
    required this.artikal,
    required this.onIzaberi,
    this.enabled = true,
    this.errorText,
  });

  @override
  State<_ArtikalPolje> createState() => _ArtikalPoljeState();
}

class _ArtikalPoljeState extends State<_ArtikalPolje> {
  final ArticlesService _service = ArticlesService();
  late final TextEditingController _controller = TextEditingController(
    text: _prikaz(widget.artikal),
  );
  final FocusNode _fokus = FocusNode();
  bool _trazim = false;

  static String _prikaz(Artikal? a) =>
      a == null ? '' : nazivSaId(a.id, a.naziv);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_promjena);
  }

  @override
  void dispose() {
    _controller.dispose();
    _fokus.dispose();
    super.dispose();
  }

  // Ručna izmjena teksta poništava izabrani artikal.
  void _promjena() {
    final a = widget.artikal;
    if (a != null && _controller.text != _prikaz(a)) widget.onIzaberi(null);
  }

  Future<Iterable<Artikal>> _opcije(TextEditingValue vrijednost) async {
    final upit = vrijednost.text;
    if (widget.artikal != null && upit == _prikaz(widget.artikal)) {
      return const [];
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted || _controller.text != upit) return const [];
    setState(() => _trazim = true);
    try {
      return await _service.fetchMaterials(widget.companyId, search: upit);
    } on ApiException {
      return const [];
    } finally {
      if (mounted) setState(() => _trazim = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RawAutocomplete<Artikal>(
      textEditingController: _controller,
      focusNode: _fokus,
      displayStringForOption: _prikaz,
      optionsBuilder: _opcije,
      onSelected: widget.onIzaberi,
      fieldViewBuilder: (context, controller, fokus, onSubmit) => TextField(
        controller: controller,
        focusNode: fokus,
        enabled: widget.enabled,
        onSubmitted: (_) => onSubmit(),
        decoration: dekoracijaPolja(
          hint: 'Pretražite po nazivu ili šifri',
          ikona: Icons.category_outlined,
          errorText: widget.errorText,
          suffix: _trazim
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : widget.artikal != null
              ? const Icon(
                  Icons.check_circle_rounded,
                  color: MagacinBoje.zelena,
                  size: 19,
                )
              : null,
        ),
      ),
      optionsViewBuilder: (context, onSelected, opcije) => Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Material(
            color: Colors.white,
            elevation: 10,
            shadowColor: const Color(0x330F172A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: MagacinBoje.linija),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280, maxWidth: 520),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 4),
                shrinkWrap: true,
                itemCount: opcije.length,
                itemBuilder: (context, i) {
                  final a = opcije.elementAt(i);
                  final istaknut =
                      AutocompleteHighlightedOption.of(context) == i;
                  return InkWell(
                    onTap: () => onSelected(a),
                    child: Container(
                      color: istaknut ? _akcentSvijetlo : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Text(
                            idArtikla(a.id),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: MagacinBoje.svijetlo,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              a.naziv,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: MagacinBoje.naslov,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            a.jm,
                            style: const TextStyle(
                              fontSize: 12,
                              color: MagacinBoje.priguseno,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
