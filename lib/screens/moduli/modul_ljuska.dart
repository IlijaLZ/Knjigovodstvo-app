import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/firma_controller.dart';
import '../../routes/app_routes.dart';
import '../../widgets/glavni_header.dart' show FirmaZnak, OdjavaDugme;
import '../../widgets/logo.dart';
import '../../widgets/magacin_ui.dart';

// Zajednički dijelovi ekrana poslije prijave: jednostavni header (izbor
// firme, izbor modula) i ljuska za module koji imaju svoj navbar
// (finansijsko knjigovodstvo, izvještaji, zarade).

const double _sirinaUskog = 800;

// Logo + naziv aplikacije; klik vodi na izbor modula (ako je dat onTap).
class _Logo extends StatelessWidget {
  final VoidCallback? onTap;
  final bool saNazivom;

  const _Logo({this.onTap, this.saNazivom = true});

  @override
  Widget build(BuildContext context) {
    final sadrzaj = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const LogoZnak(velicina: 38),
        if (saNazivom) ...[
          const SizedBox(width: 10),
          const LogoNaziv(velicina: 16.5, boja: MagacinBoje.naslov),
        ],
      ],
    );
    if (onTap == null) return sadrzaj;
    return Tooltip(
      message: 'Svi moduli',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: sadrzaj),
      ),
    );
  }
}

// Izabrana firma; klik vraća na izbor firme.
class FirmaCip extends StatelessWidget {
  final bool kompaktno;

  const FirmaCip({super.key, this.kompaktno = false});

