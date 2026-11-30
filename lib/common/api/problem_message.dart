import 'api_client.dart';

/// Câu báo lỗi cho phần nhân viên, người thân: nội dung backend trả (`detail`, tiếng Việt) như web (`problemOf`);
/// mất mạng thì nói rõ. Lệnh bị chặn vì điều kiện chưa thỏa thì nêu từng điều kiện (`unmetConditions`, như
/// `ProblemAlert` của web). Phần người cao tuổi dùng câu ngắn riêng (DESIGN.md 15.6).
String backendMessage(Object error) {
  if (error is ApiUnreachable) return 'Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.';
  if (error is ApiProblem) {
    final conditions = ((error.properties['unmetConditions'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((c) => c['description'])
        .whereType<String>()
        .where((d) => d.isNotEmpty && d != error.detail)
        .toList();
    if (conditions.isNotEmpty) return conditions.join('\n');
    if (error.detail != null) return error.detail!;
  }
  return 'Chưa thực hiện được. Thử lại sau.';
}
