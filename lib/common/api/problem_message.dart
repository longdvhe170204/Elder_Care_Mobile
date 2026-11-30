import 'api_client.dart';

/// Câu báo lỗi cho phần nhân viên, người thân: nội dung backend trả (`detail`, tiếng Việt) như web (`problemOf`);
/// mất mạng thì nói rõ. Phần người cao tuổi dùng câu ngắn riêng (DESIGN.md 15.6).
String backendMessage(Object error) {
  if (error is ApiUnreachable) return 'Không kết nối được máy chủ. Kiểm tra mạng rồi thử lại.';
  if (error is ApiProblem) {
    // Điều kiện chưa thỏa: nói rõ điều kiện nào (ví dụ "Cần ít nhất một diễn biến đánh giá và một diễn biến xử lý")
    final unmet = error.properties['unmetConditions'];
    if (unmet is List && unmet.isNotEmpty) {
      final texts = [
        for (final c in unmet.whereType<Map<String, dynamic>>())
          if ('${c['description'] ?? ''}'.isNotEmpty) '${c['description']}',
      ];
      if (texts.isNotEmpty) return texts.join('. ');
    }
    if (error.detail != null) return error.detail!;
  }
  return 'Chưa thực hiện được. Thử lại sau.';
}
