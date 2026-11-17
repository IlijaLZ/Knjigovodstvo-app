import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/glasovne_komande/whisper_govor.dart';
import 'package:path/path.dart' as p;

Duration ms(int n) => Duration(milliseconds: n);

void main() {
  group('DetektorPauze', () {
    test('završava poslije pauze nakon govora', () {
      final d = DetektorPauze(pauza: ms(1300));
      var t = 0;
      bool korak(double db) => d.dodaj(db, ms(t += 100));
      // Tišina u sobi.
      for (var i = 0; i < 5; i++) {
        expect(korak(-60), isFalse);
      }
      // Govor.
      for (var i = 0; i < 10; i++) {
        expect(korak(-25), isFalse);
      }
      expect(d.cuoGovor, isTrue);
      // Tišina: kraj tek poslije 1,3 s.
      final rezultati = [for (var i = 0; i < 13; i++) korak(-60)];
      expect(rezultati.take(12), everyElement(isFalse));
      expect(rezultati.last, isTrue);
    });

    test('jedan glasan uzorak (klik) nije govor', () {
      final d = DetektorPauze(pauza: ms(1300));
      d.dodaj(-60, ms(100));
      d.dodaj(-20, ms(200));
      d.dodaj(-60, ms(300));
      expect(d.cuoGovor, isFalse);
    });

    test('bez govora odustaje poslije čekanja', () {
      final d = DetektorPauze(pauza: ms(1300), cekajPocetak: ms(1000));
      expect(d.dodaj(-60, ms(900)), isFalse);
      expect(d.dodaj(-60, ms(1000)), isTrue);
      expect(d.cuoGovor, isFalse);
    });
  });

  test('kontekstZaSnimak prati dužinu snimka', () {
    int zaSekundi(double s) => kontekstZaSnimak(44 + (s * 32000).round());
    expect(zaSekundi(1), 256);
    expect(zaSekundi(8), 450);
    expect(zaSekundi(40), 1500);
  });

  group('ocistiWhisperTekst', () {
    test('baca oznake i izmišljene rečenice', () {
      expect(ocistiWhisperTekst('[BLANK_AUDIO]\n'), '');
      expect(ocistiWhisperTekst(' (muzika) '), '');
      expect(ocistiWhisperTekst('Hvala na gledanju!'), '');
    });

    test('ostavlja izgovoreno', () {
      expect(
        ocistiWhisperTekst('\n Otvori mi sva trebovanja.\n'),
        'Otvori mi sva trebovanja.',
      );
    });
  });

  group('WhisperFajlovi', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('whisper_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('treba i whisper-cli.exe i model', () {
      expect(WhisperFajlovi.uFolderu(dir.path), isNull);
      File(p.join(dir.path, 'whisper-cli.exe')).writeAsStringSync('');
      expect(WhisperFajlovi.uFolderu(dir.path), isNull);
      File(p.join(dir.path, 'ggml-silero-vad.bin')).writeAsStringSync('');
      expect(WhisperFajlovi.uFolderu(dir.path), isNull);
      File(p.join(dir.path, 'ggml-small.bin')).writeAsStringSync('');
      final f = WhisperFajlovi.uFolderu(dir.path)!;
      expect(p.basename(f.model), 'ggml-small.bin');
    });
  });
}
