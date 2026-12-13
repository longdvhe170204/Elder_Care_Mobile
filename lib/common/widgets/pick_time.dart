import 'package:flutter/material.dart';

/// Chọn giờ dùng chung cho cả app: mở sẵn ô gõ giờ và phút (bàn phím), định dạng 24 giờ,
/// chữ tiếng Việt. Người dùng vẫn đổi sang mặt đồng hồ được bằng nút ở góc dưới trái.
Future<TimeOfDay?> pickTime(BuildContext context, {required TimeOfDay initial, String? helpText}) {
  return showTimePicker(
    context: context,
    initialTime: initial,
    initialEntryMode: TimePickerEntryMode.input,
    helpText: helpText ?? 'Nhập giờ',
    hourLabelText: 'Giờ',
    minuteLabelText: 'Phút',
    cancelText: 'Hủy',
    confirmText: 'Chọn',
    errorInvalidText: 'Giờ không hợp lệ',
    builder: (context, child) =>
        MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
}
