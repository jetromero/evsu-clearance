import 'package:evsu_clearance/student/data/student_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'New reference accepts separators and case while retaining old references',
    () {
      expect(normalizeReference(' evsuabcdefghjklm '), 'EVSU-ABCD-EFGH-JKLM');
      expect(normalizeReference('evsu-abcd-efgh-jklm'), 'EVSU-ABCD-EFGH-JKLM');
      expect(normalizeReference('EVSU-7K3M9Q2X'), 'EVSU-7K3M9Q2X');
    },
  );
}
