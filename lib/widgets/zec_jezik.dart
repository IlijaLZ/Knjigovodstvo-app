import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'magacin_ui.dart';

// Kalkulino sa zastavom jezika narudžbe: zastava u meniju jezika, zec koji
// maše zastavom dok prevodi i oblačić sa pozdravom na tom jeziku.
// Slike su u assets/zec_jezik/ (zec_XX i zastava_XX, XX = kod zastave).

// Jezik narudžbe -> kod zastave. Crnogorski ide pod kodom 'bs'.
const Map<String, String> _zastave = {
  'bs': 'me',
  'sl': 'si',
  'en': 'gb',
  'de': 'de',
  'it': 'it',
  'tr': 'tr',
  'ru': 'ru',
};

const Map<String, String> _pozdravi = {
  'bs': 'Zdravo!',
  'sl': 'Živjo!',
  'en': 'Hello!',
  'de': 'Hallo!',
  'it': 'Ciao!',
  'tr': 'Merhaba!',
  'ru': 'Привет!',
};

String pozdravNaJeziku(String jezik) => _pozdravi[jezik] ?? 'Zdravo!';

String? _slikaZastave(String jezik) {
  final k = _zastave[jezik];
  return k == null ? null : 'assets/zec_jezik/zastava_$k.webp';
}

String? _slikaZeca(String jezik) {
  final k = _zastave[jezik];
  return k == null ? null : 'assets/zec_jezik/zec_$k.webp';
}

// Mala zastava (meni jezika, zaglavlja). Za jezik bez slike: kod jezika.
class ZastavaJezika extends StatelessWidget {
  final String jezik;
  final double visina;

  const ZastavaJezika({super.key, required this.jezik, this.visina = 20});

  @override
  Widget build(BuildContext context) {
    final slika = _slikaZastave(jezik);
    final kod = Container(
      height: visina,
      width: visina * 1.25,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: akcentSvijetlo,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        jezik.toUpperCase(),
        style: TextStyle(
          fontSize: visina * 0.48,
          fontWeight: FontWeight.w800,
          color: akcentAplikacije,
        ),
      ),
    );
    if (slika == null) return kod;
    return SizedBox(
      height: visina,
      width: visina * 1.25,
      child: Image.asset(
        slika,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => kod,
      ),
    );
  }
}

// Zec sa zastavom jezika. Pri promjeni jezika "iskoči" i mahne zastavom;
// dok je `mase` uključeno, maše i poskakuje bez prestanka.
class ZecSaZastavom extends StatefulWidget {
  final String jezik;
  final double visina;
  final bool mase;

  const ZecSaZastavom({
    super.key,
    required this.jezik,
    this.visina = 120,
    this.mase = false,
  });

  @override
  State<ZecSaZastavom> createState() => _ZecSaZastavomState();
}

class _ZecSaZastavomState extends State<ZecSaZastavom>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.mase) _c.repeat();
  }

  @override
  void didUpdateWidget(ZecSaZastavom stari) {
    super.didUpdateWidget(stari);
    if (widget.mase && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.mase && stari.mase) {
      // Završi zamah do mirnog položaja.
      _c.animateTo(1, duration: const Duration(milliseconds: 300));
    } else if (!widget.mase && widget.jezik != stari.jezik) {
      _mahni();
    }
  }

  // Dva zamaha nakon izbora novog jezika.
  void _mahni() {
    _c.stop();
    _c.value = 0;
    _c.animateTo(1, duration: const Duration(milliseconds: 1100)).then((_) {
      if (!mounted || widget.mase) return;
      _c.value = 0;
      _c.animateTo(1, duration: const Duration(milliseconds: 1100));
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slika = _slikaZeca(widget.jezik);
    final v = widget.visina;
    final sirina = v * 472 / 760;

    final Widget zec = slika == null
        ? Image.asset(
            'assets/zec_glas/prica.png',
            height: v,
            filterQuality: FilterQuality.medium,
          )
        : Image.asset(
            slika,
            key: ValueKey(slika),
            height: v,
            width: sirina,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => Image.asset(
              'assets/zec_glas/prica.png',
              height: v,
              filterQuality: FilterQuality.medium,
            ),
          );

    return SizedBox(
      height: v,
      width: sirina,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.elasticOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (dijete, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween(begin: 0.7, end: 1.0).animate(a),
            alignment: Alignment.bottomCenter,
            child: dijete,
          ),
        ),
        child: AnimatedBuilder(
          key: ValueKey(widget.jezik),
          animation: _c,
          builder: (context, dijete) {
            final t = _c.value;
            final talas = math.sin(t * 2 * math.pi);
            return Transform.translate(
              offset: Offset(0, -(talas.abs()) * v * 0.03),
              child: Transform.rotate(
                angle: talas * 0.045,
                alignment: Alignment.bottomCenter,
                child: dijete,
              ),
            );
          },
          child: zec,
        ),
      ),
    );
  }
}

enum StanjePrevodioca { mirno, prevodi, spremno, greska }