  @override
  Widget build(BuildContext context) {
    final firme = FirmaController.osiguraj();
    return Obx(() {
      final firma = firme.izabranaFirma.value;
      if (firma == null) return const SizedBox.shrink();
      return Tooltip(
        message: 'Promijeni firmu',
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: MagacinBoje.linija),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Get.offAllNamed(AppRoutes.izborFirme),
            child: Container(
              height: 42,
              constraints: const BoxConstraints(maxWidth: 260),
              padding: EdgeInsets.fromLTRB(5, 5, kompaktno ? 5 : 10, 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FirmaZnak(naziv: firma.name),
                  if (!kompaktno) ...[
                    const SizedBox(width: 9),
                    Flexible(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'FIRMA',
                            style: TextStyle(
                              fontSize: 9,
                              height: 1.1,
                              letterSpacing: 0.9,
                              fontWeight: FontWeight.w800,
                              color: MagacinBoje.svijetlo,
                            ),
                          ),
                          Text(
                            firma.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: MagacinBoje.naslov,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.swap_horiz_rounded,
                      size: 17,
                      color: MagacinBoje.priguseno,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

BoxDecoration get _dekoracijaHeadera => const BoxDecoration(
  color: Colors.white,
  border: Border(bottom: BorderSide(color: MagacinBoje.linija)),
  boxShadow: [
    BoxShadow(color: Color(0x080F172A), blurRadius: 12, offset: Offset(0, 4)),
  ],
);

// Header za izbor firme i izbor modula: logo, (firma), odjava.
class JednostavniHeader extends StatelessWidget {
  final bool saFirmom;

  const JednostavniHeader({super.key, this.saFirmom = false});

  @override
  Widget build(BuildContext context) {
    final usko = MediaQuery.sizeOf(context).width < 600;
    return Container(
      decoration: _dekoracijaHeadera,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              SizedBox(width: usko ? 14 : 20),
              const _Logo(),
              // Firma i odjava su priljubljene uz desni rub.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: saFirmom
                      ? FirmaCip(kompaktno: usko)
                      : const SizedBox.shrink(),
                ),
              ),
              if (saFirmom) const SizedBox(width: 8),
              OdjavaDugme(kompaktno: usko),
              SizedBox(width: usko ? 14 : 20),
            ],
          ),
        ),
      ),
    );
  }
}

// Sadržaj centriran vodoravno i uspravno; skrola se kad ne stane.
class Centrirano extends StatelessWidget {
  final double maxSirina;
  final Widget child;

  const Centrirano({super.key, required this.maxSirina, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (c.maxHeight - 64).clamp(0, double.infinity),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxSirina),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Ljuska modula
// ---------------------------------------------------------------------------

// Jedna stavka navbara modula. Bez ekrana prikazuje se "U izradi".
class ModulStavka {
  final String naziv;
  final IconData ikona;
  final WidgetBuilder? ekran;

  const ModulStavka(this.naziv, this.ikona, {this.ekran});
}

// Modul sa svojim headerom (navbar) i ekranima.
class ModulLjuska extends StatefulWidget {
  final String naziv;
  final IconData ikona;
  final Color boja;
  final List<ModulStavka> stavke;

  const ModulLjuska({
    super.key,
    required this.naziv,
    required this.ikona,
    required this.boja,
    required this.stavke,
  });

  @override
  State<ModulLjuska> createState() => _ModulLjuskaState();
}

class _ModulLjuskaState extends State<ModulLjuska> {
  int _izabrano = 0;

  void _otvori(int i) => setState(() => _izabrano = i);

  @override
  Widget build(BuildContext context) {
    final usko = MediaQuery.sizeOf(context).width < _sirinaUskog;
    final stavka = widget.stavke[_izabrano];

    return Scaffold(
      backgroundColor: MagacinBoje.pozadina,
      body: Column(
        children: [
          _ModulHeader(
            naziv: widget.naziv,
            ikona: widget.ikona,
            boja: widget.boja,
            stavke: widget.stavke,
            izabrano: _izabrano,
            usko: usko,
            onIzbor: _otvori,
          ),
          Expanded(
            child:
                stavka.ekran?.call(context) ??
                UIzradi(
                  naslov: stavka.naziv,
                  ikona: stavka.ikona,
                  boja: widget.boja,
                ),
          ),
        ],
      ),
    );
  }
}

class _ModulHeader extends StatelessWidget {
  final String naziv;
  final IconData ikona;
  final Color boja;
  final List<ModulStavka> stavke;
  final int izabrano;
  final bool usko;
  final ValueChanged<int> onIzbor;

  const _ModulHeader({
    required this.naziv,
    required this.ikona,
    required this.boja,
    required this.stavke,
    required this.izabrano,
    required this.usko,
    required this.onIzbor,
  });

  void _naModule() => Get.offAllNamed(AppRoutes.moduli);

  @override
  Widget build(BuildContext context) {
    final oznaka = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: hoverNijansa(boja, 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ikona, size: 17, color: boja),
          const SizedBox(width: 7),
          Text(
            naziv,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: boja,
            ),
          ),
        ],
      ),
    );

    if (usko) {
      return Container(
        decoration: _dekoracijaHeadera,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                const SizedBox(width: 8),
                PopupMenuButton<int>(
                  tooltip: 'Meni',
                  icon: const Icon(Icons.menu_rounded),
                  color: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  onSelected: (i) => i < 0 ? _naModule() : onIzbor(i),
                  itemBuilder: (_) => [
                    for (var i = 0; i < stavke.length; i++)
                      PopupMenuItem(
                        value: i,
                        child: Row(
                          children: [
                            Icon(
                              stavke[i].ikona,
                              size: 18,
                              color: i == izabrano
                                  ? boja
                                  : MagacinBoje.priguseno,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              stavke[i].naziv,
                              style: TextStyle(
                                fontWeight: i == izabrano
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: -1,
                      child: Row(
                        children: [
                          Icon(Icons.apps_rounded, size: 18),
                          SizedBox(width: 10),
                          Text('Svi moduli'),
                        ],
                      ),
                    ),
                  ],
                ),
                _Logo(onTap: _naModule, saNazivom: false),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    stavke[izabrano].naziv,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: MagacinBoje.naslov,
                    ),
                  ),
                ),
                const FirmaCip(kompaktno: true),
                const SizedBox(width: 4),
                const OdjavaDugme(kompaktno: true),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: _dekoracijaHeadera,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              const SizedBox(width: 20),
              _Logo(onTap: _naModule, saNazivom: false),
              const SizedBox(width: 12),
              oznaka,
              Container(
                width: 1,
                height: 28,
                margin: const EdgeInsets.symmetric(horizontal: 14),
                color: MagacinBoje.linija,
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < stavke.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: _NavDugme(
                            stavka: stavke[i],
                            aktivno: i == izabrano,
                            boja: boja,
                            onTap: () => onIzbor(i),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const FirmaCip(),
              const SizedBox(width: 8),
              const OdjavaDugme(kompaktno: true),
              const SizedBox(width: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavDugme extends StatelessWidget {
  final ModulStavka stavka;
  final bool aktivno;
  final Color boja;
  final VoidCallback onTap;

  const _NavDugme({
    required this.stavka,
    required this.aktivno,
    required this.boja,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: aktivno ? hoverNijansa(boja, 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: const Color(0xFFF1F5F9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                stavka.ikona,
                size: 17,
                color: aktivno ? boja : MagacinBoje.priguseno,
              ),
              const SizedBox(width: 7),
              Text(
                stavka.naziv,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: aktivno ? boja : MagacinBoje.tekst,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Privremeni sadržaj stavke koja još nije urađena.
class UIzradi extends StatelessWidget {
  final String naslov;
  final IconData ikona;
  final Color boja;

  const UIzradi({
    super.key,
    required this.naslov,
    required this.ikona,
    required this.boja,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: hoverNijansa(boja, 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(ikona, size: 34, color: boja),
            ),
            const SizedBox(height: 18),
            Text(
              naslov,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: MagacinBoje.naslov,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Ovaj dio je u izradi.',
              style: TextStyle(fontSize: 14, color: MagacinBoje.priguseno),
            ),
          ],
        ),
      ),
    );
  }
}
