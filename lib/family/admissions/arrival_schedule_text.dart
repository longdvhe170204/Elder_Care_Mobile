const _weekdayNames = {1: 'Thứ Hai', 2: 'Thứ Ba', 3: 'Thứ Tư', 4: 'Thứ Năm', 5: 'Thứ Sáu', 6: 'Thứ Bảy', 7: 'Chủ nhật'};

// Giờ backend trả dạng HH:mm hoặc HH:mm:ss; hiện HH:mm
String _hm(Object? time) {
  final s = time is String ? time : '';
  return s.length >= 5 ? s.substring(0, 5) : s;
}

/// Lịch đến bán trú để người đại diện đọc: "Thứ Hai 07:30–16:30; Thứ Tư 07:30–16:30". Dòng theo thứ sắp theo thứ trong
/// tuần; dòng theo ngày cụ thể (`date`) hiện ngày dd/MM/yyyy. Không có dòng nào thì trả chuỗi rỗng.
String arrivalScheduleText(Object? lines) {
  if (lines is! List || lines.isEmpty) return '';
  final rows = lines.whereType<Map<String, dynamic>>().toList()
    ..sort((a, b) {
      final x = (a['dayOfWeek'] as int?) ?? 8;
      final y = (b['dayOfWeek'] as int?) ?? 8;
      return x != y ? x.compareTo(y) : '${a['date']}'.compareTo('${b['date']}');
    });
  return rows
      .map((r) {
        final day = r['dayOfWeek'] as int?;
        final label = day != null ? (_weekdayNames[day] ?? 'Thứ $day') : _date(r['date']);
        return '$label ${_hm(r['arrivalTime'])}–${_hm(r['departureTime'])}';
      })
      .join('; ');
}

String _date(Object? iso) {
  final d = iso is String ? DateTime.tryParse(iso) : null;
  if (d == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}
