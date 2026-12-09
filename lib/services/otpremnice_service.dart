import '../models/otpremnica.dart';
import '../models/work_order.dart';
import 'api_client.dart';

// Otpremnice (magacin gotovih proizvoda -> kupac):
// /companies/{company}/delivery-notes

class StranicaOtpremnica {
  final List<Otpremnica> otpremnice;
  final int stranica;
  final int zadnjaStranica;
  final int ukupno;
  final int? od;
  final int? doBroja;

  StranicaOtpremnica({
    required this.otpremnice,
    required this.stranica,
    required this.zadnjaStranica,
    required this.ukupno,
    this.od,
    this.doBroja,
  });
}

class OtpremniceService {
  final ApiClient _client = ApiClient();

  // GET /companies/{company}/delivery-notes
  // search: naziv kupca ili početak broja otpremnice; status: draft | issued.
  Future<StranicaOtpremnica> fetchOtpremnice(
    int companyId, {
    int page = 1,
    String? search,
    String? status,
    String? trashed,
    String sort = 'date',
    String direction = 'desc',
    int? perPage,
  }) async {
    final pretraga = search?.trim() ?? '';

    final body = await _client.get(
      _sve(companyId),
      query: {
        'page': '$page',
        if (perPage != null) 'per_page': '$perPage',
        'sort': sort,
        'direction': direction,
        if (pretraga.isNotEmpty) 'search': pretraga,
        'status': ?status,
        'trashed': ?trashed,
      },
    );

    final meta = body['meta'] as Map<String, dynamic>? ?? const {};

    return StranicaOtpremnica(
      otpremnice: (body['data'] as List)
          .map((e) => Otpremnica.fromJson(e as Map<String, dynamic>))
          .toList(),
      stranica: meta['current_page'] as int? ?? page,
      zadnjaStranica: meta['last_page'] as int? ?? page,
      ukupno: meta['total'] as int? ?? 0,
      od: meta['from'] as int?,
      doBroja: meta['to'] as int?,
    );
  }

  // GET /companies/{company}/delivery-notes/{id} — sa stavkama.
  Future<Otpremnica> fetchOtpremnica(int companyId, int id) async {
    final body = await _client.get(_jedna(companyId, id));
    return _iz(body);
  }

  // POST /companies/{company}/delivery-notes — kreira draft.
  Future<Otpremnica> createOtpremnica(
    int companyId, {
    required int customerId,
    required String deliveryNumber,
    required List<StavkaOtpremniceZaApi> items,
    DateTime? date,
    String? issuedBy,
    String? signedBy,
  }) async {
    final body = await _client.post(_sve(companyId), {
      'customer_id': customerId,
      if (date != null) 'date': datumZaApi(date),
      'delivery_number': deliveryNumber,
      'issued_by': _prazno(issuedBy),
      'signed_by': _prazno(signedBy),
      'items': items.map((s) => s.toJson()).toList(),
    });
    return _iz(body);
  }

  // PATCH /companies/{company}/delivery-notes/{id} — samo draft.
  Future<Otpremnica> updateOtpremnica(
    int companyId,
    int id, {
    int? customerId,
    String? deliveryNumber,
    List<StavkaOtpremniceZaApi>? items,
    DateTime? date,
    String? issuedBy,
    String? signedBy,
  }) async {
    final body = await _client.patch(_jedna(companyId, id), {
      'customer_id': ?customerId,
      if (date != null) 'date': datumZaApi(date),
      'delivery_number': ?deliveryNumber,
      if (issuedBy != null) 'issued_by': _prazno(issuedBy),
      if (signedBy != null) 'signed_by': _prazno(signedBy),
      if (items != null) 'items': items.map((s) => s.toJson()).toList(),
    });
    return _iz(body);
  }

  // POST /companies/{company}/delivery-notes/{id}/issue
  // Skida proizvode sa magacina gotovih proizvoda; 422 (errors.stock) ako
  // nema dovoljno na stanju.
  Future<Otpremnica> issueOtpremnica(int companyId, int id) async {
    final body = await _client.post('${_jedna(companyId, id)}/issue');
    return _iz(body);
  }

  // DELETE — meko brisanje, samo draft.
  Future<void> deleteOtpremnica(int companyId, int id) =>
      _client.delete(_jedna(companyId, id));

  // POST /companies/{company}/delivery-notes/{id}/restore
  Future<Otpremnica> restoreOtpremnica(int companyId, int id) async {
    final body = await _client.post('${_jedna(companyId, id)}/restore');
    return _iz(body);
  }

  String _sve(int companyId) => '/companies/$companyId/delivery-notes';

  String _jedna(int companyId, int id) => '${_sve(companyId)}/$id';

  String? _prazno(String? tekst) {
    final t = tekst?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  Otpremnica _iz(Map<String, dynamic> body) =>
      Otpremnica.fromJson(body['data'] as Map<String, dynamic>);
}
