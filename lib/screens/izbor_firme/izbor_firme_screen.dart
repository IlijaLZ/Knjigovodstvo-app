import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/firma_controller.dart';
import '../../models/company.dart';
import '../../routes/app_routes.dart';
import '../../widgets/glavni_header.dart' show FirmaZnak;
import '../../widgets/magacin_ui.dart';
import '../moduli/modul_ljuska.dart';
import '../osnovni_podaci/firme_screen.dart' show otvoriFormuFirme;

// Prvi ekran poslije prijave: korisnik bira firmu sa kojom radi.
// Ako nema nijednu, nudi se kreiranje nove.
class IzborFirmeScreen extends StatefulWidget {
  const IzborFirmeScreen({super.key});

  @override
  State<IzborFirmeScreen> createState() => _IzborFirmeScreenState();
}

class _IzborFirmeScreenState extends State<IzborFirmeScreen> {
  late final FirmaController _firme;

  @override
  void initState() {
    super.initState();
    final postojao = Get.isRegistered<FirmaController>();
    _firme = FirmaController.osiguraj();
    // Novi kontroler sam učitava firme (onInit); postojeći se osvježi.
    if (postojao) _firme.ucitajFirme();
  }

  void _izaberi(Company firma) {
    _firme.izaberiFirmu(firma);
    Get.offAllNamed(AppRoutes.moduli);
  }

  Future<void> _novaFirma() async {
    final nova = await otvoriFormuFirme(context);
    if (nova == null) return;
    await _firme.ucitajFirme();
    _izaberi(nova);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MagacinBoje.pozadina,
      body: Column(
        children: [
          const JednostavniHeader(),
          Expanded(
            child: Obx(() {
              final firme = _firme.firme.where((f) => !f.jeObrisana).toList();

              if (_firme.isLoading.value && firme.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }

              final greska = _firme.errorMessage.value;
              if (greska != null && firme.isEmpty) {
                return _Poruka(
                  ikona: Icons.cloud_off_rounded,
                  naslov: 'Firme se ne mogu učitati',
                  opis: greska,
                  dugme: GlatkoDugme(
                    tekst: 'Pokušaj ponovo',
                    ikona: Icons.refresh_rounded,
                    onTap: _firme.ucitajFirme,
                  ),
                );
              }

              if (firme.isEmpty) {
                return _Poruka(
                  ikona: Icons.business_rounded,
                  naslov: 'Još nemate nijednu firmu',
                  opis:
                      'Kreirajte firmu da biste počeli sa radom. '
                      'Skladišta firme se prave automatski.',
                  dugme: GlatkoDugme(
                    tekst: 'Kreiraj firmu',
                    ikona: Icons.add_rounded,
                    onTap: _novaFirma,
                  ),
                );
              }

              return _ListaFirmi(
                firme: firme,
                izabrana: _firme.izabranaFirma.value,
                onIzbor: _izaberi,
                onNova: _novaFirma,
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _ListaFirmi extends StatelessWidget {
  final List<Company> firme;
  final Company? izabrana;
  final ValueChanged<Company> onIzbor;
  final VoidCallback onNova;

  const _ListaFirmi({
    required this.firme,
    required this.izabrana,
    required this.onIzbor,
    required this.onNova,
  });

  @override
  Widget build(BuildContext context) {
    return Centrirano(
      maxSirina: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Izaberite firmu',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: MagacinBoje.naslov,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Sa kojom firmom želite raditi?',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: MagacinBoje.priguseno),
          ),
          const SizedBox(height: 24),
          for (final firma in firme) ...[
            _KarticaFirme(
              firma: firma,
              zadnja: firma == izabrana,
              onTap: () => onIzbor(firma),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          Center(
            child: GlatkoDugme(
              tekst: 'Nova firma',
              ikona: Icons.add_rounded,
              vrsta: VrstaDugmeta.sekundarno,
              onTap: onNova,
            ),
          ),
        ],
      ),
    );
  }
}

class _KarticaFirme extends StatelessWidget {
  final Company firma;
  final bool zadnja;
  final VoidCallback onTap;

  const _KarticaFirme({
    required this.firma,
    required this.zadnja,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final detalji = [
      if (firma.taxId != null) 'PIB ${firma.taxId}',
      if (firma.address != null) firma.address!,
    ].join(' · ');

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: zadnja
              ? hoverNijansa(akcentAplikacije, 0.4)
              : MagacinBoje.linija,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: akcentSvijetlo,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              FirmaZnak(naziv: firma.name, velicina: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      firma.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: MagacinBoje.naslov,
                      ),
                    ),
                    if (detalji.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        detalji,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: MagacinBoje.priguseno,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: MagacinBoje.svijetlo,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Poruka extends StatelessWidget {
  final IconData ikona;
  final String naslov;
  final String opis;
  final Widget dugme;

  const _Poruka({
    required this.ikona,
    required this.naslov,
    required this.opis,
    required this.dugme,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: akcentSvijetlo,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(ikona, size: 36, color: akcentAplikacije),
              ),
              const SizedBox(height: 18),
              Text(
                naslov,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.naslov,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                opis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: MagacinBoje.priguseno,
                ),
              ),
              const SizedBox(height: 22),
              dugme,
            ],
          ),
        ),
      ),
    );
  }
}
