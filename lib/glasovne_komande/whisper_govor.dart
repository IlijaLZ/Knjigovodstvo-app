import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'govor.dart';

// Prepoznavanje govora na Windowsu, lokalno, preko whisper.cpp:
// mikrofon -> WAV (16 kHz, mono) -> whisper-cli.exe -> tekst.
// Ništa ne ide na internet.
//
// Whisper ne daje tekst dok se priča, nego tek na kraju, pa se snimanje
// završava samo: kad korisnik ućuti (DetektorPauze), kad istekne vrijeme
// ili kad se ponovo klikne zec / prečica.
//
// Fajlovi (preuzima ih tool/preuzmi_whisper.ps1 u windows/whisper/, a build
// ih kopira pored Kalkulino.exe u folder whisper/):
//   whisper-cli.exe (+ njegovi .dll fajlovi) i jedan model ggml-*.bin.
// Drugi folder se može zadati varijablom okruženja KALKULINO_WHISPER, a jezik
// (hr, bs ili sr) varijablom KALKULINO_WHISPER_JEZIK (podrazumijevano hr,
// jer uvijek piše latinicom).

class WhisperGovor implements Govor {
  WhisperGovor({this.uvod = ''});

  // Riječi koje se često izgovaraju (nazivi ekrana); Whisperu se daju kao
  // uvodni tekst, pa ih lakše prepozna.
  final String uvod;

  AudioRecorder? _snimac;
  WhisperFajlovi? _fajlovi;
  String? _razlog;

  void Function(String)? _naStatus;
  void Function(SpeechRecognitionError)? _naGresku;
  void Function(SpeechRecognitionResult)? _naRezultat;

  StreamSubscription<Amplitude>? _nivoi;
  Timer? _rok;
  DetektorPauze? _detektor;
  final Stopwatch _sat = Stopwatch();
  String? _jezik;

  bool _snima = false;
  bool _obrada = false;
  bool _otkazano = false;
  Process? _proces;

