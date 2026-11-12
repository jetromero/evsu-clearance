import '../data/request_list_repository.dart';

/// Confirm's existing RPC calls the time it reached the Registrar `ready_at`.
DateTime? registrarActionableAt(RequestListRow row) => DateTime.tryParse(
  '${row.data['became_actionable_at'] ?? (row.data['status'] == 'submitted' ? row.data['submitted_at'] : row.data['ready_at']) ?? ''}',
);

int compareRegistrarQueueRows(RequestListRow a, RequestListRow b) {
  final date = (registrarActionableAt(a) ?? DateTime.utc(9999)).compareTo(
    registrarActionableAt(b) ?? DateTime.utc(9999),
  );
  return date != 0
      ? date
      : '${a.data['id'] ?? ''}'.compareTo('${b.data['id'] ?? ''}');
}

String registrarWaitingLabel(DateTime? actionableAt, DateTime now) {
  if (actionableAt == null) return 'Time unavailable';
  final elapsed = now.difference(actionableAt);
  if (elapsed.inDays > 0) {
    return '${elapsed.inDays} ${elapsed.inDays == 1 ? 'day' : 'days'}';
  }
  if (elapsed.inHours > 0) {
    return '${elapsed.inHours} ${elapsed.inHours == 1 ? 'hour' : 'hours'}';
  }
  return 'Today';
}

bool registrarQueueOverdue(DateTime? actionableAt, DateTime now) {
  if (actionableAt == null) return false;
  final start = actionableAt.toLocal();
  final end = now.toLocal();
  // Compare calendar dates, including weekends, rather than 120 elapsed hours.
  return DateTime.utc(
        end.year,
        end.month,
        end.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays >=
      5;
}
