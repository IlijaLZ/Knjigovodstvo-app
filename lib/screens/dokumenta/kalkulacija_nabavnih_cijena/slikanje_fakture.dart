import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../../services/priprema_fakture.dart';
import '../../../widgets/magacin_ui.dart';

// Slikanje fakture kamerom: preko slike je okvir veličine A4 lista u koji
// korisnik namjesti fakturu. Fotografija se isiječe na okvir (uz malu
// marginu), korisnik je pregleda i potvrdi. Vraća FajlFakture (JPEG) ili
// null ako odustane.

// Odnos širine i visine A4 lista (uspravno).
const odnosA4 = 210 / 297;

// Okvir na ekranu: A4 uspravno, što veći (do 88 % širine), centriran u
// prostoru između gornje trake i dugmadi na dnu.
Rect okvirFakture(Size ekran, {required double gore, required double dole}) {
  final visinaProstora = math.max(0.0, ekran.height - gore - dole);
  var sirina = ekran.width * 0.88;
  var visina = sirina / odnosA4;
  if (visina > visinaProstora * 0.94) {
    visina = visinaProstora * 0.94;
    sirina = visina * odnosA4;
  }
  return Rect.fromCenter(
    center: Offset(ekran.width / 2, gore + visinaProstora / 2),
    width: sirina,
    height: visina,
  );
}

// Okvir sa ekrana pretvoren u dio fotografije (0–1 po obje ose). Pregled
// kamere popunjava ekran (BoxFit.cover), pa se dio pregleda odsiječe;
// `pregled` je veličina pregleda uspravno. Okvir se malo proširi da ivice
// fakture ne ostanu odsječene.
Rect okvirNaFotografiji(
  Rect okvir,
  Size ekran,
  Size pregled, {
  double margina = 0.03,
}) {
  final razmjera = math.max(
    ekran.width / pregled.width,
    ekran.height / pregled.height,
  );
  final sirina = pregled.width * razmjera;
  final visina = pregled.height * razmjera;
  final pomak = Offset((ekran.width - sirina) / 2, (ekran.height - visina) / 2);
  final r = Rect.fromLTRB(
    (okvir.left - pomak.dx) / sirina - margina,
    (okvir.top - pomak.dy) / visina - margina,
    (okvir.right - pomak.dx) / sirina + margina,
    (okvir.bottom - pomak.dy) / visina + margina,
  );
  return Rect.fromLTRB(
    r.left.clamp(0.0, 1.0),
    r.top.clamp(0.0, 1.0),
    r.right.clamp(0.0, 1.0),
    r.bottom.clamp(0.0, 1.0),
  );
}

// Okrene fotografiju prema EXIF-u, isiječe dio u okviru i vrati JPEG (do
// maxStranaSlike po dužoj strani). null ako se ne može dekodirati.
Uint8List? isjeciFakturu((Uint8List, Rect) ulaz) {
  final (bajtovi, dio) = ulaz;
  final slika = img.decodeImage(bajtovi);
  if (slika == null) return null;

  var s = img.bakeOrientation(slika);
  // Okvir je računat za uspravan ekran; ako fotografija ipak nije
  // uspravna, šalje se cijela.
  if (s.height >= s.width) {
    final x = (dio.left * s.width).round();
    final y = (dio.top * s.height).round();
    final w = (dio.width * s.width).round();
    final h = (dio.height * s.height).round();
    if (w > 50 && h > 50) {
      s = img.copyCrop(s, x: x, y: y, width: w, height: h);
    }
  }

  final duza = math.max(s.width, s.height);
  if (duza > maxStranaSlike) {
    s = s.width >= s.height
        ? img.copyResize(s, width: maxStranaSlike)
        : img.copyResize(s, height: maxStranaSlike);
  }
  return Uint8List.fromList(img.encodeJpg(s, quality: 90));
}

class SlikanjeFakture extends StatefulWidget {
  const SlikanjeFakture({super.key});

  static Future<FajlFakture?> otvori(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push<FajlFakture>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const SlikanjeFakture(),
        ),
      );

  @override
  State<SlikanjeFakture> createState() => _SlikanjeFaktureState();
}

