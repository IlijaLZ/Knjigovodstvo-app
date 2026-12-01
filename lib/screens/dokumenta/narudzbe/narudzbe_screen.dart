import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../controllers/firma_controller.dart';
import '../../../izvoz/dugme_izvoza.dart';
import '../../../izvoz/excel_izvoz.dart';
import '../../../models/auth_models.dart';
import '../../../models/narudzba.dart';
import '../../../routes/app_routes.dart';
import '../../../services/narudzbe_service.dart';
import '../../../widgets/logo.dart';
import '../../../widgets/magacin_ui.dart';
import '../../../widgets/paginacija_widget.dart';
import 'narudzba_ui.dart';
import 'nova_narudzba.dart';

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
const Color _akcentSvijetlo = akcentSvijetlo;

// Filter po statusu: (oznaka, status za API; null = sve).
const List<(String, String?)> _statusi = [
  ('Sve', null),
  ('Poslane', statusNarudzbePoslana),
  ('U slanju', statusNarudzbeNaCekanju),
  ('Greška', statusNarudzbeGreska),
];

const double _sirinaTabele = 860;
const double _minSirinaTabele = 1000;
const double _visinaReda = 66;

// Kolone tabele: (naziv, flex).
const List<(String, int)> _kolone = [
  ('Broj', 13),
  ('Status', 13),
  ('Poslano', 13),
  ('Dobavljač', 19),
  ('E-mail', 19),
  ('Artikala', 8),
  ('', 20),
];

// Lista narudžbi dobavljačima: GET /companies/{company}/purchase-orders
class NarudzbeScreen extends StatefulWidget {
  const NarudzbeScreen({super.key});

  @override
  State<NarudzbeScreen> createState() => _NarudzbeScreenState();
}

class _NarudzbeScreenState extends State<NarudzbeScreen> {
  final searchController = TextEditingController();
  final ScrollController _horizontalni = ScrollController();

  final FirmaController _firmaController = Get.find<FirmaController>();
  final NarudzbeService _service = NarudzbeService();
  late final Worker _firmaWorker;

  List<Narudzba> narudzbe = [];
  bool _ucitavanje = false;
  String? _greska;

  int _stranica = 1;
  int _zadnjaStranica = 1;
  int _ukupno = 0;
  int? _od;
  int? _do;

  Timer? _pretragaTimer;
  String _pretraga = '';
  String? _status;
  int _zahtjev = 0;

  bool get _imaFirmu => _firmaController.izabranaFirma.value != null;

  @override
  void initState() {
    super.initState();
    searchController.addListener(_promjenaPretrage);
    _firmaWorker = ever(_firmaController.izabranaFirma, (_) => _ucitaj());
    _ucitaj();
  }

  @override
  void dispose() {
    _pretragaTimer?.cancel();
    _firmaWorker.dispose();
    searchController.dispose();
    _horizontalni.dispose();
    super.dispose();
  }

  void _promjenaPretrage() {
    setState(() {});
    final tekst = searchController.text.trim();
    if (tekst == _pretraga) return;
    _pretragaTimer?.cancel();
    _pretragaTimer = Timer(const Duration(milliseconds: 400), () {
      _pretraga = tekst;
      _ucitaj();
    });
  }

  void _promjenaStatusa(String? status) {
    if (status == _status) return;
    setState(() => _status = status);
    _ucitaj();
  }

  Future<void> _ucitaj([int stranica = 1]) async {
    final firma = _firmaController.izabranaFirma.value;
    final zahtjev = ++_zahtjev;

    if (firma == null) {
      setState(() {
        narudzbe = [];
        _greska = null;
        _stranica = 1;
        _zadnjaStranica = 1;
        _ukupno = 0;
        _od = null;
        _do = null;
      });
      return;
    }

    setState(() {
      _ucitavanje = true;
      _greska = null;
    });

    try {
      final r = await _service.fetchNarudzbe(
        firma.id,
        page: stranica,
        search: _pretraga,
        status: _status,
      );
      if (!mounted || zahtjev != _zahtjev) return;
      setState(() {
        narudzbe = r.narudzbe;
        _stranica = r.stranica;
        _zadnjaStranica = r.zadnjaStranica;
        _ukupno = r.ukupno;
        _od = r.od;
        _do = r.doBroja;
      });
    } on ApiException catch (e) {
      if (!mounted || zahtjev != _zahtjev) return;
      setState(() => _greska = e.message);
    } finally {
      if (mounted && zahtjev == _zahtjev) {
        setState(() => _ucitavanje = false);
      }
    }
  }

