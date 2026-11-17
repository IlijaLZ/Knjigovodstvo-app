import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'whisper_govor.dart';

// Ono što kontroler glasa treba od prepoznavača govora. Na macOS-u (i
// mobilnim) to je sistemsko prepoznavanje preko speech_to_text, a na
// Windowsu lokalni Whisper, jer Windows dodatak za speech_to_text zna samo
// engleski.
abstract class Govor {
  // Na Windowsu Whisper, inače sistemsko prepoznavanje.
  factory Govor.zaPlatformu({String uvod = ''}) =>
      !kIsWeb && Platform.isWindows
      ? WhisperGovor(uvod: uvod)
      : SistemskiGovor();

  // Dodatni status (pored SpeechToText.listeningStatus/doneStatus): snimanje
  // je gotovo, govor se pretvara u tekst.
  static const String obradaStatus = 'obrada';

  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionError e) onError,
  });

  // Zašto initialize nije uspio, ako prepoznavač zna bolje od opšte poruke.
  String? get razlogNedostupnosti;

  // Dostupni jezici (npr. 'hr-HR', 'sr_RS').
  Future<List<String>> jezici();

  Future<bool> listen({
    required void Function(SpeechRecognitionResult r) onResult,
    required void Function(double nivo) onSoundLevelChange,
    required SpeechListenOptions listenOptions,
  });

  Future<void> stop();

  Future<void> cancel();
}

class SistemskiGovor implements Govor {
  final SpeechToText _govor = SpeechToText();

  @override
  String? get razlogNedostupnosti => null;

  @override
  Future<bool> initialize({
    required void Function(String status) onStatus,
    required void Function(SpeechRecognitionError e) onError,
  }) => _govor.initialize(onStatus: onStatus, onError: onError);

  @override
  Future<List<String>> jezici() async =>
      (await _govor.locales()).map((l) => l.localeId).toList();

  @override
  Future<bool> listen({
    required void Function(SpeechRecognitionResult r) onResult,
    required void Function(double nivo) onSoundLevelChange,
    required SpeechListenOptions listenOptions,
  }) async {
    final krenulo = await _govor.listen(
      onResult: onResult,
      onSoundLevelChange: onSoundLevelChange,
      listenOptions: listenOptions,
    );
    return krenulo == true;
  }

  @override
  Future<void> stop() => _govor.stop();

  @override
  Future<void> cancel() => _govor.cancel();
}