class _SlikanjeFaktureState extends State<SlikanjeFakture>
    with WidgetsBindingObserver {
  static const _gore = 96.0;
  static const _dole = 150.0;

  CameraController? _kamera;
  String? _greska;
  bool _blic = false;
  bool _slikanje = false;
  bool _pokretanje = false;
  Uint8List? _isjecena;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _pokreniKameru();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    _kamera?.dispose();
    super.dispose();
  }

  // Kamera se gasi kad aplikacija ode u pozadinu i pali kad se vrati.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final kamera = _kamera;
    if (state == AppLifecycleState.inactive) {
      if (kamera == null || !kamera.value.isInitialized) return;
      _kamera = null;
      kamera.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && _kamera == null) {
      _pokreniKameru();
    }
  }

  Future<void> _pokreniKameru() async {
    // Pitanje za dozvolu kamere na iOS-u šalje aplikaciju u "inactive" pa
    // nazad u "resumed"; ne pokreće se dvaput.
    if (_pokretanje) return;
    _pokretanje = true;
    try {
      final kamere = await availableCameras();
      if (!mounted) return;
      if (kamere.isEmpty) {
        setState(() => _greska = 'Kamera nije dostupna na ovom uređaju.');
        return;
      }
      final zadnja = kamere.firstWhere(
        (k) => k.lensDirection == CameraLensDirection.back,
        orElse: () => kamere.first,
      );
      final kamera = CameraController(
        zadnja,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await kamera.initialize();
      await kamera.lockCaptureOrientation(DeviceOrientation.portraitUp);
      await kamera.setFlashMode(_blic ? FlashMode.torch : FlashMode.off);
      if (!mounted) {
        await kamera.dispose();
        return;
      }
      setState(() {
        _kamera = kamera;
        _greska = null;
      });
    } on CameraException catch (e) {
      debugPrint('Kamera: ${e.code} ${e.description}');
      if (!mounted) return;
      setState(() {
        _greska = switch (e.code) {
          'CameraAccessDenied' ||
          'CameraAccessDeniedWithoutPrompt' ||
          'CameraAccessRestricted' =>
            'Aplikacija nema dozvolu za kameru. Uključite je u '
                'Podešavanja → Kalkulino → Kamera.',
          _ => 'Kamera se ne može pokrenuti.',
        };
      });
    } finally {
      _pokretanje = false;
    }
  }

  Future<void> _prebaciBlic() async {
    final kamera = _kamera;
    if (kamera == null) return;
    final novo = !_blic;
    try {
      await kamera.setFlashMode(novo ? FlashMode.torch : FlashMode.off);
      setState(() => _blic = novo);
    } on CameraException catch (e) {
      debugPrint('Blic: ${e.code}');
    }
  }

  Future<void> _fokusiraj(Offset tacka, Size ekran) async {
    final kamera = _kamera;
    if (kamera == null || !kamera.value.isInitialized) return;
    final dio = okvirNaFotografiji(
      Rect.fromCenter(center: tacka, width: 0, height: 0),
      ekran,
      _pregledUspravno(kamera),
      margina: 0,
    );
    try {
      await kamera.setFocusPoint(dio.topLeft);
      await kamera.setExposurePoint(dio.topLeft);
    } on CameraException catch (_) {
      // Neke kamere ne podržavaju fokus na tačku.
    }
  }

  Size _pregledUspravno(CameraController kamera) {
    final p = kamera.value.previewSize!;
    return Size(math.min(p.width, p.height), math.max(p.width, p.height));
  }

  Future<void> _slikaj(Size ekran) async {
    final kamera = _kamera;
    if (kamera == null || _slikanje) return;
    setState(() => _slikanje = true);
    try {
      final foto = await kamera.takePicture();
      final dio = okvirNaFotografiji(
        okvirFakture(ekran, gore: _gore, dole: _dole),
        ekran,
        _pregledUspravno(kamera),
      );
      final bajtovi = await foto.readAsBytes();
      final isjecena = await compute(isjeciFakturu, (bajtovi, dio));
      if (!mounted) return;
      setState(() => _isjecena = isjecena ?? bajtovi);
    } on CameraException catch (e) {
      debugPrint('Slikanje: ${e.code} ${e.description}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Slikanje nije uspjelo. Pokušajte ponovo.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _slikanje = false);
    }
  }

  void _potvrdi() {
    final bajtovi = _isjecena;
    if (bajtovi == null) return;
    final sada = DateTime.now();
    final oznaka =
        '${sada.year}${_dvije(sada.month)}${_dvije(sada.day)}_'
        '${_dvije(sada.hour)}${_dvije(sada.minute)}${_dvije(sada.second)}';
    Navigator.of(context).pop(FajlFakture(bajtovi, 'faktura_$oznaka.jpg'));
  }

  static String _dvije(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _isjecena != null ? _pregledFotografije() : _kameraSaOkvirom(),
      ),
    );
  }

  Widget _kameraSaOkvirom() {
    final kamera = _kamera;
    final greska = _greska;
    final padding = MediaQuery.paddingOf(context);

    return LayoutBuilder(
      builder: (context, ogranicenja) {
        final ekran = ogranicenja.biggest;
        final gore = _gore + padding.top;
        final dole = _dole + padding.bottom;
        final okvir = okvirFakture(ekran, gore: gore, dole: dole);
        final spremna = kamera != null && kamera.value.isInitialized;

        return Stack(
          fit: StackFit.expand,
          children: [
            if (spremna)
              GestureDetector(
                onTapUp: (d) => _fokusiraj(d.localPosition, ekran),
                child: ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox.fromSize(
                      size: _pregledUspravno(kamera),
                      child: CameraPreview(kamera),
                    ),
                  ),
                ),
              ),
            if (greska != null)
              _Poruka(tekst: greska)
            else if (!spremna)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
            if (greska == null)
              IgnorePointer(child: CustomPaint(painter: _OkvirPainter(okvir))),
            if (greska == null)
              Positioned(
                left: 24,
                right: 24,
                top: okvir.top - 34,
                child: const Text(
                  'Postavite fakturu unutar okvira',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    shadows: [Shadow(blurRadius: 6, color: Colors.black54)],
                  ),
                ),
              ),
            // Gornja traka: zatvori i blic.
            Positioned(
              top: padding.top + 8,
              left: 8,
              right: 8,
              child: Row(
                children: [
                  _OkruglaIkona(
                    ikona: Icons.close_rounded,
                    poruka: 'Zatvori',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (spremna)
                    _OkruglaIkona(
                      ikona: _blic
                          ? Icons.flashlight_on_rounded
                          : Icons.flashlight_off_rounded,
                      poruka: _blic ? 'Ugasi svjetlo' : 'Upali svjetlo',
                      aktivno: _blic,
                      onTap: _prebaciBlic,
                    ),
                ],
              ),
            ),
            // Dugme za slikanje.
            if (spremna)
              Positioned(
                left: 0,
                right: 0,
                bottom: padding.bottom + 28,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Ravna podloga, dobro svjetlo, bez sjenke',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 14),
                    _DugmeSlikaj(radi: _slikanje, onTap: () => _slikaj(ekran)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _pregledFotografije() {
    final padding = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        padding.top + 16,
        16,
        padding.bottom + 20,
      ),
      child: Column(
        children: [
          const Text(
            'Da li je faktura čitka?',
            style: TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(_isjecena!, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _isjecena = null),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Slikaj ponovo'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _potvrdi,
                  style: FilledButton.styleFrom(
                    backgroundColor: akcentAplikacije,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Koristi'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Zatamnjenje oko okvira, tanka ivica i naglašeni uglovi.
class _OkvirPainter extends CustomPainter {
  final Rect okvir;

  const _OkvirPainter(this.okvir);

  @override
  void paint(Canvas canvas, Size size) {
    final zaobljeno = RRect.fromRectAndRadius(okvir, const Radius.circular(14));

    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(zaobljeno),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    canvas.drawRRect(
      zaobljeno,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.6),
    );

    const duzina = 30.0;
    const r = 14.0;
    final ugao = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    final o = okvir;
    for (final (x, y, sx, sy) in [
      (o.left, o.top, 1.0, 1.0),
      (o.right, o.top, -1.0, 1.0),
      (o.left, o.bottom, 1.0, -1.0),
      (o.right, o.bottom, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + sy * duzina)
          ..lineTo(x, y + sy * r)
          ..arcToPoint(
            Offset(x + sx * r, y),
            radius: const Radius.circular(r),
            clockwise: sx * sy > 0,
          )
          ..lineTo(x + sx * duzina, y),
        ugao,
      );
    }
  }

  @override
  bool shouldRepaint(_OkvirPainter old) => old.okvir != okvir;
}

class _DugmeSlikaj extends StatelessWidget {
  final bool radi;
  final VoidCallback onTap;

  const _DugmeSlikaj({required this.radi, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Slikaj fakturu',
      child: GestureDetector(
        onTap: radi ? null : onTap,
        child: Container(
          width: 76,
          height: 76,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: radi ? Colors.white54 : Colors.white,
            ),
            child: radi
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: akcentAplikacije,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _OkruglaIkona extends StatelessWidget {
  final IconData ikona;
  final String poruka;
  final bool aktivno;
  final VoidCallback onTap;

  const _OkruglaIkona({
    required this.ikona,
    required this.poruka,
    required this.onTap,
    this.aktivno = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: poruka,
      child: Material(
        color: aktivno ? Colors.white : Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              ikona,
              color: aktivno ? Colors.black87 : Colors.white,
              size: 24,
            ),
          ),
        ),
      ),
    );
  }
}

class _Poruka extends StatelessWidget {
  final String tekst;

  const _Poruka({required this.tekst});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_rounded,
              color: Colors.white70,
              size: 48,
            ),
            const SizedBox(height: 14),
            Text(
              tekst,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
            const SizedBox(height: 18),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
              ),
              child: const Text('Zatvori'),
            ),
          ],
        ),
      ),
    );
  }
}
