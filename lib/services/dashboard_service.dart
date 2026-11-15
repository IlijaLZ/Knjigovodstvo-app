import '../models/dashboard.dart';
import 'api_client.dart';

class DashboardService {
  final ApiClient _client = ApiClient();

  // GET /companies/{company}/dashboard — sve što početna prikazuje u jednom
  // zahtjevu (skladišta, radni nalozi, kalkulacije, partneri, niske zalihe).
  Future<PregledPocetne> fetchDashboard(int companyId) async {
    final body = await _client.get('/companies/$companyId/dashboard');
    return PregledPocetne.fromJson(body['data'] as Map<String, dynamic>);
  }
}
