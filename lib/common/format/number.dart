/// Số từ API hiển thị không kèm ".0" (1.0 -> 1), phần lẻ dùng dấu phẩy.
String formatNumber(num value) =>
    value == value.roundToDouble() ? value.toInt().toString() : value.toString().replaceAll('.', ',');
