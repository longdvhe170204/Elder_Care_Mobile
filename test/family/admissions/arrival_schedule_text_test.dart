import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/family/admissions/arrival_schedule_text.dart';

// BF-08 bước 1b: người đại diện xem lịch đến cụ thể (thứ, giờ đến, giờ về), không chỉ số buổi.
void main() {
  test('BF08_lichDen_sapTheoThuVaBoGiay', () {
    expect(
      arrivalScheduleText([
        {'dayOfWeek': 3, 'arrivalTime': '08:00:00', 'departureTime': '16:00:00'},
        {'dayOfWeek': 1, 'arrivalTime': '07:30', 'departureTime': '16:30'},
      ]),
      'Thứ Hai 07:30–16:30; Thứ Tư 08:00–16:00',
    );
  });

  test('BF08_lichDen_dongTheoNgayCuThe_hienNgay', () {
    expect(
      arrivalScheduleText([
        {'date': '2026-12-10', 'arrivalTime': '07:30', 'departureTime': '16:30'},
      ]),
      '10/12/2026 07:30–16:30',
    );
  });

  test('BF08_lichDen_rongHoacKhongCo_traChuoiRong', () {
    expect(arrivalScheduleText(null), '');
    expect(arrivalScheduleText(const []), '');
  });
}
