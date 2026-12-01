import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bogati_dokument.dart';

// TextEditingController koji uz tekst čuva stil svakog znaka i vrstu
// bloka svakog reda. Kucanje, brisanje i lijepljenje (i diktat) idu kroz
// običan TextField; stilovi se pomjeraju prema razlici starog i novog
// teksta. Ima svoje poništavanje (Ctrl/Cmd+Z) koje pamti i formatiranje.

const Color _bojaListe = Color(0xFF0F5C66);

class _Snimak {
  final TextEditingValue vrijednost;
  final List<StilZnaka> stilovi;
  final List<VrstaBloka> blokovi;

  _Snimak(this.vrijednost, this.stilovi, this.blokovi);
}

class BogatiKontroler extends TextEditingController {
  List<StilZnaka> _stilovi = [];
  List<VrstaBloka> _blokovi = [VrstaBloka.obican];

  // Stil za sljedeće otkucane znakove (dugme pritisnuto bez selekcije).
  StilZnaka? _naCekanju;

  bool _sirovo = false;
  final List<_Snimak> _ponisti = [];
  final List<_Snimak> _ponovi = [];
  DateTime _zadnjiSnimak = DateTime(2000);

  BogatiKontroler({BogatiDokument? dokument}) {
    if (dokument != null) _ucitaj(dokument);
  }

  // -------------------------------------------------------------------
  // Dokument
  // -------------------------------------------------------------------

  BogatiDokument get dokument {
    final t = text;
    final redovi = <BogatiRed>[];
    var linija = 0;
    var dijelovi = <DioTeksta>[];
    var i = 0;
    while (i <= t.length) {
      if (i == t.length || t.codeUnitAt(i) == 10) {
        redovi.add(BogatiRed(dijelovi, _blokovi[linija]));
        dijelovi = [];
        linija++;
        i++;
        continue;
      }
      final stil = _stilovi[i];
      var j = i + 1;
      while (j < t.length && t.codeUnitAt(j) != 10 && _stilovi[j] == stil) {
        j++;
      }
      dijelovi.add(DioTeksta(t.substring(i, j), stil));
      i = j;
    }
    return BogatiDokument(redovi);
  }

  // Zamjena cijelog sadržaja (npr. predložak); može se poništiti.
  void postaviDokument(BogatiDokument d) {
    _snimi(prisilno: true);
    _ucitaj(d);
  }

  void _ucitaj(BogatiDokument d) {
    final t = StringBuffer();
    final stilovi = <StilZnaka>[];
    final blokovi = <VrstaBloka>[];
    for (var r = 0; r < d.redovi.length; r++) {
      if (r > 0) {
        t.write('\n');
        stilovi.add(StilZnaka.obican);
      }
      final red = d.redovi[r];
      blokovi.add(red.blok);
      for (final dio in red.dijelovi) {
        final cist = dio.tekst.replaceAll('\n', ' ');
        t.write(cist);
        stilovi.addAll(List.filled(cist.length, dio.stil));
      }
    }
    if (blokovi.isEmpty) blokovi.add(VrstaBloka.obican);
    _stilovi = stilovi;
    _blokovi = blokovi;
    _naCekanju = null;
    final tekst = t.toString();
    _postaviSirovo(
      TextEditingValue(
        text: tekst,
        selection: TextSelection.collapsed(offset: tekst.length),
      ),
    );
  }

  void _postaviSirovo(TextEditingValue v) {
    _sirovo = true;
    try {
      value = v;
    } finally {
      _sirovo = false;
    }
    notifyListeners();
  }

  // -------------------------------------------------------------------
  // Izmjene teksta
  // -------------------------------------------------------------------