// Zec sa zastavom i oblačićem: dok prevodi, u oblačiću se smjenjuju
// "Zdravo!" i pozdrav na stranom jeziku, uz tekst stanja ispod.
class ZecPrevodilac extends StatelessWidget {
  final String jezik;
  final StanjePrevodioca stanje;
  final String tekst;
  final double visinaZeca;
  final Widget? akcija;

  const ZecPrevodilac({
    super.key,
    required this.jezik,
    required this.stanje,
    required this.tekst,
    this.visinaZeca = 104,
    this.akcija,
  });

  @override
  Widget build(BuildContext context) {
    final (boja, pozadina) = switch (stanje) {
      StanjePrevodioca.greska => (
        const Color(0xFF92400E),
        MagacinBoje.narandzastaSvijetlo,
      ),
      StanjePrevodioca.spremno => (
        const Color(0xFF065F46),
        MagacinBoje.zelenaSvijetlo,
      ),
      _ => (const Color(0xFF1E40AF), const Color(0xFFEFF6FF)),
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ZecSaZastavom(
          jezik: jezik,
          visina: visinaZeca,
          mase: stanje == StanjePrevodioca.prevodi,
        ),
        const SizedBox(width: 2),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: visinaZeca * 0.35),
            child: _Oblacic(
              boja: boja,
              pozadina: pozadina,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  stanje == StanjePrevodioca.prevodi
                      ? _SmjenaPozdrava(jezik: jezik, boja: boja)
                      : Text(
                          stanje == StanjePrevodioca.greska
                              ? 'Ups!'
                              : pozdravNaJeziku(jezik),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: boja,
                          ),
                        ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tekst,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            fontWeight: FontWeight.w600,
                            color: boja.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                      if (stanje == StanjePrevodioca.prevodi)
                        _Tackice(boja: boja),
                    ],
                  ),
                  if (akcija != null) ...[const SizedBox(height: 4), akcija!],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Oblacic extends StatelessWidget {
  final Color boja;
  final Color pozadina;
  final Widget child;

  const _Oblacic({
    required this.boja,
    required this.pozadina,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final okvir = hoverNijansa(boja, 0.22, pozadina);
    return CustomPaint(
      painter: _RepOblacica(pozadina: pozadina, okvir: okvir),
      child: AnimatedContainer(
        duration: hoverTrajanje,
        margin: const EdgeInsets.only(left: 9),
        padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
        decoration: BoxDecoration(
          color: pozadina,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: okvir),
        ),
        child: child,
      ),
    );
  }
}

// Repić oblačića prema zecu (lijevo dolje).
class _RepOblacica extends CustomPainter {
  final Color pozadina;
  final Color okvir;

  _RepOblacica({required this.pozadina, required this.okvir});

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height - 18;
    final put = Path()
      ..moveTo(10, y - 7)
      ..lineTo(0, y + 6)
      ..lineTo(10, y + 3)
      ..close();
    canvas.drawPath(put, Paint()..color = pozadina);
    canvas.drawPath(
      put,
      Paint()
        ..color = okvir
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // Prekrije liniju okvira oblačića na mjestu repića.
    canvas.drawLine(
      Offset(10.5, y - 6),
      Offset(10.5, y + 2.5),
      Paint()
        ..color = pozadina
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_RepOblacica o) =>
      o.pozadina != pozadina || o.okvir != okvir;
}

// "Zdravo!" -> "Hello!" -> "Zdravo!"… dok traje prevod.
class _SmjenaPozdrava extends StatefulWidget {
  final String jezik;
  final Color boja;

  const _SmjenaPozdrava({required this.jezik, required this.boja});

  @override
  State<_SmjenaPozdrava> createState() => _SmjenaPozdravaState();
}

class _SmjenaPozdravaState extends State<_SmjenaPozdrava> {
  Timer? _t;
  bool _strani = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (mounted) setState(() => _strani = !_strani);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tekst = _strani
        ? pozdravNaJeziku(widget.jezik)
        : pozdravNaJeziku('bs');
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      transitionBuilder: (dijete, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.4),
            end: Offset.zero,
          ).animate(a),
          child: dijete,
        ),
      ),
      layoutBuilder: (trenutno, prethodni) => Stack(
        alignment: Alignment.centerLeft,
        children: [...prethodni, ?trenutno],
      ),
      child: Text(
        tekst,
        key: ValueKey(tekst),
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: widget.boja,
        ),
      ),
    );
  }
}

class _Tackice extends StatefulWidget {
  final Color boja;

  const _Tackice({required this.boja});

  @override
  State<_Tackice> createState() => _TackiceState();
}

class _TackiceState extends State<_Tackice>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(left: 3),
              decoration: BoxDecoration(
                color: widget.boja.withValues(
                  alpha:
                      0.25 +
                      0.75 *
                          (0.5 +
                              0.5 *
                                  math.sin(
                                    (_c.value - i * 0.18) * 2 * math.pi,
                                  )),
                ),
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}
