// Formatiran tekst (npr. poruka u mejlu): redovi sa vrstom bloka (naslov,
// podnaslov, citat) i dijelovi teksta sa stilom (podebljano, kurziv,
// podvučeno, precrtano, boja slova i pozadine).
//
// Liste su obični redovi koji počinju sa "• " ili "1. ", pa ih editor i
// izvoz (HTML, PDF) prepoznaju po tekstu.

enum VrstaBloka { obican, naslov, podnaslov, citat }

VrstaBloka _blokIzKoda(String? kod) => switch (kod) {
  'h1' => VrstaBloka.naslov,
  'h2' => VrstaBloka.podnaslov,
  'quote' => VrstaBloka.citat,
  _ => VrstaBloka.obican,
};

String? _kodBloka(VrstaBloka b) => switch (b) {
  VrstaBloka.naslov => 'h1',
  VrstaBloka.podnaslov => 'h2',
  VrstaBloka.citat => 'quote',
  VrstaBloka.obican => null,
};

const String oznakaListe = '• ';
final RegExp _numerisanaLista = RegExp(r'^(\d{1,3})\. ');

// Prefiks liste na početku reda ("• " ili "12. "), ili null.
String? prefiksListe(String red) {
  if (red.startsWith(oznakaListe)) return oznakaListe;
  return _numerisanaLista.firstMatch(red)?.group(0);
}

// Broj u numerisanoj listi ("3. " -> 3), ili null.
int? brojListe(String red) =>
    int.tryParse(_numerisanaLista.firstMatch(red)?.group(1) ?? '');

class StilZnaka {
  final bool podebljano;
  final bool kurziv;
  final bool podvuceno;
  final bool precrtano;
  // ARGB
  final int? boja;
  final int? pozadina;

  const StilZnaka({
    this.podebljano = false,
    this.kurziv = false,
    this.podvuceno = false,
    this.precrtano = false,
    this.boja,
    this.pozadina,
  });

  static const obican = StilZnaka();

  bool get jeObican => this == obican;

  StilZnaka sa({
    bool? podebljano,
    bool? kurziv,
    bool? podvuceno,
    bool? precrtano,
  }) => StilZnaka(
    podebljano: podebljano ?? this.podebljano,
    kurziv: kurziv ?? this.kurziv,
    podvuceno: podvuceno ?? this.podvuceno,
    precrtano: precrtano ?? this.precrtano,
    boja: boja,
    pozadina: pozadina,
  );

  StilZnaka saBojom(int? boja) => StilZnaka(
    podebljano: podebljano,
    kurziv: kurziv,
    podvuceno: podvuceno,
    precrtano: precrtano,
    boja: boja,
    pozadina: pozadina,
  );

  StilZnaka saPozadinom(int? pozadina) => StilZnaka(
    podebljano: podebljano,
    kurziv: kurziv,
    podvuceno: podvuceno,
    precrtano: precrtano,
    boja: boja,
    pozadina: pozadina,
  );

  Map<String, dynamic> toJson() => {
    if (podebljano) 'b': true,
    if (kurziv) 'i': true,
    if (podvuceno) 'u': true,
    if (precrtano) 's': true,
    if (boja != null) 'c': _hex(boja!),
    if (pozadina != null) 'bg': _hex(pozadina!),
  };

  factory StilZnaka.fromJson(Map<String, dynamic> j) => StilZnaka(
    podebljano: j['b'] == true,
    kurziv: j['i'] == true,
    podvuceno: j['u'] == true,
    precrtano: j['s'] == true,
    boja: _izHex(j['c']),
    pozadina: _izHex(j['bg']),
  );

  @override
  bool operator ==(Object other) =>
      other is StilZnaka &&
      other.podebljano == podebljano &&
      other.kurziv == kurziv &&
      other.podvuceno == podvuceno &&
      other.precrtano == precrtano &&
      other.boja == boja &&
      other.pozadina == pozadina;

  @override
  int get hashCode =>
      Object.hash(podebljano, kurziv, podvuceno, precrtano, boja, pozadina);
}

// "#RRGGBB" za HTML/JSON.
String _hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

int? _izHex(Object? v) {
  if (v is! String) return null;
  final h = v.replaceFirst('#', '');
  final broj = int.tryParse(h, radix: 16);
  if (broj == null || h.length != 6) return null;
  return 0xFF000000 | broj;
}

class DioTeksta {
  final String tekst;
  final StilZnaka stil;

  const DioTeksta(this.tekst, [this.stil = StilZnaka.obican]);
}

class BogatiRed {
  final VrstaBloka blok;
  final List<DioTeksta> dijelovi;

  const BogatiRed(this.dijelovi, [this.blok = VrstaBloka.obican]);

  String get tekst => dijelovi.map((d) => d.tekst).join();

  // Dijelovi bez prvih n znakova (npr. bez prefiksa liste).
  List<DioTeksta> bez(int n) {
    final rezultat = <DioTeksta>[];
    var preskoci = n;
    for (final d in dijelovi) {
      if (preskoci >= d.tekst.length) {
        preskoci -= d.tekst.length;
        continue;
      }
      rezultat.add(DioTeksta(d.tekst.substring(preskoci), d.stil));
      preskoci = 0;
    }
    return rezultat;
  }
}

class BogatiDokument {
  final List<BogatiRed> redovi;

  const BogatiDokument(this.redovi);

  factory BogatiDokument.izTeksta(String tekst) => BogatiDokument([
    for (final r in tekst.split('\n'))
      BogatiRed(r.isEmpty ? const [] : [DioTeksta(r)]),
  ]);

