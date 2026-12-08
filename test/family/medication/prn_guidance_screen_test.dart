import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/common/api/api_client.dart';
import 'package:mobile/family/medication/prn_guidance_screen.dart';

void main() {
  testWidgets('Q504_bao_chua_dung_can_ghi_diem_sai_va_gui_y_kien', (tester) async {
    Map<String, dynamic>? sent;
    String? path;
    var decided = false;
    final api = ApiClient(
      baseUrl: 'http://localhost',
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          path = request.url.path;
          decided = true;
          return http.Response('', 201);
        }
        return http.Response(
          jsonEncode([
            {
              'prescriptionId': 31,
              'medicationName': 'Paracetamol 500mg',
              'dosage': 1,
              'dosageUnit': 'viên',
              'indication': 'Sốt từ 38.5',
              'minIntervalMinutes': 240,
              'maxDosesPer24h': 3,
              'guidedBy': 'Con gái',
              if (decided) 'decision': 'DISPUTE',
              if (decided) 'decisionNote': 'Chỉ uống nửa viên',
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PrnGuidanceScreen(api: api, residentId: 7))));
    await tester.pumpAndSettle();
    expect(find.text('Paracetamol 500mg'), findsOneWidget);
    expect(find.textContaining('cách ít nhất 4 giờ, tối đa 3 lần'), findsOneWidget);

    await tester.tap(find.text('Chưa đúng'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Gửi báo sai')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Chỉ uống nửa viên');
    await tester.pump();
    await tester.tap(find.text('Gửi báo sai'));
    await tester.pumpAndSettle();
    expect(path, '/api/v1/family-portal/residents/7/prn-guidance/31/decision');
    expect(sent, {'agree': false, 'note': 'Chỉ uống nửa viên'});
    expect(find.text('Bạn đã báo chưa đúng: Chỉ uống nửa viên'), findsOneWidget);
  });
}
