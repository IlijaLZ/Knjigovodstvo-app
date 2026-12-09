import '../models/predajnica.dart';
import '../models/work_order.dart';
import 'api_client.dart';

// Predajnice (proizvodnja -> magacin gotovih proizvoda):
// /companies/{company}/production-receipts

class StranicaPredajnica {
  final List<Predajnica> predajnice;
  final int stranica;
  final int zadnjaStranica;
  final int ukupno;
  final int? od;
  final int? doBroja;

  StranicaPredajnica({
    required this.predajnice,
    required this.stranica,
    required this.zadnjaStranica,
    required this.ukupno,
    this.od,
    this.doBroja,
  });
}

class PredajniceService {
  final ApiClient _client = ApiClient();

  // GET /companies/{company}/production-receipts
  // search: početak broja predajnice; status: draft | issued.
  Future<StranicaPredajnica> fetchPredajnice(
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

    return StranicaPredajnica(
      predajnice: (body['data'] as List)
          .map((e) => Predajnica.fromJson(e as Map<String, dynamic>))
          .toList(),
      stranica: meta['current_page'] as int? ?? page,
      zadnjaStranica: meta['last_page'] as int? ?? page,
      ukupno: meta['total'] as int? ?? 0,
      od: meta['from'] as int?,
      doBroja: meta['to'] as int?,
    );
  }

  // GET /companies/{company}/production-receipts/{id} — sa stavkama.
  Future<Predajnica> fetchPredajnica(int companyId, int id) async {
    final body = await _client.get(_jedna(companyId, id));
    return _iz(body);
  }

  // POST /companies/{company}/production-receipts — kreira draft.
  // Stavke su istog oblika kao kod radnog naloga (proizvod, količina i
  // ručno izmijenjene utrošene količine materijala).
  Future<Predajnica> createPredajnica(
    int companyId, {
    required String receiptNumber,
    required List<StavkaNaloga> items,
    DateTime? date,
    String? issuedBy,
    String? signedBy,
  }) async {
    final body = await _client.post(_sve(companyId), {
      if (date != null) 'date': datumZaApi(date),
      'receipt_number': receiptNumber,
      'issued_by': _prazno(issuedBy),
      'signed_by': _prazno(signedBy),
      'items': items.map((s) => s.toJson()).toList(),
    });
    return _iz(body);
  }

  // PATCH /companies/{company}/production-receipts/{id} — samo draft.
  Future<Predajnica> updatePredajnica(
    int companyId,
    int id, {
    String? receiptNumber,
    List<StavkaNaloga>? items,
    DateTime? date,
    String? issuedBy,
    String? signedBy,
  }) async {
    final body = await _client.patch(_jedna(companyId, id), {
      if (date != null) 'date': datumZaApi(date),
      'receipt_number': ?receiptNumber,
      if (issuedBy != null) 'issued_by': _prazno(issuedBy),
      if (signedBy != null) 'signed_by': _prazno(signedBy),
      if (items != null) 'items': items.map((s) => s.toJson()).toList(),
    });
    return _iz(body);
  }

  // POST /companies/{company}/production-receipts/{id}/issue
  // Skida materijal sa proizvodnje u toku i dodaje proizvode u magacin
  // gotovih proizvoda; 422 (errors.stock) ako nema dovoljno materijala.
  Future<Predajnica> issuePredajnica(int companyId, int id) async {
    final body = await _client.post('${_jedna(companyId, id)}/issue');
    return _iz(body);
  }

  // DELETE — meko brisanje, samo draft.
  Future<void> deletePredajnica(int companyId, int id) =>
      _client.delete(_jedna(companyId, id));

  // POST /companies/{company}/production-receipts/{id}/restore
  Future<Predajnica> restorePredajnica(int companyId, int id) async {
    final body = await _client.post('${_jedna(companyId, id)}/restore');
    return _iz(body);
  }

  String _sve(int companyId) => '/companies/$companyId/production-receipts';

  String _jedna(int companyId, int id) => '${_sve(companyId)}/$id';

  String? _prazno(String? tekst) {
    final t = tekst?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  Predajnica _iz(Map<String, dynamic> body) =>
      Predajnica.fromJson(body['data'] as Map<String, dynamic>);
}
