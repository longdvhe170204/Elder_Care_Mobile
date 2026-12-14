import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/care_tasks/care_result_form.dart';

void main() {
  // api-005 2026-12-12: chỉ số nhiều thành phần nhập từng thành phần, gửi jsonValue
  testWidgets('FR_034_huyetApNhapTungThanhPhanVaGuiJsonValue', (tester) async {
    Map<String, dynamic>? sent;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CareResultForm(
              task: const {'resultType': 'MEASURED_VALUE', 'vitalSignType': 'BLOOD_PRESSURE'},
              vitalSigns: const [
                {
                  'code': 'BLOOD_PRESSURE',
                  'unit': 'mmHg',
                  'components': [
                    {'code': 'SYSTOLIC', 'name': 'Tâm thu'},
                    {'code': 'DIASTOLIC', 'name': 'Tâm trương'},
                  ],
                },
              ],
              newKey: () => 'k',
              onRecord: (body, key) async => sent = body,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Giá trị đo'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('careResult.SYSTOLIC')), '120');
    await tester.ensureVisible(find.text('Lưu kết quả'));
    await tester.tap(find.text('Lưu kết quả'));
    await tester.pump();
    expect(sent, isNull);

    await tester.enterText(find.byKey(const ValueKey('careResult.DIASTOLIC')), '80');
    await tester.ensureVisible(find.text('Lưu kết quả'));
    await tester.tap(find.text('Lưu kết quả'));
    await tester.pumpAndSettle();
    expect(sent, {
      'jsonValue': {'SYSTOLIC': 120, 'DIASTOLIC': 80},
    });
  });
}
