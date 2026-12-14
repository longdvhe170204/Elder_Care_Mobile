import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/staff/alerts/overdue_task_close.dart';

// BF-06: đóng cảnh báo việc quá hạn kèm xử lý việc, như bản web. Chỉ việc "đã thực hiện" ghi nhanh được; quyền ghi do máy
// chủ quyết (allowedCommands); không thực hiện cần loại lý do; kết quả xử lý bắt buộc.

void main() {
  final reasons = [
    {'id': 3, 'name': 'Người cao tuổi từ chối', 'status': 'ACTIVE'},
    {'id': 4, 'name': 'Loại cũ', 'status': 'INACTIVE'},
  ];
  Map<String, dynamic> task(String type, List<String> commands) => {
    'content': 'Tập vận động nhẹ',
    'resultType': type,
    'allowedCommands': commands,
  };

  test('viecDaThucHien_cuQuyen_ghiNhanhVaKhongThucHienDuoc_chiLoaiLyDoConHieuLuc', () {
    final o = OverdueTaskOptions(task: task('PERFORMED', ['record', 'notPerform']), reasons: reasons);
    expect(o.canRecordHere, isTrue);
    expect(o.canSkipHere, isTrue);
    expect(o.needsRecordElsewhere, isFalse);
    expect(o.reasons, hasLength(1));
    expect(o.title, 'Tập vận động nhẹ');
  });

  test('viecCanDo_khongGhiNhanh_danSangChecklist', () {
    final o = OverdueTaskOptions(task: task('MEASURED_VALUE', ['record', 'notPerform']), reasons: reasons);
    expect(o.canRecordHere, isFalse);
    expect(o.needsRecordElsewhere, isTrue);
    expect(o.hasChoice, isTrue);
  });

  test('khongCoQuyenGhi_khongCoGiDeChon', () {
    final o = OverdueTaskOptions(task: task('PERFORMED', const []), reasons: reasons);
    expect(o.hasChoice, isFalse);
  });

  test('kiemTraTruocKhiLuu', () {
    expect(choiceError(choice: TaskChoice.keep, reasonTypeId: null, text: '  '), 'Nhập kết quả xử lý');
    expect(choiceError(choice: TaskChoice.skip, reasonTypeId: null, text: 'Cụ từ chối'), isNotNull);
    expect(choiceError(choice: TaskChoice.skip, reasonTypeId: 3, text: 'Cụ từ chối'), isNull);
    expect(choiceError(choice: TaskChoice.done, reasonTypeId: null, text: 'Đã làm'), isNull);
  });

  test('noiDungGui_hoanThanhMuonMangLyDo_khongThucHienMangLoaiLyDo', () {
    expect(recordBody('  Đã tập xong '), {'note': 'Đã tập xong', 'reason': 'Đã tập xong'});
    expect(notPerformBody(3, ' Cụ từ chối '), {'reasonTypeId': 3, 'note': 'Cụ từ chối'});
    expect(notPerformBody(3, ''), {'reasonTypeId': 3});
  });
}