  @override
  set value(TextEditingValue novi) {
    if (_sirovo) {
      super.value = novi;
      return;
    }
    final stari = super.value;
    if (novi.text == stari.text) {
      if (novi.selection != stari.selection) _naCekanju = null;
      super.value = novi;
      return;
    }
    final konacni = _nastaviListu(stari, novi) ?? novi;
    // Novi ili spojeni red je zasebna tačka za poništavanje.
    _snimi(
      prisilno:
          '\n'.allMatches(konacni.text).length !=
          '\n'.allMatches(stari.text).length,
    );
    _prilagodi(stari.text, konacni.text);
    _naCekanju = null;
    super.value = konacni;
  }

  // Enter u redu liste nastavlja listu; Enter u praznom redu liste je
  // završava (briše oznaku).
  TextEditingValue? _nastaviListu(TextEditingValue stari, TextEditingValue n) {
    final sel = stari.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final p = sel.start;
    if (n.text != stari.text.replaceRange(p, p, '\n')) return null;

    final t = stari.text;
    final pocetak = p == 0 ? 0 : t.lastIndexOf('\n', p - 1) + 1;
    var kraj = t.indexOf('\n', p);
    if (kraj < 0) kraj = t.length;
    final red = t.substring(pocetak, kraj);
    final prefiks = prefiksListe(red);
    if (prefiks == null || p < pocetak + prefiks.length) return null;

    if (red.substring(prefiks.length).trim().isEmpty && p == kraj) {
      final tekst = t.replaceRange(pocetak, kraj, '');
      return TextEditingValue(
        text: tekst,
        selection: TextSelection.collapsed(offset: pocetak),
      );
    }
    final broj = brojListe(red);
    final novi = broj == null ? oznakaListe : '${broj + 1}. ';
    final tekst = n.text.replaceRange(p + 1, p + 1, novi);
    return TextEditingValue(
      text: tekst,
      selection: TextSelection.collapsed(offset: p + 1 + novi.length),
    );
  }

  StilZnaka _stilKodPozicije(String t, int p) {
    if (p > 0 && p <= t.length && t.codeUnitAt(p - 1) != 10) {
      return _stilovi[p - 1];
    }
    if (p < t.length && t.codeUnitAt(p) != 10) return _stilovi[p];
    return StilZnaka.obican;
  }

  int _linijaZa(String t, int offset) {
    var n = 0;
    final kraj = math.min(offset, t.length);
    for (var i = 0; i < kraj; i++) {
      if (t.codeUnitAt(i) == 10) n++;
    }
    return n;
  }

  // Pomjera stilove i blokove prema razlici starog i novog teksta.
  void _prilagodi(String st, String nv, {StilZnaka? stilUmetanja}) {
    if (_stilovi.length != st.length) {
      _stilovi = List.filled(st.length, StilZnaka.obican, growable: true);
    }
    final brojLinija = _linijaZa(st, st.length) + 1;
    if (_blokovi.length != brojLinija) {
      _blokovi = List.filled(brojLinija, VrstaBloka.obican, growable: true);
    }

    final minDuzina = math.min(st.length, nv.length);
    var p = 0;
    while (p < minDuzina && st.codeUnitAt(p) == nv.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < minDuzina - p &&
        st.codeUnitAt(st.length - 1 - s) == nv.codeUnitAt(nv.length - 1 - s)) {
      s++;
    }
    final umetnuto = nv.substring(p, nv.length - s);
    final uklonjeno = st.substring(p, st.length - s);

    final stil = stilUmetanja ?? _naCekanju ?? _stilKodPozicije(st, p);
    _stilovi = [
      ..._stilovi.sublist(0, p),
      for (var i = 0; i < umetnuto.length; i++) stil,
      ..._stilovi.sublist(st.length - s),
    ];

    final l = _linijaZa(st, p);
    final r = '\n'.allMatches(uklonjeno).length;
    final k = '\n'.allMatches(umetnuto).length;
    final b = _blokovi[l];
    final noviBlokovi = [
      ..._blokovi.sublist(0, l),
      for (var i = 0; i <= k; i++) b,
      ..._blokovi.sublist(l + r + 1),
    ];
    // Enter na kraju naslova: novi red je običan tekst.
    final naKrajuReda = p == st.length || st.codeUnitAt(p) == 10;
    if (k > 0 && b != VrstaBloka.obican && naKrajuReda) {
      for (var i = l + 1; i <= l + k; i++) {
        noviBlokovi[i] = VrstaBloka.obican;
      }
    }
    _blokovi = noviBlokovi;
  }