  // Nova narudžba ili pregled poslane.
  Future<void> _otvori([Narudzba? n]) async {
    final poslano = await Get.toNamed(AppRoutes.novaNarudzba, arguments: n?.id);
    if (!mounted) return;
    if (poslano is KopijaNarudzbe && n != null) {
      await _kopiraj(n);
      return;
    }
    // I iz pregleda se može ponovo poslati, pa se lista uvijek osvježi.
    _ucitaj(n == null || poslano == true ? 1 : _stranica);
  }

  Future<void> _kopiraj(Narudzba n) async {
    if (n.id == null) return;
    final poslano = await Get.toNamed(
      AppRoutes.novaNarudzba,
      arguments: KopijaNarudzbe(n.id!),
    );
    if (poslano == true && mounted) _ucitaj(1);
  }

  // Lista ne mora vratiti stavke; tada se narudžba učitava cijela.
  Future<Narudzba?> _saStavkama(Narudzba n) async {
    final firma = _firmaController.izabranaFirma.value;
    if (n.stavke.isNotEmpty || n.id == null || firma == null) return n;
    try {
      return await _service.fetchNarudzba(firma.id, n.id!);
    } on ApiException catch (e) {
      if (mounted) _poruka(context, e.message);
      return null;
    }
  }

  Future<void> _stampa(Narudzba n) async {
    final puna = await _saStavkama(n);
    if (puna == null || !mounted) return;
    await pregledNarudzbePdf(
      context,
      puna,
      _firmaController.izabranaFirma.value,
    );
  }

  Future<void> _preuzmi(Narudzba n) async {
    final puna = await _saStavkama(n);
    if (puna == null || !mounted) return;
    await preuzmiNarudzbuPdf(
      context,
      puna,
      _firmaController.izabranaFirma.value,
    );
  }

  Future<void> _posaljiPonovo(Narudzba n) async {
    final firma = _firmaController.izabranaFirma.value;
    if (firma == null || n.id == null) return;
    final izbor = await dijalogPonovnogSlanja(context, n);
    if (izbor == null || !mounted) return;
    final (email, jezik) = izbor;
    _poruka(context, 'Šaljem narudžbu ${n.broj ?? ''}…');
    try {
      final r = await _service.posaljiPonovo(
        firma.id,
        n.id!,
        email: email == n.email ? null : email,
        jezik: jezik == jezikZaIzbor(n.jezik) ? null : jezik,
      );
      if (!mounted) return;
      _poruka(
        context,
        r.imaGresku
            ? 'Mejl ni ovaj put nije poslan'
                  '${r.greska == null ? '.' : ': ${r.greska}'}'
            : 'Narudžba ${r.broj ?? ''} je poslana na ${r.email}.',
      );
      _ucitaj(_stranica);
    } on ApiException catch (e) {
      if (mounted) _poruka(context, e.message);
    }
  }

  // ---------------------------------------------------------------------
  // Dijelovi reda
  // ---------------------------------------------------------------------

  Widget _skeleton(double sirina, {double visina = 10}) => Container(
    width: sirina,
    height: visina,
    decoration: BoxDecoration(
      color: MagacinBoje.linija.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(6),
    ),
  );

