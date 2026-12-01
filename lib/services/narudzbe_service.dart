import '../models/narudzba.dart';
import '../widgets/bogati_tekst/bogati_dokument.dart';
import 'api_client.dart';

// Narudžbe repromaterijala dobavljačima:
// /companies/{company}/purchase-orders. Mejl dobavljaču (sa PDF-om u
// prilogu) šalje server.

class StranicaNarudzbi {
  final List<Narudzba> narudzbe;
  final int stranica;
  final int zadnjaStranica;
  final int ukupno;
  final int? od;
  final int? doBroja;

  StranicaNarudzbi({
    required this.narudzbe,
    required this.stranica,
    required this.zadnjaStranica,
    required this.ukupno,
    this.od,
    this.doBroja,
  });
}

class NarudzbeService {
  final ApiClient _client = ApiClient();

  // GET /companies/{company}/purchase-orders
  // search: broj narudžbe, naziv dobavljača ili mejl (max 100 znakova).
  Future<StranicaNarudzbi> fetchNarudzbe(
    int companyId, {
    int page = 1,
    String? search,
    String? status,
    int perPage = 15,
  }) async {
    final pretraga = search?.trim() ?? '';
    final body = await _client.get(
      _lista(companyId),
      query: {
        'page': '$page',
        'per_page': '$perPage',
        'status': ?status,
        if (pretraga.isNotEmpty)
          'search': pretraga.length > 100
              ? pretraga.substring(0, 100)
              : pretraga,
      },
    );

    final meta = body['meta'] as Map<String, dynamic>? ?? const {};
    return StranicaNarudzbi(
      narudzbe: (body['data'] as List)
          .map((e) => Narudzba.fromJson(e as Map<String, dynamic>))
          .toList(),
      stranica: meta['current_page'] as int? ?? page,
      zadnjaStranica: meta['last_page'] as int? ?? page,
      ukupno: meta['total'] as int? ?? 0,
      od: meta['from'] as int?,
      doBroja: meta['to'] as int?,
    );
  }

  // GET /companies/{company}/purchase-orders/{id} — sa stavkama.
  Future<Narudzba> fetchNarudzba(int companyId, int id) async {
    final body = await _client.get('${_lista(companyId)}/$id');
    return _narudzbaIz(body);
  }

  // POST /companies/{company}/purchase-orders
  // Server snima narudžbu, pravi PDF i šalje ga mejlom na `email`.
  Future<Narudzba> posalji(
    int companyId, {
    required int supplierId,
    required String email,
    required String jezik,
    required BogatiDokument poruka,
    required List<StavkaNarudzbe> stavke,
  }) async {
    final body = await _client.post(_lista(companyId), {
      'supplier_id': supplierId,
      'email': email,
      // Poruka se piše na našem jeziku; backend je prevodi na `language`.
      'language': jezik,
      // Običan tekst (redovi odvojeni \n) za mejl i prevod; formatiranje
      // (lista redova) za PDF kad se poruka ne prevodi.
      'message': poruka.obicanTekst,
      'message_document': poruka.toJson(),
      'items': stavke.map((s) => s.toJson()).toList(),
    });
    return _narudzbaIz(body);
  }

  // POST /companies/{company}/purchase-orders/preview
  // Prevod bez snimanja i slanja. 502 kad prevod nije dostupan, 429 kad
  // ima previše pregleda (30 u minuti).
  Future<PregledPrevoda> pregled(
    int companyId, {
    int? supplierId,
    required String jezik,
    required String poruka,
    required List<StavkaNarudzbe> stavke,
  }) async {
    final body = await _client.post('${_lista(companyId)}/preview', {
      'supplier_id': ?supplierId,
      'language': jezik,
      'message': poruka,
      'items': stavke.map((s) => s.toJson()).toList(),
    });
    return PregledPrevoda.fromJson(body['data'] as Map<String, dynamic>);
  }

  // POST /companies/{company}/purchase-orders/{id}/resend
  // Ponovno slanje (npr. nakon greške). Bez email/jezik ide na sačuvani
  // mejl i jezik; novi jezik se prevodi iznova i postaje jezik narudžbe.
  Future<Narudzba> posaljiPonovo(
    int companyId,
    int id, {
    String? email,
    String? jezik,
  }) async {
    final body = await _client.post('${_lista(companyId)}/$id/resend', {
      'email': ?email,
      'language': ?jezik,
    });
    return _narudzbaIz(body);
  }

  String _lista(int companyId) => '/companies/$companyId/purchase-orders';

  Narudzba _narudzbaIz(Map<String, dynamic> body) =>
      Narudzba.fromJson(body['data'] as Map<String, dynamic>);
}
