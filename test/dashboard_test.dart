import 'package:flutter_test/flutter_test.dart';
import 'package:knjigovodstvo_app/models/dashboard.dart';

// Odgovor kao u dokumentaciji backenda (GET …/dashboard), bez omotača `data`.
const _odgovor = {
  'warehouses': [
    {
      'warehouse_id': 1,
      'warehouse_name': 'Magacin repromaterijala',
      'warehouse_type': 'raw_materials',
      'articles_count': 1843,
      'total_value': '125430.55',
    },
    {
      'warehouse_id': 2,
      'warehouse_name': 'Proizvodnja',
      'warehouse_type': 'production',
      'articles_count': 0,
      'total_value': '0.00',
    },
  ],
  'work_orders': {
    'total': 87,
    'drafts': 4,
    'latest': [
      {
        'id': 10,
        'status': 'draft',
        'date': '2026-11-14',
        'order_number': 'RN-10',
        'items_count': 3,
        'source_warehouse': {
          'id': 1,
          'name': 'Magacin repromaterijala',
          'type': 'raw_materials',
        },
      },
    ],
  },
  'purchase_calculations': {
    'total': 142,
    'drafts': 2,
    'latest': [
      {
        'id': 5,
        'status': 'draft',
        'date': '2026-11-13',
        'supplier_name': 'Dobavljač d.o.o.',
        'items_count': 7,
      },
    ],
  },
  'suppliers_count': 35,
  'customers_count': 61,
  'low_stock_count': 7,
};

void main() {
  test('čita pregled početne', () {
    final p = PregledPocetne.fromJson(_odgovor);

    expect(p.skladista, hasLength(2));
    expect(p.skladista.first.id, 1);
    expect(p.skladista.first.tip, 'raw_materials');
    expect(p.skladista.first.brojArtikala, 1843);
    expect(p.skladista.first.vrijednost, closeTo(125430.55, 0.001));
    expect(p.skladista.last.vrijednost, 0);

    expect(p.radniNalozi.ukupno, 87);
    expect(p.radniNalozi.nacrti, 4);
    expect(p.radniNalozi.zadnji.single.broj, 'RN-10');
    expect(p.radniNalozi.zadnji.single.brojStavki, 3);

    expect(p.kalkulacije.ukupno, 142);
    expect(p.kalkulacije.nacrti, 2);
    expect(p.kalkulacije.zadnji.single.brojStavki, 7);

    expect(p.dobavljaci, 35);
    expect(p.kupci, 61);
    expect(p.niskeZalihe, 7);
  });

  test('prazan odgovor daje nule', () {
    final p = PregledPocetne.fromJson(const {});
    expect(p.skladista, isEmpty);
    expect(p.radniNalozi.ukupno, 0);
    expect(p.kalkulacije.zadnji, isEmpty);
    expect(p.niskeZalihe, 0);
  });
}
