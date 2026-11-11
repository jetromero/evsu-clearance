import 'package:evsu_clearance/analytics/data/analytics_repository.dart';

class RequestTerms implements AnalyticsRepository {
  @override
  Future<List<AnalyticsRow>> terms() async => [
    {'academic_term_id': 'term', 'term_name': 'Test Term'},
    {'academic_term_id': 'old', 'term_name': 'Old Term'},
  ];
  @override
  Future<AnalyticsData> load(String id) async =>
      const AnalyticsData(programs: [], reasons: [], destinations: []);
}
