import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../models/company.dart';
import '../../../models/narudzba.dart';
import '../../../stampa/narudzba_pdf.dart';
import '../../../stampa/pdf_zajednicko.dart';
import '../../../stampa/pregled_stampe.dart';
import '../../../widgets/bogati_tekst/bogati_editor.dart';
import '../../../widgets/magacin_ui.dart';
import '../../../widgets/zec_jezik.dart';

// Zajedničko za listu narudžbi i ekran narudžbe: status, datum, PDF i
// izgled mejla koji dobija dobavljač.

String datumNarudzbe(DateTime? d, {bool saVremenom = true}) {
  if (d == null) return '—';
  final dd = d.day.toString().padLeft(2, '0');
  final mm = d.month.toString().padLeft(2, '0');
  if (!saVremenom) return '$dd.$mm.${d.year}';
  final hh = d.hour.toString().padLeft(2, '0');
  final mi = d.minute.toString().padLeft(2, '0');
  return '$dd.$mm.${d.year}. $hh:$mi';
}

String naslovMejla(Narudzba n, Company? firma) => [
  n.broj == null || n.broj!.isEmpty ? 'Narudžba' : 'Narudžba ${n.broj}',
  if (firma != null) firma.name,
].join(' — ');

String _nazivPdf(Narudzba n) => pdfNazivFajla(
  n.broj == null || n.broj!.isEmpty ? 'Narudzba' : 'Narudzba_${n.broj}',
);

Future<void> pregledNarudzbePdf(
  BuildContext context,
  Narudzba n,
  Company? firma,
) {
  return prikaziPregledStampe(
    context,
    naslov: n.broj == null ? 'Narudžba' : 'Narudžba ${n.broj}',
    nazivFajla: _nazivPdf(n),
    napravi: (format) =>
        napraviNarudzbaPdf(narudzba: n, firma: firma, format: format),
  );
}

Future<void> preuzmiNarudzbuPdf(
  BuildContext context,
  Narudzba n,
  Company? firma,
) async {
  final poruke = ScaffoldMessenger.of(context);
  try {
    final bajtovi = await napraviNarudzbaPdf(narudzba: n, firma: firma);
    final uri = await FilePicker.saveFile(
      fileName: _nazivPdf(n),
      bytes: bajtovi,
      mimeType: 'application/pdf',
      dialogTitle: 'Sačuvaj PDF',
    );
    if (uri != null) {
      poruke.showSnackBar(const SnackBar(content: Text('PDF je sačuvan.')));
    }
  } catch (e) {
    poruke.showSnackBar(SnackBar(content: Text('PDF nije sačuvan.\n$e')));
  }
}

const double sirinaStatusaNarudzbe = 98;

class StatusNarudzbe extends StatelessWidget {
  final Narudzba narudzba;

  const StatusNarudzbe(this.narudzba, {super.key});