  // Zamjena dijela teksta iz koda (ubacivanje, liste); može se poništiti.
  void _zamijeni(
    int od,
    int doZnaka,
    String novo, {
    StilZnaka? stil,
    TextSelection? selekcija,
  }) {
    _snimi(prisilno: true);
    final st = text;
    final nv = st.replaceRange(od, doZnaka, novo);
    _prilagodi(st, nv, stilUmetanja: stil ?? StilZnaka.obican);
    _postaviSirovo(
      TextEditingValue(
        text: nv,
        selection:
            selekcija ?? TextSelection.collapsed(offset: od + novo.length),
      ),
    );
  }

  // Ubacuje tekst umjesto selekcije (ili na mjesto kursora).
  void ubaci(String tekst, {StilZnaka? stil}) {
    final sel = selection;
    final od = sel.isValid ? sel.start : text.length;
    final doZnaka = sel.isValid ? sel.end : text.length;
    _zamijeni(od, doZnaka, tekst, stil: stil);
  }

  // -------------------------------------------------------------------
  // Formatiranje
  // -------------------------------------------------------------------

  StilZnaka get trenutniStil {
    final sel = selection;
    if (!sel.isValid) return StilZnaka.obican;
    return _naCekanju ?? _stilKodPozicije(text, sel.start);
  }

  bool imaStil(bool Function(StilZnaka) test) {
    final sel = selection;
    if (!sel.isValid) return false;
    if (sel.isCollapsed) return test(trenutniStil);
    var ima = false;
    for (var i = sel.start; i < sel.end; i++) {
      if (text.codeUnitAt(i) == 10) continue;
      if (!test(_stilovi[i])) return false;
      ima = true;
    }
    return ima;
  }

  void _primijeni(StilZnaka Function(StilZnaka) promjena) {
    final sel = selection;
    if (!sel.isValid) return;
    if (sel.isCollapsed) {
      _naCekanju = promjena(trenutniStil);
      notifyListeners();
      return;
    }
    _snimi(prisilno: true);
    for (var i = sel.start; i < sel.end; i++) {
      if (text.codeUnitAt(i) != 10) _stilovi[i] = promjena(_stilovi[i]);
    }
    notifyListeners();
  }

  void _prebaci(
    bool Function(StilZnaka) test,
    StilZnaka Function(StilZnaka, bool) postavi,
  ) {
    final ukljuci = !imaStil(test);
    _primijeni((s) => postavi(s, ukljuci));
  }

  void prebaciPodebljano() =>
      _prebaci((s) => s.podebljano, (s, v) => s.sa(podebljano: v));
  void prebaciKurziv() => _prebaci((s) => s.kurziv, (s, v) => s.sa(kurziv: v));
  void prebaciPodvuceno() =>
      _prebaci((s) => s.podvuceno, (s, v) => s.sa(podvuceno: v));
  void prebaciPrecrtano() =>
      _prebaci((s) => s.precrtano, (s, v) => s.sa(precrtano: v));

  void postaviBoju(int? boja) => _primijeni((s) => s.saBojom(boja));
  void postaviPozadinu(int? boja) => _primijeni((s) => s.saPozadinom(boja));
  void ocistiFormat() => _primijeni((_) => StilZnaka.obican);

