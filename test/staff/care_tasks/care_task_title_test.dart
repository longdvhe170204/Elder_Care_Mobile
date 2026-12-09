import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/staff/care_tasks/care_task_title.dart';

void main() {
  test('tên mốc làm tên chính, loại công việc là dòng phụ', () {
    final routine = <String, dynamic>{'taskType': 'Xoa bóp, tập nhẹ', 'title': 'Luyện tập xoa bóp buổi sáng'};
    expect(careTaskTitle(routine), 'Luyện tập xoa bóp buổi sáng');
    expect(careTaskTypeLine(routine), 'Xoa bóp, tập nhẹ');

    final plain = <String, dynamic>{'taskType': 'Hỗ trợ ăn', 'title': null};
    expect(careTaskTitle(plain), 'Hỗ trợ ăn');
    expect(careTaskTypeLine(plain), isNull);

    final same = <String, dynamic>{'taskType': 'Tắm', 'title': 'Tắm'};
    expect(careTaskTypeLine(same), isNull);
  });
}
