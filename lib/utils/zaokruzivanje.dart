// Iznosi i cijene se prikazuju sa 3 decimale BEZ zaokruživanja: višak
// decimala se odsijeca (277,075 / 10 = 27,7075 -> 27,707).
double odsijeci3(double v) {
  final x = v.abs() * 1000;
  // Mala (relativna) tolerancija poništava grešku binarnog zapisa
  // (138,535 je 138,53499999…, a mora ostati 138,535).
  final cijeli = (x + x * 1e-12 + 1e-9).floor();
  return (v < 0 ? -cijeli : cijeli) / 1000;
}

String tacanBroj(double v) {
  final t = odsijeci3(v).toStringAsFixed(3);
  return t == '-0.000' ? '0.000' : t;
}