  @override
  Widget build(BuildContext context) {
    final (tekst, ikona, boja, pozadina) = narudzba.imaGresku
        ? (
            'Greška',
            Icons.error_outline_rounded,
            MagacinBoje.crvena,
            MagacinBoje.crvenaSvijetlo,
          )
        : narudzba.naCekanju
        ? (
            'U slanju',
            Icons.schedule_send_outlined,
            MagacinBoje.narandzasta,
            MagacinBoje.narandzastaSvijetlo,
          )
        : (
            'Poslano',
            Icons.mark_email_read_outlined,
            MagacinBoje.zelena,
            MagacinBoje.zelenaSvijetlo,
          );
    return Tooltip(
      message: narudzba.greska ?? '',
      child: Container(
        width: sirinaStatusaNarudzbe,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: pozadina,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(ikona, size: 12, color: boja),
            const SizedBox(width: 4),
            Text(
              tekst,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: boja,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Mejl onako kako ga vidi dobavljač: zaglavlje, poruka, tabela artikala i
// PDF u prilogu.
class PregledMejla extends StatelessWidget {
  final Narudzba narudzba;
  final Company? firma;
  // Traka ispod zaglavlja (npr. stanje prevoda); bez nje se za strani
  // jezik bez prevoda prikazuje obična napomena.
  final Widget? traka;

  const PregledMejla({
    super.key,
    required this.narudzba,
    this.firma,
    this.traka,
  });

  @override
  Widget build(BuildContext context) {
    final n = narudzba;

    Widget zaglavlje(
      String oznaka,
      String vrijednost, {
      bool jako = false,
      Widget? ispred,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              oznaka,
              style: const TextStyle(
                fontSize: 12.5,
                color: MagacinBoje.svijetlo,
              ),
            ),
          ),
          if (ispred != null) ...[ispred, const SizedBox(width: 6)],
          Expanded(
            child: Text(
              vrijednost,
              style: TextStyle(
                fontSize: jako ? 15 : 13,
                fontWeight: jako ? FontWeight.w800 : FontWeight.w500,
                color: MagacinBoje.naslov,
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MagacinBoje.linija),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0F172A),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            color: MagacinBoje.zaglavlje,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                zaglavlje(
                  'Naslov',
                  n.naslovMejla ?? naslovMejla(n, firma),
                  jako: true,
                ),
                zaglavlje('Od', firma?.name ?? '—'),
                zaglavlje(
                  'Za',
                  n.email.isEmpty
                      ? '—'
                      : n.dobavljac.isEmpty
                      ? n.email
                      : '${n.dobavljac} <${n.email}>',
                ),
                zaglavlje(
                  'Jezik',
                  nazivJezika(n.jezik),
                  ispred: ZastavaJezika(jezik: n.jezik, visina: 16),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: MagacinBoje.linija),
          // Prije slanja prevod još ne postoji: prikazuje se original uz
          // napomenu na koji jezik ide.
          if (traka != null)
            traka!
          else if (jezikSePrevodi(n.jezik) && !n.imaPrevod)
            NapomenaPrevoda(jezik: n.jezik),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: n.dokumentZaDobavljaca.jePrazan
                ? const Text(
                    'Poruka je prazna.',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      color: MagacinBoje.svijetlo,
                    ),
                  )
                : BogatiPrikaz(dokument: n.dokumentZaDobavljaca),
          ),
          if (n.stavke.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
              child: TabelaStavkiNarudzbe(
                stavke: n.stavke,
                jezik: n.jezik,
                kompaktno: true,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                decoration: BoxDecoration(
                  color: MagacinBoje.crvenaPozadina,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: hoverNijansa(MagacinBoje.crvena, 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 20,
                      color: MagacinBoje.crvena,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _nazivPdf(n),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: MagacinBoje.naslov,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TabelaStavkiNarudzbe extends StatelessWidget {
  final List<StavkaNarudzbe> stavke;
  // Jezik narudžbe: JM se prikazuje kako je vidi dobavljač.
  final String jezik;
  final bool kompaktno;

  const TabelaStavkiNarudzbe({
    super.key,
    required this.stavke,
    this.jezik = jezikPodrazumijevani,
    this.kompaktno = false,
  });

  @override
  Widget build(BuildContext context) {
    final velicina = kompaktno ? 12.5 : 13.5;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: MagacinBoje.linija),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: MagacinBoje.zaglavlje,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: const Row(
              children: [
                SizedBox(width: 36, child: _NaslovKolone('Rb.')),
                Expanded(child: _NaslovKolone('Artikal')),
                SizedBox(width: 50, child: _NaslovKolone('JM')),
                SizedBox(
                  width: 90,
                  child: _NaslovKolone('Količina', desno: true),
                ),
              ],
            ),
          ),
          for (var i = 0; i < stavke.length; i++)
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: kompaktno ? 7 : 10,
              ),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: MagacinBoje.linijaSvijetla),
                ),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 36,
                    child: Text(
                      '${i + 1}.',
                      style: TextStyle(
                        fontSize: velicina - 1,
                        color: MagacinBoje.svijetlo,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${stavke[i].sifra ?? '#${stavke[i].articleId}'}  ',
                            style: TextStyle(
                              fontSize: velicina - 2,
                              color: MagacinBoje.svijetlo,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(text: stavke[i].nazivZaDobavljaca),
                          if (stavke[i].prevedenNaziv != null)
                            TextSpan(
                              text: '  (${stavke[i].naziv})',
                              style: TextStyle(
                                fontSize: velicina - 1.5,
                                fontWeight: FontWeight.w500,
                                color: MagacinBoje.svijetlo,
                              ),
                            ),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: velicina,
                        color: MagacinBoje.naslov,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 50,
                    child: Text(
                      stavke[i].jmZaDobavljaca(jezik),
                      style: TextStyle(
                        fontSize: velicina - 1,
                        color: MagacinBoje.priguseno,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: Text(
                      pdfKolicina(stavke[i].kolicina),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: velicina,
                        fontWeight: FontWeight.w800,
                        color: akcentAplikacije,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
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
      fontSize: 10,
      letterSpacing: 0.8,
      fontWeight: FontWeight.w800,
      color: MagacinBoje.priguseno,
    ),
  );
}

class NapomenaPrevoda extends StatelessWidget {
  final String jezik;

  const NapomenaPrevoda({super.key, required this.jezik});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.translate_rounded,
            size: 17,
            color: Color(0xFF2563EB),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Dobavljač dobija prevod na jezik: ${nazivJezika(jezik)} '
              '(poruka, nazivi artikala i PDF). Ispod je original.',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E40AF),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Padajući meni jezika narudžbe.
class PoljeJezika extends StatelessWidget {
  final String vrijednost;
  final ValueChanged<String>? onChanged;
  final String? errorText;

  const PoljeJezika({
    super.key,
    required this.vrijednost,
    this.onChanged,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const OznakaPolja('Jezik narudžbe'),
        DropdownButtonFormField<String>(
          key: ValueKey('jezik-$vrijednost'),
          initialValue: jezikZaIzbor(vrijednost),
          isExpanded: true,
          borderRadius: BorderRadius.circular(12),
          dropdownColor: Colors.white,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: MagacinBoje.priguseno,
          ),
          decoration: dekoracijaPolja(
            ikona: Icons.translate_rounded,
            errorText: errorText,
          ),
          items: [
            for (final (kod, naziv) in jeziciNarudzbe)
              DropdownMenuItem(
                value: kod,
                child: Row(
                  children: [
                    ZastavaJezika(jezik: kod, visina: 20),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          text: naziv,
                          children: [
                            if (kod == jezikPodrazumijevani)
                              const TextSpan(
                                text: '  · podrazumijevano',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: MagacinBoje.svijetlo,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: onChanged == null ? null : (v) => onChanged!(v!),
        ),
      ],
    );
  }
}

// Ponovno slanje: mejl i jezik (podrazumijevano oni sa kojima je
// narudžba sačuvana). Vraća (email, jezik) ili null ako je odustao.
Future<(String, String)?> dijalogPonovnogSlanja(
  BuildContext context,
  Narudzba n,
) {
  return showDialog<(String, String)>(
    context: context,
    builder: (_) => _PonovnoSlanje(narudzba: n),
  );
}

class _PonovnoSlanje extends StatefulWidget {
  final Narudzba narudzba;

  const _PonovnoSlanje({required this.narudzba});

  @override
  State<_PonovnoSlanje> createState() => _PonovnoSlanjeState();
}

class _PonovnoSlanjeState extends State<_PonovnoSlanje> {
  late final TextEditingController _email = TextEditingController(
    text: widget.narudzba.email,
  );
  late String _jezik = jezikZaIzbor(widget.narudzba.jezik);
  String? _greska;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _potvrdi() {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _greska = 'Unesite ispravan e-mail.');
      return;
    }
    Navigator.pop(context, (email, _jezik));
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.narudzba;
    final noviJezik = _jezik != jezikZaIzbor(n.jezik);
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                n.broj == null
                    ? 'Pošalji ponovo'
                    : 'Pošalji ponovo narudžbu ${n.broj}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: MagacinBoje.naslov,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Mejl sa PDF-om ide ponovo dobavljaču. Možete promijeniti '
                'adresu ili jezik.',
                style: TextStyle(fontSize: 13, color: MagacinBoje.priguseno),
              ),
              const SizedBox(height: 20),
              const OznakaPolja('E-mail', obavezno: true),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: dekoracijaPolja(
                  ikona: Icons.alternate_email_rounded,
                  errorText: _greska,
                ),
                onChanged: (_) => setState(() => _greska = null),
                onSubmitted: (_) => _potvrdi(),
              ),
              const SizedBox(height: 14),
              PoljeJezika(
                vrijednost: _jezik,
                onChanged: (v) => setState(() => _jezik = v),
              ),
              if (noviJezik && jezikSePrevodi(_jezik)) ...[
                const SizedBox(height: 8),
                Text(
                  'Narudžba se prevodi iznova na jezik: '
                  '${nazivJezika(_jezik)}. Slanje traje nekoliko sekundi duže.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: MagacinBoje.priguseno,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: [
                  GlatkoDugme(
                    tekst: 'Odustani',
                    vrsta: VrstaDugmeta.sekundarno,
                    onTap: () => Navigator.pop(context),
                  ),
                  GlatkoDugme(
                    tekst: 'Pošalji',
                    ikona: Icons.send_rounded,
                    onTap: _potvrdi,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