  // Linije koje selekcija dodiruje.
  (int, int) _linijeSelekcije() {
    final sel = selection;
    final t = text;
    if (!sel.isValid) {
      final zadnja = _linijaZa(t, t.length);
      return (zadnja, zadnja);
    }
    return (_linijaZa(t, sel.start), _linijaZa(t, sel.end));
  }

  VrstaBloka get trenutniBlok {
    final (prva, _) = _linijeSelekcije();
    return _blokovi[math.min(prva, _blokovi.length - 1)];
  }

  void postaviBlok(VrstaBloka blok) {
    final (prva, zadnja) = _linijeSelekcije();
    _snimi(prisilno: true);
    for (var l = prva; l <= zadnja && l < _blokovi.length; l++) {
      _blokovi[l] = blok;
    }
    notifyListeners();
  }

  // Lista na izabranim redovima; ako svi već imaju tu listu, uklanja je.
  bool jeLista({required bool numerisana}) {
    final redovi = _redoviSelekcije();
    return redovi.isNotEmpty &&
        redovi.every((r) {
          final p = prefiksListe(r.$3);
          return p != null && (p == oznakaListe) != numerisana;
        });
  }

  void prebaciListu({required bool numerisana}) {
    final redovi = _redoviSelekcije();
    if (redovi.isEmpty) return;
    final ukloni = jeLista(numerisana: numerisana);
    _snimi(prisilno: true);
    final prvi = redovi.first.$1;
    var pomak = 0;
    var broj = 1;
    for (final (pocetak, _, red) in redovi) {
      final staro = prefiksListe(red);
      final novo = ukloni
          ? ''
          : numerisana
          ? '${broj++}. '
          : oznakaListe;
      final od = pocetak + pomak;
      final st = text;
      final nv = st.replaceRange(od, od + (staro?.length ?? 0), novo);
      _prilagodi(st, nv, stilUmetanja: StilZnaka.obican);
      super.value = TextEditingValue(text: nv);
      pomak += novo.length - (staro?.length ?? 0);
    }
    final zadnji = redovi.last;
    final kraj = zadnji.$2 + pomak;
    _postaviSirovo(
      TextEditingValue(
        text: text,
        selection: redovi.length == 1
            ? TextSelection.collapsed(offset: kraj)
            : TextSelection(baseOffset: prvi, extentOffset: kraj),
      ),
    );
  }

  // (početak, kraj, tekst) svakog reda u selekciji.
  List<(int, int, String)> _redoviSelekcije() {
    final t = text;
    final sel = selection;
    final od = sel.isValid ? sel.start : t.length;
    final doZnaka = sel.isValid ? sel.end : t.length;
    final rezultat = <(int, int, String)>[];
    var pocetak = od == 0 ? 0 : t.lastIndexOf('\n', od - 1) + 1;
    while (true) {
      var kraj = t.indexOf('\n', pocetak);
      if (kraj < 0) kraj = t.length;
      rezultat.add((pocetak, kraj, t.substring(pocetak, kraj)));
      if (kraj >= doZnaka || kraj == t.length) break;
      pocetak = kraj + 1;
    }
    return rezultat;
  }

  // Ponovo iscrta polja i pregled vezane za kontroler (npr. kad stigne
  // prevod koji se prikazuje u pregledu).
  void osvjezi() => notifyListeners();

  // -------------------------------------------------------------------
  // Poništavanje
  // -------------------------------------------------------------------

  bool get mozePonistiti => _ponisti.isNotEmpty;
  bool get mozePonoviti => _ponovi.isNotEmpty;

  _Snimak get _trenutno => _Snimak(value, List.of(_stilovi), List.of(_blokovi));

  // Kucanje se grupiše: novi snimak tek nakon kratke pauze.
  void _snimi({bool? prisilno}) {
    final sad = DateTime.now();
    if (prisilno != true &&
        _ponisti.isNotEmpty &&
        sad.difference(_zadnjiSnimak) < const Duration(milliseconds: 800)) {
      _zadnjiSnimak = sad;
      return;
    }
    _ponisti.add(_trenutno);
    if (_ponisti.length > 200) _ponisti.removeAt(0);
    _ponovi.clear();
    _zadnjiSnimak = sad;
  }

