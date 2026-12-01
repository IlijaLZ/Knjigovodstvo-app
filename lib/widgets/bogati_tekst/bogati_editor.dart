import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../magacin_ui.dart';
import 'bogati_dokument.dart';
import 'bogati_kontroler.dart';

export 'bogati_dokument.dart';
export 'bogati_kontroler.dart';

// Editor formatiranog teksta: traka sa alatima (stil reda, podebljano,
// kurziv, podvučeno, precrtano, boje, liste, citat), predlošci, ubacivanje
// podataka (dobavljač, datum, artikli…), pregled i rad preko cijelog ekrana.

const List<(String, int)> paletaBoja = [
  ('Petrolej', 0xFF0F5C66),
  ('Zelena', 0xFF059669),
  ('Crvena', 0xFFDC2626),
  ('Narandžasta', 0xFFD97706),
  ('Plava', 0xFF2563EB),
  ('Ljubičasta', 0xFF7C3AED),
  ('Siva', 0xFF64748B),
  ('Crna', 0xFF0F172A),
];

const List<(String, int)> paletaPozadina = [
  ('Žuta', 0xFFFEF08A),
  ('Zelena', 0xFFBBF7D0),
  ('Plava', 0xFFBFDBFE),
  ('Roza', 0xFFFBCFE8),
  ('Narandžasta', 0xFFFED7AA),
  ('Siva', 0xFFE2E8F0),
];

class UbacivanjeTeksta {
  final String naziv;
  final IconData ikona;
  final String Function() tekst;
  final StilZnaka? stil;

  const UbacivanjeTeksta(this.naziv, this.ikona, this.tekst, {this.stil});
}

class PredlozakTeksta {
  final String naziv;
  final String opis;
  final IconData ikona;
  final BogatiDokument Function() dokument;

  const PredlozakTeksta(this.naziv, this.opis, this.ikona, this.dokument);
}

class _PonistiIntent extends Intent {
  const _PonistiIntent();
}

class _PonoviIntent extends Intent {
  const _PonoviIntent();
}

class _StilIntent extends Intent {
  final String stil;
  const _StilIntent(this.stil);
}

class BogatiEditor extends StatefulWidget {
  final BogatiKontroler kontroler;
  final String hint;
  final bool enabled;
  final String? errorText;
  final List<UbacivanjeTeksta> ubacivanja;
  final List<PredlozakTeksta> predlosci;
  // Kako će tekst izgledati primaocu (npr. mejl); bez njega običan prikaz.
  final Widget Function(BogatiDokument dokument)? pregled;
  final int maxZnakova;
  final bool _cijeliEkran;

  const BogatiEditor({
    super.key,
    required this.kontroler,
    this.hint = 'Počnite pisati…',
    this.enabled = true,
    this.errorText,
    this.ubacivanja = const [],
    this.predlosci = const [],
    this.pregled,
    this.maxZnakova = 5000,
  }) : _cijeliEkran = false;

  const BogatiEditor._cijeliEkran({
    required this.kontroler,
    required this.hint,
    required this.enabled,
    required this.errorText,
    required this.ubacivanja,
    required this.predlosci,
    required this.pregled,
    required this.maxZnakova,
  }) : _cijeliEkran = true;

  @override
  State<BogatiEditor> createState() => _BogatiEditorState();
}

class _BogatiEditorState extends State<BogatiEditor> {
  final FocusNode _fokus = FocusNode();
  bool _pregled = false;

  BogatiKontroler get _k => widget.kontroler;

