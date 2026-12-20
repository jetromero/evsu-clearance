import 'package:evsu_clearance/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:evsu_clearance/core/widgets/design_widgets.dart';
import 'package:evsu_clearance/core/widgets/app_date_picker_field.dart';
import 'package:evsu_clearance/student/presentation/request_timeline.dart';
import 'package:evsu_clearance/student/domain/student_clearance.dart';

void main() {
  setUp(() => GoogleFonts.config.allowRuntimeFetching = false);
  testWidgets('Student attention box shows academic details and next steps', (tester) async {
    final data = <String, dynamic>{
      'request_id': 'r', 'reference_code': 'EVSU-123', 'status': 'submitted',
      'program': 'IT', 'academic_term': 'Term A', 'steps': [], 'history': [],
      'open_deficiencies': [
        {'type': 'inc', 'type_name': 'INC', 'subject_code': 'IT101',
          'subject_title': 'Programming', 'term_received': 'First semester 2025',
          'deadline': '2026-12-10', 'remarks': 'Submit your project.'},
      ],
    };
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: Scaffold(body: SingleChildScrollView(child: RequestTimeline(request: StudentRequest(data))))));
    expect(find.text('Needs attention'), findsOneWidget);
    expect(find.byType(SummaryCard), findsOneWidget);
    expect(find.text('IT101 · Programming'), findsOneWidget);
    expect(find.text('Term received: First semester 2025'), findsOneWidget);
    expect(find.text('Deadline: Dec 10, 2026'), findsOneWidget);
    expect(find.text('Remarks: Submit your project.'), findsOneWidget);
    expect(find.textContaining('Contact the office'), findsOneWidget);
    data['open_deficiencies'] = [];
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: Scaffold(body: SingleChildScrollView(child: RequestTimeline(request: StudentRequest(data))))));
    expect(find.text('Needs attention'), findsNothing);
  });
  testWidgets('Optional deadline does not require a date; birthdate still does', (tester) async {
    final key = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: Scaffold(body: Form(key: key, child:
      AppDatePickerField(label: 'Deadline (optional)', required: false, value: null, lastDate: DateTime(2200), onChanged: (_) {})))));
    expect(key.currentState!.validate(), isTrue);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: Scaffold(body: Form(key: key, child:
      AppDatePickerField(value: null, onChanged: (_) {})))));
    expect(key.currentState!.validate(), isFalse);
  });
}
