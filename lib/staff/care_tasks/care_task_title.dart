/// Checklist ca hiện tên mốc sinh hoạt (vd. "Luyện tập xoa bóp buổi sáng") làm tên chính của việc; tên loại công việc
/// thành dòng phụ. Việc không theo mốc nào thì giữ tên loại công việc.
String careTaskTitle(Map<String, dynamic> task) =>
    task['title'] as String? ?? task['taskType'] as String? ?? 'Công việc';

/// Tên loại công việc khi khác tên chính (việc theo mốc sinh hoạt); trùng hoặc không có tên mốc thì null.
String? careTaskTypeLine(Map<String, dynamic> task) {
  final title = task['title'] as String?;
  final type = task['taskType'] as String?;
  return title == null || title == type ? null : type;
}