  @override
  String? get razlogNedostupnosti => _razlog;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionError e) onError,
  }) async {
    _naStatus = onStatus;
    _naGresku = onError;
    _fajlovi = WhisperFajlovi.pronadji();
    if (_fajlovi == null) {
      _razlog =
          'Nema Whispera za prepoznavanje govora. Pokreni '
          'tool/preuzmi_whisper.ps1 pa ponovo napravi aplikaciju.';
      debugPrint('[glas] whisper nije pronađen');
      return false;
    }
    debugPrint(
      '[glas] whisper: ${_fajlovi!.cli}, model: ${_fajlovi!.model}',
    );
    var dozvola = false;
    try {
      _snimac ??= AudioRecorder();
      // Ako se dodatak za mikrofon ne javi, ne čeka se zauvijek.
      dozvola = await _snimac!.hasPermission().timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
    } catch (e) {
      debugPrint('[glas] mikrofon: $e');
    }
    if (!dozvola) {
      _razlog =
          'Nema dozvole za mikrofon. Uključi je u Settings → Privacy & '
          'security → Microphone („Let desktop apps access your microphone”).';
      return false;
    }
    _razlog = null;
    return true;
  }

  @override
  Future<List<String>> jezici() async {
    final j = Platform.environment['KALKULINO_WHISPER_JEZIK']?.trim();
    return switch (j) {
      'bs' => ['bs-BA'],
      'sr' => ['sr-RS'],
      _ => ['hr-HR'],
    };
  }

  @override
  Future<bool> listen({
    required void Function(SpeechRecognitionResult r) onResult,
    required void Function(double nivo) onSoundLevelChange,
    required SpeechListenOptions listenOptions,
  }) async {
    final snimac = _snimac;
    if (snimac == null || _snima || _obrada) return false;
    _naRezultat = onResult;
    _otkazano = false;
    _jezik = (listenOptions.localeId ?? 'hr').substring(0, 2);
    final diktat = listenOptions.listenMode == ListenMode.dictation;
    _detektor = DetektorPauze(
      // Whisper ne javlja ništa dok se priča, pa se ne čeka 3 s kao kod
      // sistemskog prepoznavanja (tamo zec već vidi riječi).
      pauza: Duration(milliseconds: diktat ? 2200 : 1300),
    );
    final wav = p.join(Directory.systemTemp.path, 'kalkulino_glas_$pid.wav');
    try {
      await snimac.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: wav,
      );
    } catch (e) {
      debugPrint('[glas] snimanje nije krenulo: $e');
      _naGresku?.call(SpeechRecognitionError('error_audio', true));
      return false;
    }
    _snima = true;
    _sat
      ..reset()
      ..start();
    _nivoi = snimac
        .onAmplitudeChanged(const Duration(milliseconds: 100))
        .listen((a) {
          onSoundLevelChange(a.current);
          if (_detektor!.dodaj(a.current, _sat.elapsed)) stop();
        });
    _rok = Timer(listenOptions.listenFor ?? const Duration(seconds: 8), stop);
    _naStatus?.call(SpeechToText.listeningStatus);
    return true;
  }

  @override
  Future<void> stop() async {
    if (!_snima) return;
    _snima = false;
    _rok?.cancel();
    await _nivoi?.cancel();
    _nivoi = null;
    final wav = await _snimac?.stop();
    final cuo = _detektor?.cuoGovor ?? false;
    if (wav == null || !cuo || _otkazano) {
      _obrisi(wav);
      _naStatus?.call(SpeechToText.doneStatus);
      return;
    }
    _obrada = true;
    _naStatus?.call(Govor.obradaStatus);
    try {
      final tekst = await _prepoznaj(wav);
      if (_otkazano) return;
      debugPrint('[glas] whisper: "$tekst"');
      if (tekst.isNotEmpty) {
        _naRezultat?.call(
          SpeechRecognitionResult.init([
            SpeechRecognitionWords(
              tekst,
              null,
              SpeechRecognitionWords.missingConfidence,
            ),
          ], ResultType.finalResult),
        );
      }
      _naStatus?.call(SpeechToText.doneStatus);
    } catch (e) {
      debugPrint('[glas] whisper greška: $e');
      if (!_otkazano) {
        _naGresku?.call(SpeechRecognitionError('error_whisper', true));
        _naStatus?.call(SpeechToText.doneStatus);
      }
    } finally {
      _obrada = false;
      _proces = null;
      _obrisi(wav);
    }
  }

  @override
  Future<void> cancel() async {
    _otkazano = true;
    _proces?.kill();
    if (_snima) {
      _snima = false;
      _rok?.cancel();
      await _nivoi?.cancel();
      _nivoi = null;
      await _snimac?.cancel();
    }
    await _snimac?.dispose();
    _snimac = null;
  }

  Future<String> _prepoznaj(String wav) async {
    final f = _fajlovi!;
    final izlaz = p.join(
      Directory.systemTemp.path,
      'kalkulino_glas_${pid}_tekst',
    );
    final txt = File('$izlaz.txt');
    if (txt.existsSync()) txt.deleteSync();
    final niti = max(1, min(8, Platform.numberOfProcessors));
    final kontekst = kontekstZaSnimak(File(wav).lengthSync());
    final proces = await Process.start(
      f.cli,
      [
        '-m', f.model,
        '-f', wav,
        '-l', _jezik ?? 'hr',
        '-t', '$niti',
        '-ac', '$kontekst',
        '-nt', // bez vremenskih oznaka
        '-np', // bez ispisa napretka
        '-otxt',
        '-of', izlaz,
        if (uvod.isNotEmpty) ...['--prompt', uvod],
      ],
      workingDirectory: p.dirname(f.cli),
    );
    _proces = proces;
    // Izlaz se mora čitati, inače se proces može zaglaviti na punom baferu.
    final greske = StringBuffer();
    proces.stdout.drain<void>();
    proces.stderr
        .transform(const SystemEncoding().decoder)
        .listen(greske.write);
    final kod = await proces.exitCode;
    if (_otkazano) return '';
    if (kod != 0 || !txt.existsSync()) {
      throw 'whisper-cli izašao sa $kod: $greske';
    }
    final tekst = ocistiWhisperTekst(await txt.readAsString());
    txt.deleteSync();
    return tekst;
  }

  void _obrisi(String? putanja) {
    if (putanja == null) return;
    try {
      final f = File(putanja);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}

// Whisper uvijek obrađuje 30 s zvuka (1500 jedinica). Komanda traje par
// sekundi, pa se obrađuje samo dužina snimka (+1 s): na slabijem računaru
// to je razlika između ~9 s i ~3 s čekanja. Ispod 256 tačnost opada.
// [bajtova] je veličina WAV fajla (16 kHz, 16 bita, mono = 32000 B/s).
@visibleForTesting
int kontekstZaSnimak(int bajtova) {
  final sekundi = max(0, bajtova - 44) / 32000;
  return ((sekundi + 1) * 50).ceil().clamp(256, 1500);
}

// Gdje su whisper-cli.exe i model.
class WhisperFajlovi {
  WhisperFajlovi(this.cli, this.model);

  final String cli;
  final String model;

  static WhisperFajlovi? pronadji() {
    final env = Platform.environment['KALKULINO_WHISPER'];
    final exeFolder = p.dirname(Platform.resolvedExecutable);
    final folderi = [
      if (env != null && env.isNotEmpty) env,
      p.join(exeFolder, 'whisper'),
      // `flutter run` iz korijena projekta, bez novog builda.
      p.join(Directory.current.path, 'windows', 'whisper'),
    ];
    for (final folder in folderi) {
      final f = uFolderu(folder);
      if (f != null) return f;
    }
    return null;
  }

  @visibleForTesting
  static WhisperFajlovi? uFolderu(String folder) {
    final dir = Directory(folder);
    if (!dir.existsSync()) return null;
    final cli = p.join(folder, 'whisper-cli.exe');
    if (!File(cli).existsSync()) return null;
    final modeli =
        dir
            .listSync()
            .whereType<File>()
            .map((f) => f.path)
            .where((f) {
              final ime = p.basename(f).toLowerCase();
              return ime.startsWith('ggml-') &&
                  ime.endsWith('.bin') &&
                  !ime.contains('silero');
            })
            .toList()
          ..sort();
    if (modeli.isEmpty) return null;
    return WhisperFajlovi(cli, modeli.first);
  }
}

// Kad je korisnik počeo pričati i kad je ućutao, iz jačine zvuka (dBFS,
// -160..0). Prag se prilagođava buci u prostoriji: govor je ono što je
// bar 12 dB glasnije od najtišeg do sada.
class DetektorPauze {
  DetektorPauze({
    required this.pauza,
    this.cekajPocetak = const Duration(seconds: 6),
  });

  // Koliko tišine poslije govora znači kraj.
  final Duration pauza;

  // Koliko se čeka da korisnik uopšte počne pričati.
  final Duration cekajPocetak;

  double _tisina = 0;
  bool _imaTisinu = false;
  Duration? _zadnjiGovor;
  int _govorUzastopno = 0;

  bool get cuoGovor => _zadnjiGovor != null;

  // Vraća true kad snimanje treba završiti.
  bool dodaj(double db, Duration vrijeme) {
    if (db.isNaN || db.isInfinite) db = -160;
    if (!_imaTisinu || db < _tisina) {
      _tisina = db;
      _imaTisinu = true;
    } else {
      // Polako prati buku nagore (npr. upaljen ventilator).
      _tisina += 0.02 * (db - _tisina);
    }
    final govor = db > max(-55.0, _tisina + 12);
    // Jedan glasan uzorak (klik, kucanje) nije govor.
    _govorUzastopno = govor ? _govorUzastopno + 1 : 0;
    if (_govorUzastopno >= 2) _zadnjiGovor = vrijeme;
    final zadnji = _zadnjiGovor;
    if (zadnji == null) return vrijeme >= cekajPocetak;
    return vrijeme - zadnji >= pauza;
  }
}

// Whisper na tišini ili šumu zna "čuti" rečenice iz titlova i oznake tipa
// [BLANK_AUDIO]; to se baca.
String ocistiWhisperTekst(String t) {
  var s = t
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final malo = s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N} ]', unicode: true), '')
      .trim();
  if (malo.isEmpty || _izmisljeno.any(malo.contains)) return '';
  return s;
}

const List<String> _izmisljeno = [
  'hvala na gledanju',
  'hvala što ste gledali',
  'hvala sto ste gledali',
  'pretplatite se',
  'titlovi',
  'subtitles',
  'thank you for watching',
];
