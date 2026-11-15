import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/services/fakture_sa_telefona_service.dart';

void main() {
  test('računar na vezi: naziv, a bez naziva "Računar"', () {
    final r = RacunarNaVezi.fromJson({
      'device_id': 'abc',
      'device_name': 'Mac',
    });
    expect(r.uredjajId, 'abc');
    expect(r.naziv, 'Mac');

    final bez = RacunarNaVezi.fromJson({'device_id': 7, 'device_name': ' '});
    expect(bez.uredjajId, '7');
    expect(bez.naziv, 'Računar');
  });

  test('faktura sa telefona iz inbox odgovora', () {
    final f = FakturaSaTelefona.fromJson({
      'id': 12,
      'file_name': 'faktura.jpg',
      'sender_device_name': 'iPhone',
      'target_device_id': '9b1deb4d',
    });
    expect(f.id, 12);
    expect(f.nazivFajla, 'faktura.jpg');
    expect(f.posiljalac, 'iPhone');
    expect(f.zaUredjaj, '9b1deb4d');

    final bezNaziva = FakturaSaTelefona.fromJson({'id': 3});
    expect(bezNaziva.nazivFajla, 'faktura.jpg');
    expect(bezNaziva.posiljalac, isNull);
    expect(bezNaziva.zaUredjaj, isNull);
  });
}