  bool get _mac =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _fokus.dispose();
    super.dispose();
  }

  void _radnja(VoidCallback r) {
    if (!widget.enabled) return;
    r();
    if (!_pregled) _fokus.requestFocus();
  }

  Future<void> _predlozak(PredlozakTeksta p) async {
    if (!_k.dokument.jePrazan) {
      final potvrda = await showDialog<bool>(
        context: context,
        builder: (_) => PotvrdaDijalog(
          naslov: 'Zamijeniti tekst?',
          tekst:
              'Trenutni tekst biće zamijenjen predloškom „${p.naziv}“. '
              'Zamjenu možete poništiti (${_mac ? '⌘' : 'Ctrl'}+Z).',
          dugme: 'Zamijeni',
          ikona: Icons.auto_awesome_rounded,
          opasno: false,
        ),
      );
      if (potvrda != true) return;
    }
    _radnja(() => _k.postaviDokument(p.dokument()));
  }

  Future<void> _cijeliEkranOtvori() {
    return showDialog<void>(
      context: context,
      barrierColor: const Color(0x990F172A),
      builder: (context) => Dialog.fullscreen(
        backgroundColor: MagacinBoje.pozadina,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: BogatiEditor._cijeliEkran(
              kontroler: widget.kontroler,
              hint: widget.hint,
              enabled: widget.enabled,
              errorText: widget.errorText,
              ubacivanja: widget.ubacivanja,
              predlosci: widget.predlosci,
              pregled: widget.pregled,
              maxZnakova: widget.maxZnakova,
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------
  // Traka sa alatima
  // -------------------------------------------------------------------

  Widget _razdjelnik() => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 5),
    color: MagacinBoje.linija,
  );

  String _precica(String slovo) => _mac ? '⌘$slovo' : 'Ctrl+$slovo';

  Widget _stilReda() {
    final blok = _k.trenutniBlok;
    final (naziv, ikona) = switch (blok) {
      VrstaBloka.naslov => ('Naslov', Icons.title_rounded),
      VrstaBloka.podnaslov => ('Podnaslov', Icons.text_fields_rounded),
      VrstaBloka.citat => ('Citat', Icons.format_quote_rounded),
      VrstaBloka.obican => ('Tekst', Icons.notes_rounded),
    };
    return _Meni(
      enabled: widget.enabled && !_pregled,
      dugme: (otvori) => _DugmeMenija(
        ikona: ikona,
        tekst: naziv,
        poruka: 'Stil reda',
        onTap: otvori,
      ),
      stavke: (zatvori) => [
        for (final (b, n, opis, velicina, tezina) in const [
          (
            VrstaBloka.obican,
            'Običan tekst',
            'Paragraf',
            14.0,
            FontWeight.w500,
          ),
          (VrstaBloka.naslov, 'Naslov', 'Veliki naslov', 19.0, FontWeight.w800),
          (
            VrstaBloka.podnaslov,
            'Podnaslov',
            'Manji naslov',
            16.0,
            FontWeight.w700,
          ),
          (VrstaBloka.citat, 'Citat', 'Istaknut blok', 14.0, FontWeight.w500),
        ])
          _StavkaMenija(
            aktivna: blok == b,
            onTap: () {
              zatvori();
              _radnja(() => _k.postaviBlok(b));
            },
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    n,
                    style: TextStyle(
                      fontSize: velicina,
                      fontWeight: tezina,
                      fontStyle: b == VrstaBloka.citat
                          ? FontStyle.italic
                          : null,
                      color: b == VrstaBloka.podnaslov
                          ? akcentAplikacije
                          : MagacinBoje.naslov,
                    ),
                  ),
                ),
                Text(
                  opis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: MagacinBoje.svijetlo,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _bojaMeni({required bool pozadina}) {
    final trenutna = pozadina ? _k.trenutniStil.pozadina : _k.trenutniStil.boja;
    final paleta = pozadina ? paletaPozadina : paletaBoja;
    return _Meni(
      enabled: widget.enabled && !_pregled,
      dugme: (otvori) => _Alat(
        ikona: pozadina
            ? Icons.format_color_fill_rounded
            : Icons.format_color_text_rounded,
        poruka: pozadina ? 'Isticanje (pozadina)' : 'Boja slova',
        traka: trenutna == null ? null : Color(trenutna),
        onTap: otvori,
      ),
      stavke: (zatvori) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            pozadina ? 'ISTICANJE' : 'BOJA SLOVA',
            style: const TextStyle(
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w800,
              color: MagacinBoje.priguseno,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: SizedBox(
            width: 4 * 40,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (naziv, boja) in paleta)
                  Tooltip(
                    message: naziv,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        zatvori();
                        _radnja(
                          () => pozadina
                              ? _k.postaviPozadinu(boja)
                              : _k.postaviBoju(boja),
                        );
                      },
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Color(boja),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: trenutna == boja
                                ? MagacinBoje.naslov
                                : Colors.white,
                            width: 2.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x220F172A),
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: pozadina
                            ? const Text(
                                'A',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: MagacinBoje.naslov,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        _StavkaMenija(
          onTap: () {
            zatvori();
            _radnja(
              () => pozadina ? _k.postaviPozadinu(null) : _k.postaviBoju(null),
            );
          },
          child: const Row(
            children: [
              Icon(
                Icons.format_color_reset_outlined,
                size: 18,
                color: MagacinBoje.priguseno,
              ),
              SizedBox(width: 10),
              Text('Bez boje', style: TextStyle(fontSize: 13.5)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _ubaciMeni() => _Meni(
    enabled: widget.enabled && !_pregled,
    dugme: (otvori) => _DugmeMenija(
      ikona: Icons.add_circle_outline_rounded,
      tekst: 'Ubaci',
      poruka: 'Ubaci podatke na mjesto kursora',
      onTap: otvori,
    ),
    stavke: (zatvori) => [
      for (final u in widget.ubacivanja)
        _StavkaMenija(
          onTap: () {
            zatvori();
            _radnja(() => _k.ubaci(u.tekst(), stil: u.stil));
          },
          child: Row(
            children: [
              Icon(u.ikona, size: 18, color: akcentAplikacije),
              const SizedBox(width: 10),
              Text(u.naziv, style: const TextStyle(fontSize: 13.5)),
            ],
          ),
        ),
    ],
  );

  Widget _predlosciMeni() => _Meni(
    enabled: widget.enabled && !_pregled,
    dugme: (otvori) => _DugmeMenija(
      ikona: Icons.auto_awesome_rounded,
      tekst: 'Predlošci',
      poruka: 'Gotovi tekstovi',
      istaknuto: true,
      onTap: otvori,
    ),
    stavke: (zatvori) => [
      for (final p in widget.predlosci)
        _StavkaMenija(
          onTap: () {
            zatvori();
            _predlozak(p);
          },
          child: SizedBox(
            width: 280,
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: akcentSvijetlo,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(p.ikona, size: 17, color: akcentAplikacije),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        p.naziv,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: MagacinBoje.naslov,
                        ),
                      ),
                      Text(
                        p.opis,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: MagacinBoje.priguseno,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _traka() {
    final aktivno = widget.enabled && !_pregled;
    VoidCallback? r(VoidCallback f) => aktivno ? () => _radnja(f) : null;

    final s = _k;
    final alati = <Widget>[
      _Alat(
        ikona: Icons.undo_rounded,
        poruka: 'Poništi (${_precica('Z')})',
        onTap: s.mozePonistiti ? r(s.ponisti) : null,
      ),
      _Alat(
        ikona: Icons.redo_rounded,
        poruka: 'Ponovi (${_mac ? '⇧⌘Z' : 'Ctrl+Y'})',
        onTap: s.mozePonoviti ? r(s.ponovi) : null,
      ),
      _razdjelnik(),
      _stilReda(),
      _razdjelnik(),
      _Alat(
        ikona: Icons.format_bold_rounded,
        poruka: 'Podebljano (${_precica('B')})',
        aktivan: s.imaStil((x) => x.podebljano),
        onTap: r(s.prebaciPodebljano),
      ),
      _Alat(
        ikona: Icons.format_italic_rounded,
        poruka: 'Kurziv (${_precica('I')})',
        aktivan: s.imaStil((x) => x.kurziv),
        onTap: r(s.prebaciKurziv),
      ),
      _Alat(
        ikona: Icons.format_underlined_rounded,
        poruka: 'Podvučeno (${_precica('U')})',
        aktivan: s.imaStil((x) => x.podvuceno),
        onTap: r(s.prebaciPodvuceno),
      ),
      _Alat(
        ikona: Icons.format_strikethrough_rounded,
        poruka: 'Precrtano',
        aktivan: s.imaStil((x) => x.precrtano),
        onTap: r(s.prebaciPrecrtano),
      ),
      _razdjelnik(),
      _bojaMeni(pozadina: false),
      _bojaMeni(pozadina: true),
      _razdjelnik(),
      _Alat(
        ikona: Icons.format_list_bulleted_rounded,
        poruka: 'Lista sa tačkama',
        aktivan: s.jeLista(numerisana: false),
        onTap: r(() => s.prebaciListu(numerisana: false)),
      ),
      _Alat(
        ikona: Icons.format_list_numbered_rounded,
        poruka: 'Numerisana lista',
        aktivan: s.jeLista(numerisana: true),
        onTap: r(() => s.prebaciListu(numerisana: true)),
      ),
      _Alat(
        ikona: Icons.format_quote_rounded,
        poruka: 'Citat / istaknut blok',
        aktivan: s.trenutniBlok == VrstaBloka.citat,
        onTap: r(
          () => s.postaviBlok(
            s.trenutniBlok == VrstaBloka.citat
                ? VrstaBloka.obican
                : VrstaBloka.citat,
          ),
        ),
      ),
      _Alat(
        ikona: Icons.format_clear_rounded,
        poruka: 'Ukloni formatiranje',
        onTap: r(s.ocistiFormat),
      ),
    ];

    final desno = <Widget>[
      if (widget.ubacivanja.isNotEmpty) _ubaciMeni(),
      if (widget.predlosci.isNotEmpty) _predlosciMeni(),
      _Prekidac(
        pregled: _pregled,
        onPromjena: (v) => setState(() => _pregled = v),
      ),
      if (!widget._cijeliEkran)
        _Alat(
          ikona: Icons.open_in_full_rounded,
          poruka: 'Preko cijelog ekrana',
          onTap: _cijeliEkranOtvori,
        )
      else
        _Alat(
          ikona: Icons.close_fullscreen_rounded,
          poruka: 'Zatvori prikaz preko cijelog ekrana',
          onTap: () => Navigator.of(context).pop(),
        ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
      decoration: const BoxDecoration(
        color: MagacinBoje.zaglavlje,
        border: Border(bottom: BorderSide(color: MagacinBoje.linija)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 6,
        spacing: 6,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 4,
            children: alati,
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: desno,
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------
  // Polje i podnožje
  // -------------------------------------------------------------------

  Widget _polje() {
    final mod = _mac;
    SingleActivator a(LogicalKeyboardKey k, {bool shift = false}) =>
        SingleActivator(k, meta: mod, control: !mod, shift: shift);

    return Shortcuts(
      shortcuts: {
        a(LogicalKeyboardKey.keyZ): const _PonistiIntent(),
        a(LogicalKeyboardKey.keyZ, shift: true): const _PonoviIntent(),
        if (!mod) a(LogicalKeyboardKey.keyY): const _PonoviIntent(),
        a(LogicalKeyboardKey.keyB): const _StilIntent('b'),
        a(LogicalKeyboardKey.keyI): const _StilIntent('i'),
        a(LogicalKeyboardKey.keyU): const _StilIntent('u'),
      },
      child: Actions(
        actions: {
          _PonistiIntent: CallbackAction<_PonistiIntent>(
            onInvoke: (_) => _k.ponisti(),
          ),
          _PonoviIntent: CallbackAction<_PonoviIntent>(
            onInvoke: (_) => _k.ponovi(),
          ),
          _StilIntent: CallbackAction<_StilIntent>(
            onInvoke: (i) => switch (i.stil) {
              'b' => _k.prebaciPodebljano(),
              'i' => _k.prebaciKurziv(),
              _ => _k.prebaciPodvuceno(),
            },
          ),
        },
        child: TextField(
          controller: _k,
          focusNode: _fokus,
          enabled: widget.enabled,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          minLines: widget._cijeliEkran ? null : 12,
          maxLines: null,
          expands: widget._cijeliEkran,
          textAlignVertical: TextAlignVertical.top,
          style: const TextStyle(
            fontSize: 14.5,
            height: 1.6,
            color: MagacinBoje.tekst,
          ),
          cursorColor: akcentAplikacije,
          decoration: InputDecoration.collapsed(
            hintText: widget.hint,
            hintStyle: const TextStyle(color: MagacinBoje.svijetlo),
          ),
        ),
      ),
    );
  }

  Widget _podnozje() {
    final tekst = _k.text;
    final rijeci = RegExp(r'\S+').allMatches(tekst).length;
    final previse = tekst.length > widget.maxZnakova;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: const BoxDecoration(
        color: MagacinBoje.zaglavlje,
        border: Border(top: BorderSide(color: MagacinBoje.linijaSvijetla)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.keyboard_alt_outlined,
            size: 15,
            color: MagacinBoje.svijetlo,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _pregled
                  ? 'Ovako će tekst izgledati primaocu.'
                  : '${_precica('B')} podebljano · ${_precica('I')} kurziv · '
                        '„• “ ili „1. “ na početku reda pravi listu',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                color: MagacinBoje.svijetlo,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$rijeci ${rijeci == 1 ? 'riječ' : 'riječi'} · '
            '${tekst.length}/${widget.maxZnakova}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: previse ? MagacinBoje.crvena : MagacinBoje.priguseno,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final greska = widget.errorText;
    return TextFieldTapRegion(
      child: ListenableBuilder(
        listenable: Listenable.merge([_k, _fokus]),
        builder: (context, _) {
          final fokus = _fokus.hasFocus && !_pregled;
          final boja = greska != null
              ? MagacinBoje.crvena
              : fokus
              ? akcentAplikacije
              : MagacinBoje.linija;

          final sadrzaj = _pregled
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child:
                      widget.pregled?.call(_k.dokument) ??
                      BogatiPrikaz(dokument: _k.dokument),
                )
              : GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _fokus.requestFocus,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                    child: _polje(),
                  ),
                );

          final okvir = AnimatedContainer(
            duration: hoverTrajanje,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: boja, width: fokus ? 1.6 : 1),
              boxShadow: fokus
                  ? [
                      BoxShadow(
                        color: akcentAplikacije.withValues(alpha: 0.10),
                        blurRadius: 0,
                        spreadRadius: 4,
                      ),
                    ]
                  : null,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: widget._cijeliEkran
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              children: [
                _traka(),
                if (widget._cijeliEkran)
                  Expanded(child: sadrzaj)
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 280),
                    child: sadrzaj,
                  ),
                _podnozje(),
              ],
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: widget._cijeliEkran
                ? MainAxisSize.max
                : MainAxisSize.min,
            children: [
              if (widget._cijeliEkran) Expanded(child: okvir) else okvir,
              if (greska != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    greska,
                    style: const TextStyle(
                      fontSize: 12,
                      color: MagacinBoje.crvena,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ======================================================================
// Prikaz formatiranog teksta (samo za čitanje)
// ======================================================================

class BogatiPrikaz extends StatelessWidget {
  final BogatiDokument dokument;
  final TextStyle osnova;

  const BogatiPrikaz({
    super.key,
    required this.dokument,
    this.osnova = const TextStyle(
      fontSize: 14,
      height: 1.6,
      color: MagacinBoje.tekst,
    ),
  });

  TextSpan _spanovi(List<DioTeksta> dijelovi, VrstaBloka blok) => TextSpan(
    children: [
      for (final d in dijelovi)
        TextSpan(
          text: d.tekst,
          style: BogatiKontroler.stilZaPrikaz(
            d.stil,
            blok == VrstaBloka.citat ? VrstaBloka.obican : blok,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final djeca = <Widget>[];
    for (final r in dokument.redovi) {
      final tekst = r.tekst;
      final prefiks = prefiksListe(tekst);
      if (tekst.isEmpty) {
        djeca.add(SizedBox(height: (osnova.fontSize ?? 14) * 1.2));
      } else if (prefiks != null) {
        djeca.add(
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    prefiks.trim(),
                    style: osnova.copyWith(
                      fontWeight: FontWeight.w800,
                      color: akcentAplikacije,
                    ),
                  ),
                ),
                Expanded(
                  child: Text.rich(
                    _spanovi(r.bez(prefiks.length), r.blok),
                    style: osnova,
                  ),
                ),
              ],
            ),
          ),
        );
      } else if (r.blok == VrstaBloka.citat) {
        djeca.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(14, 6, 12, 6),
            decoration: const BoxDecoration(
              color: Color(0xFFF3F7F7),
              border: Border(left: BorderSide(color: mintTamni, width: 3)),
            ),
            child: Text.rich(
              _spanovi(r.dijelovi, r.blok),
              style: osnova.copyWith(
                fontStyle: FontStyle.italic,
                color: const Color(0xFF475569),
              ),
            ),
          ),
        );
      } else {
        djeca.add(
          Padding(
            padding: EdgeInsets.only(
              top: r.blok == VrstaBloka.obican ? 0 : 8,
              bottom: r.blok == VrstaBloka.obican ? 0 : 4,
            ),
            child: Text.rich(_spanovi(r.dijelovi, r.blok), style: osnova),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: djeca,
    );
  }
}

// ======================================================================
// Sitni dijelovi trake
// ======================================================================

class _Alat extends StatefulWidget {
  final IconData ikona;
  final String poruka;
  final bool aktivan;
  final Color? traka;
  final VoidCallback? onTap;

  const _Alat({
    required this.ikona,
    required this.poruka,
    this.aktivan = false,
    this.traka,
    this.onTap,
  });

  @override
  State<_Alat> createState() => _AlatState();
}

class _AlatState extends State<_Alat> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final omoguceno = widget.onTap != null;
    final boja = !omoguceno
        ? MagacinBoje.svijetlo.withValues(alpha: 0.6)
        : widget.aktivan
        ? akcentAplikacije
        : MagacinBoje.tekst;
    return Tooltip(
      message: widget.poruka,
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: omoguceno ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: hoverTrajanje,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: widget.aktivan
                  ? akcentSvijetlo
                  : _hover && omoguceno
                  ? const Color(0xFFEAF0F1)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: widget.aktivan
                    ? hoverNijansa(akcentAplikacije, 0.25)
                    : Colors.transparent,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(widget.ikona, size: 19, color: boja),
                if (widget.traka != null)
                  Positioned(
                    bottom: 5,
                    child: Container(
                      width: 16,
                      height: 3,
                      decoration: BoxDecoration(
                        color: widget.traka,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DugmeMenija extends StatefulWidget {
  final IconData ikona;
  final String tekst;
  final String poruka;
  final bool istaknuto;
  final VoidCallback? onTap;

  const _DugmeMenija({
    required this.ikona,
    required this.tekst,
    required this.poruka,
    this.istaknuto = false,
    this.onTap,
  });

  @override
  State<_DugmeMenija> createState() => _DugmeMenijaState();
}

class _DugmeMenijaState extends State<_DugmeMenija> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final omoguceno = widget.onTap != null;
    final boja = widget.istaknuto ? akcentAplikacije : MagacinBoje.naslov;
    return Tooltip(
      message: widget.poruka,
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: omoguceno ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Opacity(
            opacity: omoguceno ? 1 : 0.45,
            child: AnimatedContainer(
              duration: hoverTrajanje,
              height: 34,
              padding: const EdgeInsets.only(left: 9, right: 5),
              decoration: BoxDecoration(
                color: widget.istaknuto
                    ? (_hover ? const Color(0xFFD5EEEA) : akcentSvijetlo)
                    : (_hover ? const Color(0xFFEAF0F1) : Colors.white),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: widget.istaknuto
                      ? hoverNijansa(akcentAplikacije, 0.25)
                      : MagacinBoje.linija,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.ikona, size: 17, color: boja),
                  const SizedBox(width: 6),
                  Text(
                    widget.tekst,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: boja,
                    ),
                  ),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 17,
                    color: boja.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StavkaMenija extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool aktivna;

  const _StavkaMenija({
    required this.child,
    required this.onTap,
    this.aktivna = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Material(
        color: aktivna ? akcentSvijetlo : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          hoverColor: const Color(0xFFF1F5F9),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

// Padajući meni koji ne odvlači fokus iz polja (selekcija ostaje).
class _Meni extends StatefulWidget {
  final bool enabled;
  final Widget Function(VoidCallback? otvori) dugme;
  final List<Widget> Function(VoidCallback zatvori) stavke;

  const _Meni({
    required this.enabled,
    required this.dugme,
    required this.stavke,
  });

  @override
  State<_Meni> createState() => _MeniState();
}

class _MeniState extends State<_Meni> {
  final MenuController _meni = MenuController();

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: _meni,
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.white),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(10),
        shadowColor: WidgetStatePropertyAll(Color(0x330F172A)),
        padding: WidgetStatePropertyAll(EdgeInsets.all(6)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
            side: BorderSide(color: MagacinBoje.linija),
          ),
        ),
      ),
      alignmentOffset: const Offset(0, 6),
      menuChildren: [
        TextFieldTapRegion(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: widget.stavke(_meni.close),
          ),
        ),
      ],
      child: widget.dugme(
        widget.enabled
            ? () => _meni.isOpen ? _meni.close() : _meni.open()
            : null,
      ),
    );
  }
}

class _Prekidac extends StatelessWidget {
  final bool pregled;
  final ValueChanged<bool> onPromjena;

  const _Prekidac({required this.pregled, required this.onPromjena});

  @override
  Widget build(BuildContext context) {
    Widget dio(String tekst, IconData ikona, bool aktivan, bool vrijednost) =>
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onPromjena(vrijednost),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: hoverTrajanje,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: aktivan ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                boxShadow: aktivan
                    ? const [
                        BoxShadow(
                          color: Color(0x1A0F172A),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    ikona,
                    size: 15,
                    color: aktivan ? akcentAplikacije : MagacinBoje.priguseno,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    tekst,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: aktivan
                          ? MagacinBoje.naslov
                          : MagacinBoje.priguseno,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFE8EFF0),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          dio('Uredi', Icons.edit_rounded, !pregled, false),
          dio('Pregled', Icons.visibility_outlined, pregled, true),
        ],
      ),
    );
  }
}