  void _vrati(_Snimak s) {
    _stilovi = List.of(s.stilovi);
    _blokovi = List.of(s.blokovi);
    _naCekanju = null;
    _postaviSirovo(s.vrijednost);
  }

  void ponisti() {
    if (_ponisti.isEmpty) return;
    _ponovi.add(_trenutno);
    _vrati(_ponisti.removeLast());
    _zadnjiSnimak = DateTime(2000);
  }

  void ponovi() {
    if (_ponovi.isEmpty) return;
    _ponisti.add(_trenutno);
    _vrati(_ponovi.removeLast());
    _zadnjiSnimak = DateTime(2000);
  }

  // -------------------------------------------------------------------
  // Prikaz
  // -------------------------------------------------------------------

  static TextStyle stilZaPrikaz(
    StilZnaka s,
    VrstaBloka blok, {
    TextStyle? osnova,
  }) {
    var t = osnova ?? const TextStyle();
    switch (blok) {
      case VrstaBloka.naslov:
        t = t.copyWith(
          fontSize: 22,
          height: 1.35,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF0A3238),
          letterSpacing: -0.3,
        );
      case VrstaBloka.podnaslov:
        t = t.copyWith(
          fontSize: 17,
          height: 1.4,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF0F5C66),
        );
      case VrstaBloka.citat:
        t = t.copyWith(
          fontStyle: FontStyle.italic,
          color: const Color(0xFF475569),
          backgroundColor: const Color(0xFFEFF6F5),
        );
      case VrstaBloka.obican:
        break;
    }
    final dekoracije = [
      if (s.podvuceno) TextDecoration.underline,
      if (s.precrtano) TextDecoration.lineThrough,
    ];
    return t.copyWith(
      fontWeight: s.podebljano ? FontWeight.w800 : null,
      fontStyle: s.kurziv ? FontStyle.italic : null,
      decoration: dekoracije.isEmpty
          ? null
          : TextDecoration.combine(dekoracije),
      color: s.boja == null ? null : Color(s.boja!),
      backgroundColor: s.pozadina == null ? null : Color(s.pozadina!),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final t = text;
    if (_stilovi.length != t.length) {
      _stilovi = List.filled(t.length, StilZnaka.obican, growable: true);
    }
    final brojLinija = _linijaZa(t, t.length) + 1;
    if (_blokovi.length != brojLinija) {
      _blokovi = List.filled(brojLinija, VrstaBloka.obican, growable: true);
    }

    final djeca = <InlineSpan>[];
    var linija = 0;
    var i = 0;
    while (i < t.length) {
      if (t.codeUnitAt(i) == 10) {
        djeca.add(const TextSpan(text: '\n'));
        linija++;
        i++;
        continue;
      }
      final blok = _blokovi[linija];
      if (i == 0 || t.codeUnitAt(i - 1) == 10) {
        var kraj = t.indexOf('\n', i);
        if (kraj < 0) kraj = t.length;
        final prefiks = prefiksListe(t.substring(i, kraj));
        if (prefiks != null) {
          djeca.add(
            TextSpan(
              text: prefiks,
              style: const TextStyle(
                color: _bojaListe,
                fontWeight: FontWeight.w800,
              ),
            ),
          );
          i += prefiks.length;
          continue;
        }
      }
      final stil = _stilovi[i];
      var j = i + 1;
      while (j < t.length && t.codeUnitAt(j) != 10 && _stilovi[j] == stil) {
        j++;
      }
      djeca.add(
        TextSpan(text: t.substring(i, j), style: stilZaPrikaz(stil, blok)),
      );
      i = j;
    }
    return TextSpan(style: style, children: djeca);
  }
}
