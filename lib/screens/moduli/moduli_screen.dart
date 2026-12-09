import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/firma_controller.dart';
import '../../routes/app_routes.dart';
import '../../widgets/magacin_ui.dart';
import 'modul_ljuska.dart';

// Boje modula (koriste ih i headeri modula).
const Color bojaMaterijalno = akcentAplikacije;
const Color bojaFinansijsko = Color(0xFF2563EB);
const Color bojaIzvjestaji = Color(0xFF7C3AED);
const Color bojaZarade = Color(0xFFD97706);

class _Modul {
  final String naziv;
  final String opis;
  final IconData ikona;
  final Color boja;
  final String ruta;

  const _Modul(this.naziv, this.opis, this.ikona, this.boja, this.ruta);
}

const _moduli = [
  _Modul(
    'Materijalno knjigovodstvo',
    'Artikli, magacini, kalkulacije, radni nalozi i narudžbe.',
    Icons.inventory_2_rounded,
    bojaMaterijalno,
    AppRoutes.main,
  ),
  _Modul(
    'Finansijsko knjigovodstvo',
    'Nalozi za knjiženje, glavna knjiga, konta i partneri.',
    Icons.account_balance_rounded,
    bojaFinansijsko,
    AppRoutes.finansijsko,
  ),
  _Modul(
    'Izvještaji',
    'Bilansi, poslovni rezultat i ostali izvještaji.',
    Icons.bar_chart_rounded,
    bojaIzvjestaji,
    AppRoutes.izvjestaji,
  ),
  _Modul(
    'Zarade',
    'Zaposleni, obračun plata i doprinosa.',
    Icons.payments_rounded,
    bojaZarade,
    AppRoutes.zarade,
  ),
];

// Izbor modula nakon izbora firme.
class ModuliScreen extends StatelessWidget {
  const ModuliScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final firme = FirmaController.osiguraj();

    return Scaffold(
      backgroundColor: MagacinBoje.pozadina,
      body: Column(
        children: [
          const JednostavniHeader(saFirmom: true),
          Expanded(
            child: Centrirano(
              maxSirina: 880,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Izaberite modul',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: MagacinBoje.naslov,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Obx(
                    () => Text(
                      firme.izabranaFirma.value?.name ?? '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14.5,
                        color: MagacinBoje.priguseno,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, c) {
                      final dvaStupca = c.maxWidth >= 600;
                      final sirina = dvaStupca
                          ? (c.maxWidth - 16) / 2
                          : c.maxWidth;
                      return Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final m in _moduli)
                            SizedBox(
                              width: sirina,
                              child: _KarticaModula(modul: m),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KarticaModula extends StatefulWidget {
  final _Modul modul;

  const _KarticaModula({required this.modul});

  @override
  State<_KarticaModula> createState() => _KarticaModulaState();
}

class _KarticaModulaState extends State<_KarticaModula> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.modul;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => Get.offAllNamed(m.ruta),
        child: AnimatedContainer(
          duration: hoverTrajanje,
          curve: hoverKriva,
          height: 168,
          padding: const EdgeInsets.all(20),
          transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hover ? hoverNijansa(m.boja, 0.45) : MagacinBoje.linija,
            ),
            boxShadow: [
              BoxShadow(
                color: _hover
                    ? m.boja.withValues(alpha: 0.14)
                    : const Color(0x080F172A),
                blurRadius: _hover ? 22 : 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: hoverNijansa(m.boja, 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(m.ikona, color: m.boja, size: 26),
                  ),
                  const Spacer(),
                  AnimatedOpacity(
                    duration: hoverTrajanje,
                    opacity: _hover ? 1 : 0.35,
                    child: Icon(Icons.arrow_forward_rounded, color: m.boja),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                m.naziv,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.naslov,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                m.opis,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: MagacinBoje.priguseno,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