  Widget _broj(Narudzba n, {bool velik = false}) => Text(
    n.broj == null || n.broj!.isEmpty ? '—' : n.broj!,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: velik ? 15 : 13.5,
      fontWeight: FontWeight.w800,
      color: MagacinBoje.naslov,
      fontFamily: 'monospace',
    ),
  );

  Widget _tekst(String? tekst, {bool jaci = false}) {
    final prazno = tekst == null || tekst.trim().isEmpty;
    return Text(
      prazno ? '—' : tekst,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: jaci ? FontWeight.w600 : FontWeight.w500,
        color: prazno
            ? MagacinBoje.svijetlo
            : jaci
            ? MagacinBoje.naslov
            : MagacinBoje.tekst,
      ),
    );
  }

  Widget _brojArtikala(Narudzba n) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: MagacinBoje.zaglavlje,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: MagacinBoje.linija),
    ),
    child: Text(
      '${n.brojStavki}',
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: MagacinBoje.tekst,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );

  Widget _akcije(Narudzba n) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IkonaAkcija(
        ikona: Icons.visibility_outlined,
        poruka: 'Pregled',
        boja: _akcent,
        onTap: () => _otvori(n),
      ),
      const SizedBox(width: 6),
      IkonaAkcija(
        ikona: Icons.print_outlined,
        poruka: 'Štampa / PDF',
        boja: _akcent,
        onTap: () => _stampa(n),
      ),
      const SizedBox(width: 6),
      IkonaAkcija(
        ikona: Icons.download_rounded,
        poruka: 'Preuzmi PDF',
        boja: _akcent,
        onTap: () => _preuzmi(n),
      ),
      const SizedBox(width: 6),
      IkonaAkcija(
        ikona: Icons.copy_all_rounded,
        poruka: 'Kopiraj kao novu',
        boja: _akcent,
        onTap: () => _kopiraj(n),
      ),
      if (n.imaGresku) ...[
        const SizedBox(width: 6),
        IkonaAkcija(
          ikona: Icons.refresh_rounded,
          poruka: 'Pošalji ponovo',
          boja: MagacinBoje.crvena,
          onTap: () => _posaljiPonovo(n),
        ),
      ],
    ],
  );

  // ---------------------------------------------------------------------
  // Tabela (širok ekran)
  // ---------------------------------------------------------------------

  Widget _celijaKolone(int i, Widget dijete) {
    final desno = i == _kolone.length - 1;
    return Expanded(
      flex: _kolone[i].$2,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Align(
          alignment: desno ? Alignment.centerRight : Alignment.centerLeft,
          child: dijete,
        ),
      ),
    );
  }

  Widget _zaglavljeTabele() => Container(
    height: 44,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: const BoxDecoration(
      color: MagacinBoje.zaglavlje,
      border: Border(bottom: BorderSide(color: MagacinBoje.linija)),
    ),
    child: Row(
      children: [
        for (int i = 0; i < _kolone.length; i++)
          _celijaKolone(
            i,
            Text(
              _kolone[i].$1.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                letterSpacing: 0.9,
                fontWeight: FontWeight.w800,
                color: MagacinBoje.priguseno,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _red(Narudzba n) => HoverRed(
    akcent: _akcent,
    visina: _visinaReda,
    pozadina: n.imaGresku ? MagacinBoje.crvenaPozadina : Colors.white,
    onTap: () => _otvori(n),
    builder: (hover) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          _celijaKolone(0, _broj(n)),
          _celijaKolone(1, StatusNarudzbe(n)),
          _celijaKolone(
            2,
            Text(
              datumNarudzbe(n.poslano ?? n.datum),
              style: const TextStyle(
                fontSize: 12.5,
                color: MagacinBoje.priguseno,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          _celijaKolone(3, _tekst(n.dobavljac, jaci: true)),
          _celijaKolone(4, _tekst(n.email)),
          _celijaKolone(5, _brojArtikala(n)),
          _celijaKolone(6, _akcije(n)),
        ],
      ),
    ),
  );

  Widget _skeletonRed(int r) => Container(
    height: _visinaReda,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: MagacinBoje.linijaSvijetla)),
    ),
    child: Row(
      children: [
        _celijaKolone(0, _skeleton(r.isEven ? 90 : 70, visina: 12)),
        _celijaKolone(1, _skeleton(sirinaStatusaNarudzbe, visina: 22)),
        for (int k = 2; k < _kolone.length - 1; k++)
          _celijaKolone(k, _skeleton(k == 3 || k == 4 ? 140 : 60)),
        _celijaKolone(_kolone.length - 1, _skeleton(150, visina: 30)),
      ],
    ),
  );

  Widget _tabela(double sirina) {
    final sirinaTabele = sirina < _minSirinaTabele ? _minSirinaTabele : sirina;
    final prvo = _ucitavanje && narudzbe.isEmpty;

    Widget sadrzaj = SizedBox(
      width: sirinaTabele,
      child: Column(
        children: [
          _zaglavljeTabele(),
          if (prvo)
            for (int i = 0; i < 6; i++) _skeletonRed(i)
          else if (narudzbe.isEmpty)
            SizedBox(width: sirina, child: _praznoStanje())
          else
            AnimatedOpacity(
              duration: hoverTrajanje,
              opacity: _ucitavanje ? 0.55 : 1,
              child: Column(children: [for (final n in narudzbe) _red(n)]),
            ),
        ],
      ),
    );

    if (sirinaTabele > sirina) {
      sadrzaj = Scrollbar(
        controller: _horizontalni,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _horizontalni,
          scrollDirection: Axis.horizontal,
          child: sadrzaj,
        ),
      );
    }
    return sadrzaj;
  }

  // ---------------------------------------------------------------------
  // Kartice (uzak ekran)
  // ---------------------------------------------------------------------

  Widget _kartica(Narudzba n) {
    Widget podatak(IconData ikona, String naziv, Widget vrijednost) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ikona, size: 15, color: MagacinBoje.svijetlo),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: Text(
              naziv,
              style: const TextStyle(
                fontSize: 12,
                color: MagacinBoje.priguseno,
              ),
            ),
          ),
          Expanded(child: vrijednost),
        ],
      ),
    );

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => _otvori(n),
        borderRadius: BorderRadius.circular(16),
        hoverColor: hoverNijansa(_akcent, 0.03),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: n.imaGresku
                  ? hoverNijansa(MagacinBoje.crvena, 0.35)
                  : MagacinBoje.linija,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _broj(n, velik: true)),
                  const SizedBox(width: 8),
                  StatusNarudzbe(n),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                datumNarudzbe(n.poslano ?? n.datum),
                style: const TextStyle(
                  fontSize: 12,
                  color: MagacinBoje.priguseno,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: MagacinBoje.zaglavlje,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    podatak(
                      Icons.storefront_outlined,
                      'Dobavljač',
                      _tekst(n.dobavljac, jaci: true),
                    ),
                    podatak(
                      Icons.alternate_email_rounded,
                      'E-mail',
                      _tekst(n.email),
                    ),
                    podatak(
                      Icons.category_outlined,
                      'Artikala',
                      _tekst('${n.brojStavki}', jaci: true),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: _akcije(n),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kartice() {
    if (_ucitavanje && narudzbe.isEmpty) {
      return Column(
        children: [
          for (int i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _skeleton(double.infinity, visina: 220),
            ),
        ],
      );
    }
    if (narudzbe.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: MagacinBoje.linija),
        ),
        child: _praznoStanje(),
      );
    }
    return AnimatedOpacity(
      duration: hoverTrajanje,
      opacity: _ucitavanje ? 0.55 : 1,
      child: Column(
        children: [
          for (final n in narudzbe)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _kartica(n),
            ),
        ],
      ),
    );
  }

  Widget _praznoStanje() {
    final greska = _greska != null;
    final filtrirano = _pretraga.isNotEmpty || _status != null;
    final bezFirme = !_imaFirmu;

    final (IconData ikona, String naslov, String opis) = bezFirme
        ? (
            Icons.business_rounded,
            'Nije izabrana firma',
            'Izaberite firmu u gornjem desnom uglu da vidite narudžbe.',
          )
        : greska
        ? (Icons.error_outline_rounded, 'Narudžbe se ne mogu učitati', _greska!)
        : filtrirano
        ? (
            Icons.search_off_rounded,
            'Nema rezultata',
            'Nijedna narudžba ne odgovara izabranom filteru.',
          )
        : (
            Icons.shopping_cart_checkout_rounded,
            'Još nema narudžbi',
            'Naručite repromaterijal — dobavljač dobija mejl sa PDF-om.',
          );

    final boja = greska ? MagacinBoje.crvena : _akcent;
    final pozadina = greska ? MagacinBoje.crvenaSvijetlo : _akcentSvijetlo;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ZecStanja(
            poza: greska
                ? PozaZeca.lezi
                : filtrirano || bezFirme
                ? PozaZeca.stoji
                : PozaZeca.klik,
            ikona: ikona,
            boja: boja,
            pozadina: pozadina,
            visina: greska ? 60 : 128,
          ),
          const SizedBox(height: 16),
          Text(
            naslov,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: MagacinBoje.naslov,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            opis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: MagacinBoje.priguseno),
          ),
          if (!bezFirme) ...[
            const SizedBox(height: 18),
            if (greska)
              GlatkoDugme(
                tekst: 'Pokušaj ponovo',
                ikona: Icons.refresh_rounded,
                vrsta: VrstaDugmeta.sekundarno,
                onTap: _ucitavanje ? null : () => _ucitaj(_stranica),
              )
            else if (filtrirano)
              GlatkoDugme(
                tekst: 'Poništi filtere',
                ikona: Icons.close_rounded,
                vrsta: VrstaDugmeta.sekundarno,
                onTap: () {
                  _status = null;
                  searchController.clear();
                  _pretraga = '';
                  _ucitaj();
                },
              )
            else
              GlatkoDugme(
                tekst: 'Nova narudžba',
                ikona: Icons.add_rounded,
                onTap: () => _otvori(),
              ),
          ],
        ],
      ),
    );
  }

  Widget _paginacija() {
    final paginacija = Paginacija(
      stranica: _stranica,
      zadnjaStranica: _zadnjaStranica,
      ukupno: _ukupno,
      od: _od,
      doBroja: _do,
      zakljucano: _ucitavanje,
      prazno: 'Nema narudžbi',
      onStranica: _ucitaj,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        const minSirina = 680.0;
        if (constraints.maxWidth >= minSirina) return paginacija;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: minSirina, child: paginacija),
        );
      },
    );
  }

  // ---------------------------------------------------------------------
  // Zaglavlje: naslov, nova narudžba, filteri i pretraga
  // ---------------------------------------------------------------------

  Widget _pretrazivac() => TextField(
    controller: searchController,
    enabled: _imaFirmu,
    style: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: MagacinBoje.naslov,
    ),
    decoration: dekoracijaPolja(
      hint: 'Broj, dobavljač ili mejl…',
      ikona: Icons.search_rounded,
      suffix: searchController.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Obriši pretragu',
              icon: const Icon(Icons.close_rounded, size: 18),
              color: MagacinBoje.priguseno,
              onPressed: searchController.clear,
            ),
    ),
  );

  Future<List<ListExcel>> _pripremiExcel() async {
    final firma = _firmaController.izabranaFirma.value;
    if (firma == null) throw ApiException('Nije izabrana firma.');

    final sve = <Narudzba>[];
    var stranica = 1;
    var zadnja = 1;
    do {
      final r = await _service.fetchNarudzbe(
        firma.id,
        page: stranica,
        search: _pretraga,
        status: _status,
        perPage: 100,
      );
      sve.addAll(r.narudzbe);
      zadnja = r.zadnjaStranica;
      stranica++;
    } while (stranica <= zadnja);

    final nazivStatusa =
        _statusi.where((s) => s.$2 == _status).firstOrNull?.$1 ?? 'Sve';

    return [
      ListExcel(
        naziv: 'Narudžbe',
        naslov: 'Narudžbe dobavljačima',
        podnaslovi: [
          firma.name,
          [
            'Status: $nazivStatusa',
            if (_pretraga.isNotEmpty) 'Pretraga: $_pretraga',
            'Izvezeno ${datumNarudzbe(DateTime.now(), saVremenom: false)}',
          ].join(' · '),
        ],
        kolone: const [
          KolonaExcel('Poslano', vrsta: VrstaKolone.datum, sirina: 12),
          KolonaExcel('Broj', sirina: 16),
          KolonaExcel('Dobavljač', sirina: 28),
          KolonaExcel('E-mail', sirina: 28),
          KolonaExcel('Status', sirina: 11),
          KolonaExcel('Artikala', vrsta: VrstaKolone.broj, sirina: 10),
          KolonaExcel('Poslao', sirina: 20),
        ],
        redovi: [
          for (final n in sve)
            [
              n.poslano ?? n.datum,
              n.broj,
              n.dobavljac,
              n.email,
              n.imaGresku
                  ? 'Greška'
                  : n.naCekanju
                  ? 'U slanju'
                  : 'Poslano',
              n.brojStavki,
              n.poslao,
            ],
        ],
        ukupno: ['Ukupno', '${sve.length} narudžbi'],
      ),
    ];
  }

  Widget _zaglavlje() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final malo = w < 600;

        final naslov = Row(
          children: [
            ZnakDokumenta(
              ikona: Icons.shopping_cart_checkout_rounded,
              malo: malo,
            ),
            SizedBox(width: malo ? 14 : 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DOKUMENTA',
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w800,
                      color: _akcent.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Narudžbe dobavljačima',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: malo ? 22 : 28,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: MagacinBoje.naslov,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final nova = GlatkoDugme(
          tekst: 'Nova narudžba',
          ikona: Icons.add_rounded,
          visina: 48,
          onTap: _imaFirmu ? () => _otvori() : null,
        );

        final excel = DugmeIzvoza(
          visina: 48,
          nazivFajla: () =>
              'Narudzbe ${datumNarudzbe(DateTime.now(), saVremenom: false)}'
                  .replaceAll('.', '-'),
          pripremi: _pripremiExcel,
        );

        final kartice = KarticeFiltera(
          opcije: _statusi,
          izabrano: _status,
          onIzaberi: _imaFirmu ? _promjenaStatusa : null,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (w >= 640)
              Row(
                children: [
                  Expanded(child: naslov),
                  const SizedBox(width: 20),
                  if (_imaFirmu) ...[excel, const SizedBox(width: 10)],
                  nova,
                ],
              )
            else ...[
              naslov,
              const SizedBox(height: 16),
              Row(
                children: [
                  if (_imaFirmu) ...[excel, const SizedBox(width: 10)],
                  Expanded(child: nova),
                ],
              ),
            ],
            SizedBox(height: malo ? 18 : 24),
            Container(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: MagacinBoje.linija)),
              ),
              child: w >= 860
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        kartice,
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: SizedBox(width: 340, child: _pretrazivac()),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _pretrazivac(),
                        const SizedBox(height: 8),
                        kartice,
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: MagacinBoje.pozadina,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final razmak = w < 600 ? 12.0 : 24.0;
          final tabela = w >= _sirinaTabele;

          return SingleChildScrollView(
            padding: EdgeInsets.all(razmak),
            child: Obx(() {
              _firmaController.izabranaFirma.value;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _zaglavlje(),
                  const SizedBox(height: 20),
                  if (_greska != null && narudzbe.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
                      decoration: BoxDecoration(
                        color: MagacinBoje.crvenaSvijetlo,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: hoverNijansa(MagacinBoje.crvena, 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: MagacinBoje.crvena,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _greska!,
                              style: const TextStyle(
                                color: MagacinBoje.crvena,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _ucitavanje
                                ? null
                                : () => _ucitaj(_stranica),
                            style: TextButton.styleFrom(
                              foregroundColor: MagacinBoje.crvena,
                            ),
                            child: const Text('Pokušaj ponovo'),
                          ),
                        ],
                      ),
                    ),
                  if (tabela)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: MagacinBoje.linija),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0D0F172A),
                            blurRadius: 28,
                            offset: Offset(0, 12),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 3,
                            child: _ucitavanje
                                ? const LinearProgressIndicator(
                                    color: _akcent,
                                    backgroundColor: _akcentSvijetlo,
                                  )
                                : null,
                          ),
                          LayoutBuilder(
                            builder: (context, c) => _tabela(c.maxWidth),
                          ),
                          if (_imaFirmu)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: const BoxDecoration(
                                color: MagacinBoje.zaglavlje,
                                border: Border(
                                  top: BorderSide(color: MagacinBoje.linija),
                                ),
                              ),
                              child: _paginacija(),
                            ),
                        ],
                      ),
                    )
                  else ...[
                    _kartice(),
                    if (_imaFirmu)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: MagacinBoje.linija),
                        ),
                        child: _paginacija(),
                      ),
                  ],
                ],
              );
            }),
          );
        },
      ),
    );
  }
}
