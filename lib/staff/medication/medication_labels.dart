import '../../common/format/date_time.dart';
import '../../common/widgets/status_pill.dart';

/// Trạng thái liều (api-006 `DoseStatus`) → chữ và tông theo DESIGN.md 3.5, cùng chữ với web.
(String, StatusTone) doseStatusLabel(String? status) => switch (status) {
  'UPCOMING' || 'SCHEDULED' => ('Chưa đến giờ', StatusTone.neutral),
  'DUE' => ('Đến giờ', StatusTone.attention),
  'LATE' => ('Trễ', StatusTone.urgent),
  'MISSED' => ('Bỏ lỡ', StatusTone.urgent),
  'ADMINISTERED' => ('Đã dùng', StatusTone.settled),
  'REFUSED' => ('Từ chối', StatusTone.neutral),
  'NOT_ADMINISTERED' => ('Không thực hiện', StatusTone.neutral),
  'SUSPENDED' => ('Tạm dừng', StatusTone.neutral),
  'LEAVE_MEDICATION' => ('Mang theo', StatusTone.neutral),
  'CANCELLED' => ('Đã hủy', StatusTone.neutral),
  _ => (status ?? '', StatusTone.neutral),
};

/// Kết quả ngoại tuyến (`resultType`) → chữ.
String resultTypeLabel(String type) => switch (type) {
  'ADMINISTERED' => 'Đã dùng',
  'REFUSED' => 'Từ chối',
  'NOT_ADMINISTERED' => 'Không thực hiện',
  'POSTPONED' => 'Hoãn',
  'HELD' => 'Tạm giữ 1 liều',
  _ => type,
};

/// Chỉ số đo trước khi dùng (BR-M07-26): mã danh mục chỉ số → (nhãn, đơn vị). Huyết áp nhập huyết áp tâm thu.
const measurementLabels = <String, (String, String)>{
  'BLOOD_PRESSURE': ('Huyết áp tâm thu', 'mmHg'),
  'HEART_RATE': ('Mạch', 'nhịp/phút'),
  'BLOOD_GLUCOSE': ('Đường huyết', 'mmol/L'),
  'BODY_TEMPERATURE': ('Nhiệt độ', '°C'),
  'SPO2': ('SpO2', '%'),
};

/// Q-512: ngưỡng chỉ số của đơn (`measurementConditions`) hiện cạnh ô nhập, như web: "Ngưỡng của đơn: Nhiệt độ từ
/// 38,5 °C. Ngoài ngưỡng: …". Đơn không ghi ngưỡng cho chỉ số đó thì null.
String? thresholdNote(String code, List<dynamic>? conditions) {
  final c = (conditions ?? const []).whereType<Map<dynamic, dynamic>>().where((x) => x['metric'] == code).firstOrNull;
  if (c == null || (c['minValue'] == null && c['maxValue'] == null)) return null;
  final label = measurementLabels[code]?.$1 ?? code;
  final unit = measurementLabels[code]?.$2;
  String fmt(Object v) => [v.toString().replaceAll('.', ','), ?unit].join(' ');
  final min = c['minValue'] as Object?;
  final max = c['maxValue'] as Object?;
  final range = min != null && max != null
      ? '$label ${fmt(min)} – ${fmt(max)}'
      : min != null
      ? '$label từ ${fmt(min)}'
      : '$label đến ${fmt(max!)}';
  final hold = c['holdInstruction'] == null ? '' : '. Ngoài ngưỡng: ${c['holdInstruction']}';
  return 'Ngưỡng của đơn: $range$hold';
}

/// Mã chỉ số phải đo trước khi dùng của một liều đã ghép (đơn yêu cầu).
List<String> requiredMeasurementCodes(Map<String, dynamic> item) =>
    ((item['prescription'] as Map)['requiredMeasurements'] as List? ?? const []).cast<String>();

/// Liều ghi được trên app: Đến giờ, Trễ (DESIGN.md `dose-card`: Tạm dừng, Mang theo chỉ có chữ, không nút).
bool doseRecordable(String? status) => status == 'DUE' || status == 'LATE';

/// Liều nguồn gia đình gửi mà chưa có lô Được sử dụng còn hạn (FR-044, Q-393): backend chặn Đã dùng, Từ chối, nên báo
/// trước và không cho Nhận thuốc. Thiếu trường `usableBatches` (bản lưu trên máy cũ) thì không kết luận.
bool lacksFamilyLot(Map<dynamic, dynamic> dose) =>
    dose['medicationSource'] == 'FAMILY_SENT' &&
    dose['usableBatches'] is List &&
    (dose['usableBatches'] as List).isEmpty;

const noFamilyLotText =
    'Chưa có thuốc gia đình gửi dùng được cho liều này. Tiếp nhận lô ở mục Thuốc gia đình gửi rồi mới cho dùng.';

/// Gửi ISO-8601 có `+07:00` (mobile/README.md luật 4).
String vnIso(DateTime value) {
  final vn = value.toUtc().add(const Duration(hours: 7));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${vn.year}-${two(vn.month)}-${two(vn.day)}T${two(vn.hour)}:${two(vn.minute)}:00+07:00';
}

/// Đọc "dd/MM/yyyy HH:mm" giờ Việt Nam; sai dạng thì null.
DateTime? parseVnDateTime(String text) {
  final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4}) (\d{2}):(\d{2})$').firstMatch(text.trim());
  return m == null ? null : DateTime.tryParse('${m[3]}-${m[2]}-${m[1]}T${m[4]}:${m[5]}:00+07:00');
}

/// "Paracetamol 500 mg, 1 viên, đường uống".
String doseLine(Map<String, dynamic> item) {
  final medication = item['medication'] as Map;
  final prescription = item['prescription'] as Map;
  final name = [medication['name'], medication['concentration']].whereType<String>().join(' ');
  final dosage = prescription['dosage'];
  final amount = dosage == null ? null : '${_number(dosage as num)} ${medication['usageUnit'] ?? ''}'.trim();
  return [name, amount, prescription['route']].whereType<String>().where((s) => s.isNotEmpty).join(', ');
}

String _number(num value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();

/// Dòng người nhận thuốc của liều (Q-463): "Đã nhận: Bạn · 07:52" hoặc tên người khác; chưa nhận thì `null`.
String? receiptLabel(Map<dynamic, dynamic> dose, int accountId) {
  final by = dose['receivedBy'];
  if (by == null) return null;
  final who = (by as num).toInt() == accountId ? 'Bạn' : (dose['receivedByName'] as String? ?? 'tài khoản mã $by');
  final at = dose['receivedAt'] as String?;
  return 'Đã nhận: $who${at == null ? '' : ' · ${formatTime(DateTime.parse(at))}'}';
}

/// Liều chính mình đã Nhận thuốc (Q-463).
bool receivedBy(Map<dynamic, dynamic> dose, int accountId) =>
    dose['receivedBy'] != null && (dose['receivedBy'] as num).toInt() == accountId;
