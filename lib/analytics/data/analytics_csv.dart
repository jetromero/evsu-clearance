import '../../core/utils/csv_export.dart';
import 'analytics_repository.dart';

/// A single rectangular file contains all three dashboard breakdowns.
String analyticsCsv(AnalyticsRow term, AnalyticsData data) => encodeCsv([
  [
    'Academic term',
    'Breakdown',
    'Program',
    'Program name',
    'Shiftees',
    'Transferees',
    'Reason',
    'Destination code',
    'Destination course',
    'Destination department',
    'Request count',
  ],
  [
    term['term_name'],
    'Term totals',
    '',
    '',
    term['shiftees'],
    term['transferees'],
    '',
    '',
    '',
    '',
    '',
  ],
  for (final row in data.programs)
    [
      term['term_name'],
      'Program',
      row['program_code'],
      row['program_name'],
      row['shiftees'],
      row['transferees'],
      '',
      '',
      '',
      '',
      '',
    ],
  for (final row in data.reasons)
    [
      term['term_name'],
      'Reason',
      '',
      '',
      '',
      '',
      row['reason_label'],
      '',
      '',
      '',
      row['request_count'],
    ],
  for (final row in data.destinations)
    [
      term['term_name'],
      'Destination',
      row['source_code'],
      row['source_name'],
      '',
      '',
      '',
      row['destination_code'],
      row['destination_name'],
      row['destination_department'],
      row['request_count'],
    ],
]);