  // Kratak zapis predložaka: '# ' naslov, '## ' podnaslov, '> ' citat,
  // **podebljano** unutar reda.
  factory BogatiDokument.izPredloska(String predlozak) {
    final redovi = <BogatiRed>[];
    for (var r in predlozak.split('\n')) {
      var blok = VrstaBloka.obican;
      if (r.startsWith('## ')) {
        blok = VrstaBloka.podnaslov;
        r = r.substring(3);
      } else if (r.startsWith('# ')) {
        blok = VrstaBloka.naslov;
        r = r.substring(2);
      } else if (r.startsWith('> ')) {
        blok = VrstaBloka.citat;
        r = r.substring(2);
      }
      final dijelovi = <DioTeksta>[];
      final komadi = r.split('**');
      for (var i = 0; i < komadi.length; i++) {
        if (komadi[i].isEmpty) continue;
        dijelovi.add(
          DioTeksta(
            komadi[i],
            i.isOdd ? const StilZnaka(podebljano: true) : StilZnaka.obican,
          ),
        );
      }
      redovi.add(BogatiRed(dijelovi, blok));
    }
    return BogatiDokument(redovi);
  }

  // Zapis za API (message_document): lista redova
  //   [{"block": "h1", "runs": [{"text": "…", "b": true, "c": "#DC2626"}]}]
  // block se izostavlja za običan pasus, a "runs": [] je prazan red.
  // Čita i stariji oblik {"v": 1, "lines": [...]} sa ključem "t".
  factory BogatiDokument.fromJson(Object? json) {
    final redovi = json is Map ? json['lines'] : json;
    if (redovi is! List) return const BogatiDokument([BogatiRed([])]);
    return BogatiDokument([
      for (final r in redovi.whereType<Map<String, dynamic>>())
        BogatiRed([
          for (final d
              in (r['runs'] as List? ?? const [])
                  .whereType<Map<String, dynamic>>())
            DioTeksta(
              (d['text'] ?? d['t']) as String? ?? '',
              StilZnaka.fromJson(d),
            ),
        ], _blokIzKoda(r['block'] as String?)),
    ]);
  }

  List<Map<String, dynamic>> toJson() => [
    for (final r in redovi)
      {
        'block': ?_kodBloka(r.blok),
        'runs': [
          for (final d in r.dijelovi)
            if (d.tekst.isNotEmpty) {'text': d.tekst, ...d.stil.toJson()},
        ],
      },
  ];

  String get obicanTekst => redovi.map((r) => r.tekst).join('\n');

  bool get jePrazan => obicanTekst.trim().isEmpty;

  // HTML za tijelo mejla: samo osnovni tagovi i inline stilovi (mejl
  // klijenti ne čitaju <style>).
  String toHtml() {
    final b = StringBuffer(
      '<div style="font-family:Arial,Helvetica,sans-serif;font-size:14px;'
      'line-height:1.55;color:#1F2937">',
    );
    String? otvorenaLista;

    void zatvoriListu() {
      if (otvorenaLista != null) b.write('</$otvorenaLista>');
      otvorenaLista = null;
    }

    for (final r in redovi) {
      final tekst = r.tekst;
      final prefiks = prefiksListe(tekst);
      if (prefiks != null) {
        final tag = prefiks == oznakaListe ? 'ul' : 'ol';
        if (otvorenaLista != tag) {
          zatvoriListu();
          final pocetak = tag == 'ol' ? brojListe(tekst) ?? 1 : 1;
          b.write(
            '<$tag style="margin:0 0 6px;padding-left:24px"'
            '${pocetak != 1 ? ' start="$pocetak"' : ''}>',
          );
          otvorenaLista = tag;
        }
        b.write('<li>${_htmlDijelova(r.bez(prefiks.length))}</li>');
        continue;
      }
      zatvoriListu();
      final sadrzaj = r.dijelovi.isEmpty || tekst.isEmpty
          ? '<br>'
          : _htmlDijelova(r.dijelovi);
      b.write(switch (r.blok) {
        VrstaBloka.naslov =>
          '<h2 style="font-size:21px;line-height:1.3;margin:14px 0 6px;'
              'color:#0A3238">$sadrzaj</h2>',
        VrstaBloka.podnaslov =>
          '<h3 style="font-size:16px;line-height:1.35;margin:12px 0 4px;'
              'color:#0F5C66">$sadrzaj</h3>',
        VrstaBloka.citat =>
          '<blockquote style="margin:6px 0;padding:6px 14px;'
              'border-left:3px solid #1F9C78;background:#F3F7F7;'
              'color:#475569;font-style:italic">$sadrzaj</blockquote>',
        VrstaBloka.obican => '<div>$sadrzaj</div>',
      });
    }
    zatvoriListu();
    b.write('</div>');
    return b.toString();
  }
}

String _escape(String t) => t
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _htmlDijelova(List<DioTeksta> dijelovi) {
  final b = StringBuffer();
  for (final d in dijelovi) {
    if (d.tekst.isEmpty) continue;
    var h = _escape(d.tekst);
    final s = d.stil;
    if (s.precrtano) h = '<s>$h</s>';
    if (s.podvuceno) h = '<u>$h</u>';
    if (s.kurziv) h = '<em>$h</em>';
    if (s.podebljano) h = '<strong>$h</strong>';
    if (s.boja != null || s.pozadina != null) {
      final css = [
        if (s.boja != null) 'color:${_hex(s.boja!)}',
        if (s.pozadina != null)
          'background-color:${_hex(s.pozadina!)};padding:0 2px;'
              'border-radius:3px',
      ].join(';');
      h = '<span style="$css">$h</span>';
    }
    b.write(h);
  }
  return b.toString();
}
