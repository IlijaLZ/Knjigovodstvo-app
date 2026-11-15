import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/models/article.dart';
import 'package:knjigovodstvo_app/models/auth_models.dart';
import 'package:knjigovodstvo_app/models/partner.dart';
import 'package:knjigovodstvo_app/models/procitana_faktura.dart';
import 'package:knjigovodstvo_app/screens/dokumenta/kalkulacija_nabavnih_cijena/pregled_fakture_dialog.dart';

ProcitanaFaktura _faktura() => const ProcitanaFaktura(
  dobavljacNaziv: 'TEKSTIL MONTENEGRO DOO',
  dobavljacPib: '12345678',
  brojFakture: 'FM-2026-11-01',
  nesigurno: ['invoice_number'],
  upozorenja: [
    UpozorenjeFakture(kod: 'duplicate_invoice', poruka: 'Već postoji.'),
    UpozorenjeFakture(kod: 'sum_mismatch', poruka: 'Zbir se ne slaže.'),
  ],
  napomene: ['Kolone su zamijenjene.'],
  stavke: [
    ProcitanaStavka(
      redniBroj: 1,
      naziv: 'Pamuklu Kumaş - Beyaz, vrlo dugačak naziv artikla sa fakture',
      sifraDobavljaca: 'TK-1001',
      jmNaFakturi: 'm',
      kolicina: 50,
      fakturnaCijena: 10,
      iznos: 500,
    ),
    ProcitanaStavka(
      redniBroj: 8,
      naziv: 'Paketteme Poşeti',
      jmNaFakturi: 'm',
      fakturnaCijena: 5,
      iznos: 71,
      rabat: 5,
      nesigurno: ['quantity'],
      upozorenja: [
        UpozorenjeFakture(kod: 'missing_quantity', poruka: 'Nema količine.'),
      ],
    ),
  ],
);

void main() {
  for (final sirina in [360.0, 1280.0]) {
    testWidgets('pregled fakture bez grešaka rasporeda ($sirina px)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(sirina, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Object? rezultat;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    rezultat = await showDialog(
                      context: context,
                      builder: (_) => PregledFaktureDialog(
                        firmaId: 1,
                        faktura: _faktura(),
                        nazivFajla: 'faktura.jpg',
                        dobavljaci: const [],
                        izaberiArtikal: (s, t) async => IzborStavke(
                          const Artikal(
                            id: 7,
                            sifra: 'A-7',
                            naziv: 'Tkanina',
                            jm: 'm',
                          ),
                          s.kolicina ?? 14,
                          s.fakturnaCijena ?? 5,
                        ),
                      ),
                    );
                  },
                  child: const Text('otvori'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('otvori'));
      await tester.pumpAndSettle();

      expect(find.text('Ova faktura je već unesena'), findsOneWidget);
      expect(find.textContaining('DOBAVLJAČ NIJE PRONAĐEN'), findsOneWidget);
      expect(find.text('Zbir se ne slaže.'), findsOneWidget);
      expect(find.text('Nema količine.'), findsOneWidget);
      expect(find.text('Izaberi artikal'), findsNWidgets(2));
      expect(find.textContaining('0 od 2 stavki spremno'), findsOneWidget);

      // Obje stavke se povežu ručno, pa se preuzmu.
      for (var i = 0; i < 2; i++) {
        final dugme = find.text('Izaberi artikal').first;
        await tester.ensureVisible(dugme);
        await tester.pumpAndSettle();
        await tester.tap(dugme);
        await tester.pumpAndSettle();
      }
      expect(find.text('Preuzmi 2 stavki'), findsOneWidget);
      await tester.tap(find.text('Preuzmi 2 stavki'));
      await tester.pumpAndSettle();

      final r = rezultat as RezultatFakture;
      expect(r.stavke.map((p) => p.kolicina), [50, 14]);
      expect(r.stavke.first.sifraDobavljaca, 'TK-1001');
      expect(r.stavke.last.zaProvjeru, [
        'Nema količine.',
        'Nesigurno pročitano: količina',
      ]);
    });
  }

  Future<Object?> Function() otvoriSaKreiranjem(
    WidgetTester tester,
    Future<Partner> Function(ProcitanaFaktura f) kreiraj,
  ) {
    Object? rezultat;
    return () async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    rezultat = await showDialog(
                      context: context,
                      builder: (_) => PregledFaktureDialog(
                        firmaId: 1,
                        faktura: _faktura(),
                        nazivFajla: 'faktura.pdf',
                        dobavljaci: const [],
                        izaberiArtikal: (s, t) async => null,
                        kreirajDobavljaca: kreiraj,
                      ),
                    );
                  },
                  child: const Text('otvori'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('otvori'));
      await tester.pumpAndSettle();
      return () => rezultat;
    };
  }

  testWidgets('nepoznat dobavljač se kreira jednim klikom', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    ProcitanaFaktura? poslano;
    final rezultat =
        await otvoriSaKreiranjem(tester, (f) async {
              poslano = f;
              return Partner(
                id: 42,
                naziv: f.dobavljacNaziv!,
                pib: f.dobavljacPib,
              );
            })()
            as Object? Function();

    expect(find.text('DOBAVLJAČ NIJE U ŠIFARNIKU'), findsOneWidget);
    await tester.tap(find.text('Dodaj kao dobavljača'));
    await tester.pumpAndSettle();

    expect(poslano?.dobavljacPib, '12345678');
    expect(find.text('Dodaj kao dobavljača'), findsNothing);
    expect(find.text('TEKSTIL MONTENEGRO DOO'), findsOneWidget);

    await tester.tap(find.textContaining('Preuzmi'));
    await tester.pumpAndSettle();
    expect((rezultat() as RezultatFakture).dobavljac?.id, 42);
  });

  testWidgets('greška pri kreiranju dobavljača se prikaže', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await otvoriSaKreiranjem(
      tester,
      (_) async => throw ApiException('PIB već postoji.'),
    )();
    await tester.tap(find.text('Dodaj kao dobavljača'));
    await tester.pumpAndSettle();

    expect(find.text('PIB već postoji.'), findsOneWidget);
    expect(find.text('Dodaj kao dobavljača'), findsOneWidget);
  });
}
