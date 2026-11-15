import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/services/podijeljene_fakture.dart';

Uint8List _b(List<int> v) => Uint8List.fromList([...v, 0, 0, 0, 0]);

void main() {
  test('naziv iz putanje', () {
    expect(nazivIzPutanje('/cache/share/Faktura%2012.pdf'), 'Faktura 12.pdf');
    expect(nazivIzPutanje('file:///tmp/a/racun.JPG?x=1'), 'racun.JPG');
    expect(nazivIzPutanje('/tmp/100%.pdf'), '100%.pdf');
    expect(nazivIzPutanje('/tmp/'), 'faktura');
  });

  test('faktura se prepoznaje po ekstenziji ili sadržaju', () {
    expect(nazivFakture('racun.pdf', _b([])), 'racun.pdf');
    expect(nazivFakture('slika.jpeg', _b([])), 'slika.jpeg');
    expect(
      nazivFakture('1700000', _b([0x25, 0x50, 0x44, 0x46])),
      '1700000.pdf',
    );
    expect(nazivFakture('img', _b([0xFF, 0xD8, 0xFF])), 'img.jpg');
    expect(nazivFakture('img', _b([0x89, 0x50, 0x4E, 0x47])), 'img.png');
    expect(nazivFakture('video.mp4', _b([0, 0, 0, 0x18])), isNull);
    expect(nazivFakture('x', Uint8List(0)), isNull);
  });
}
