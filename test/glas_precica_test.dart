import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:knjigovodstvo_app/glasovne_komande/glasovno_dugme.dart';
import 'package:knjigovodstvo_app/glasovne_komande/zec_panel.dart';

void main() {
  testWidgets('⌘⇧Space pokreće zeca bez ikakvog dugmeta', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: const Scaffold(body: Text('glavni')),
        builder: (context, child) => ZecSloj(child: child!),
      ),
    );
    final c = glasovniController();
    expect(c.zec.value, isNull);

    // ⌘ na macOS-u, Ctrl na Windowsu.
    final mod = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(mod);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(mod);
    // Na Windowsu se prije odgovora pita za mikrofon (asinhrono).
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      if (c.zec.value != null) break;
    }

    // Test se ne pokreće kao Kalkulino.app (macOS) i nema mikrofona
    // (Windows), pa zec javlja da ne može slušati — dokaz da je prečica
    // stigla do kontrolera.
    expect(c.zec.value, isNotNull);
    c.sakrij();
    await tester.pump(const Duration(seconds: 1));
  });
}
