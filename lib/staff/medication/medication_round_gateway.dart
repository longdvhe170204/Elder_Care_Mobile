import '../../common/api/api_client.dart';
import 'medication_labels.dart';

/// Các lệnh ghi kết quả liều của api-006 (`/medication-doses/{doseKey}/administer|refuse|skip|postpone|hold`). Hoãn có
/// chủ đích (BR-M07-26) không đổi trạng thái liều; Tạm giữ 1 liều (BF-07 bước 4) chuyển riêng liều đó sang Tạm dừng khi
/// chỉ số bất thường. Hai lệnh này chỉ ghi được khi có mạng (bản ghi ngoại tuyến của backend không nhận hai loại này).
enum DoseOutcome {
  administered('administer', 'ADMINISTERED', 'Đã dùng'),
  refused('refuse', 'REFUSED', 'Từ chối'),
  notAdministered('skip', 'NOT_ADMINISTERED', 'Không thực hiện'),
  postponed('postpone', 'POSTPONED', 'Hoãn'),
  held('hold', 'HELD', 'Tạm giữ 1 liều');

  /// Ghi được khi chưa Nhận thuốc (BF-07 bước 4: Hoãn, Tạm giữ 1 liều, Không thực hiện không cần cầm thuốc).
  bool get needsReceipt => this == administered || this == refused;

  /// Chỉ ghi khi có mạng, không đưa vào hàng đợi.
  bool get onlineOnly => this == postponed || this == held;

  const DoseOutcome(this.command, this.resultType, this.label);

  /// Đoạn cuối đường dẫn lệnh trực tuyến.
  final String command;

  /// `resultType` của bản ghi ngoại tuyến `M07.DOSE_RESULT` (backend `DoseResultOfflineContent`).
  final String resultType;
  final String label;
}

/// Các operation app nhân viên dùng cho vòng phát thuốc (api-006 tag `dose`, api-001 `GET /residents/{id}`).
abstract interface class MedicationRoundGateway {
  Future<List<Map<String, dynamic>>> rounds();

  /// Một liều theo `doseKey` kèm kết quả đã ghi (api-006 `GET /medication-doses/{doseKey}`).
  Future<Map<String, dynamic>> dose(String doseKey);
  Future<Map<String, dynamic>> prescription(int id);
  Future<Map<String, dynamic>> medication(int id);
  Future<Map<String, dynamic>> resident(int id);
  Future<void> record(String doseKey, DoseOutcome outcome, Map<String, dynamic> body, String key);

  /// Nhận thuốc của liều trước khi cho uống (Q-463, BR-M07-26).
  Future<void> receive(String doseKey, String key);

  /// Trả lại thuốc đã nhận, bắt buộc lý do (Q-463).
  Future<void> returnDose(String doseKey, String reason, String key);

  /// Ghi "đã dùng muộn" cho liều Bỏ lỡ bằng bản đính chính của api-000 (Q-327, BR-M07-26).
  Future<void> correctLate(int resultId, DateTime administeredAt, String reason, String key);
  Future<List<Map<String, dynamic>>> pendingReviews();
  Future<void> reviewResult(int id, String result, String? note, String key);

  /// Thuốc dùng khi cần (api-006 tag `prn`; BR-M07-04, FR-024, FR-025, Q-512): đơn khi cần Hiệu lực của viện, lịch sử
  /// dùng của một đơn, Bác sĩ để chọn người đã đồng ý, ghi lần dùng và hiệu quả. Lệnh trực tuyến.
  Future<List<Map<String, dynamic>>> prnOrders();
  Future<Map<String, dynamic>> prnHistory(int prescriptionId);
  Future<List<Map<String, dynamic>>> prnDoctors();
  Future<void> recordPrn(int prescriptionId, Map<String, dynamic> body, String key);
  Future<void> recordPrnEffect(int prescriptionId, int prnId, String effectiveness, String key);
}

class ApiMedicationRoundGateway implements MedicationRoundGateway {
  ApiMedicationRoundGateway(this.api);
  final ApiClient api;

  static List<Map<String, dynamic>> _maps(List<dynamic> list) =>
      list.map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Future<Map<String, dynamic>> _object(String path) async {
    final data = await api.get(path);
    if (data == null) throw FormatException('Thiếu dữ liệu: $path');
    return data;
  }

  @override
  Future<List<Map<String, dynamic>>> rounds() async {
    const path = '/medication-doses/rounds';
    // /me/shifts mặc định tính từ hôm nay theo giờ máy chủ, gồm cả ca đêm đang diễn ra.
    Map<String, dynamic>? shift;
    try {
      final shifts = _maps(await api.getList('/me/shifts'));
      shift = shifts.where((s) => s['status'] == 'IN_PROGRESS').firstOrNull;
    } on ApiProblem catch (e) {
      if (e.status != 403 && e.status != 404) rethrow;
    }
    if (shift == null) return _maps(await api.getList(path));

    final start = DateTime.parse(shift['startsAt'] as String).toUtc();
    final end = DateTime.parse(shift['endsAt'] as String).toUtc();
    var from = start;
    final previous = <String>{};
    try {
      final checklist = await api.get('/checklist?shiftId=${shift['id']}');
      for (final item in _maps(checklist?['medicationDoses'] as List? ?? const [])) {
        if (item['previousShift'] != true || !const {'LATE', 'MISSED'}.contains(item['status'])) continue;
        final planned = DateTime.parse(item['plannedAt'] as String);
        previous.add(item['doseKey'] as String);
        if (planned.isBefore(from)) from = planned.toUtc();
      }
    } on ApiProblem catch (e) {
      // Quyền xem checklist độc lập với quyền xem vòng thuốc.
      if (e.status != 403 && e.status != 404) rethrow;
    }

    final query = Uri(queryParameters: {'from': from.toIso8601String(), 'to': end.toIso8601String()}).query;
    final rows = _maps(await api.getList('$path?$query'));
    final result = <Map<String, dynamic>>[];
    for (final dose in rows) {
      final at = DateTime.parse(dose['scheduledTime'] as String);
      final status = dose['currentStatus'] ?? dose['status'];
      final earlier = at.isBefore(start);
      if (!at.isBefore(end) || at.isBefore(from)) continue;
      if (earlier && (!previous.contains(dose['doseKey']) || !const {'LATE', 'MISSED'}.contains(status))) continue;
      result.add({...dose, 'previousShift': earlier, 'status': status});
    }
    return result;
  }

  @override
  Future<Map<String, dynamic>> dose(String doseKey) async {
    final dose = await _object('/medication-doses/$doseKey');
    return {...dose, 'status': dose['currentStatus'] ?? dose['status']};
  }

  @override
  Future<Map<String, dynamic>> prescription(int id) => _object('/prescriptions/$id');

  @override
  Future<Map<String, dynamic>> medication(int id) => _object('/medications/$id');

  @override
  Future<Map<String, dynamic>> resident(int id) => _object('/residents/$id');

  @override
  Future<void> record(String doseKey, DoseOutcome outcome, Map<String, dynamic> body, String key) async {
    await api.post('/medication-doses/$doseKey/${outcome.command}', body, headers: {'Idempotency-Key': key});
  }

  @override
  Future<void> receive(String doseKey, String key) async {
    await api.post('/medication-doses/$doseKey/receive', const {}, headers: {'Idempotency-Key': key});
  }

  @override
  Future<void> returnDose(String doseKey, String reason, String key) async {
    await api.post('/medication-doses/$doseKey/return', {'reason': reason}, headers: {'Idempotency-Key': key});
  }

  @override
  Future<void> correctLate(int resultId, DateTime administeredAt, String reason, String key) async {
    await api.post(
      '/corrections/M07.DOSE_RESULT/$resultId',
      {
        'type': 'AMEND_CONTENT',
        'correctedContent': {'resultType': 'ADMINISTERED', 'administeredAt': vnIso(administeredAt)},
        'reason': reason,
      },
      headers: {'Idempotency-Key': key},
    );
  }

  @override
  Future<List<Map<String, dynamic>>> pendingReviews() async =>
      _maps(await api.getList('/dose-reviews?status=PENDING_REVIEW'));

  @override
  Future<void> reviewResult(int id, String result, String? note, String key) async {
    await api.post(
      '/dose-reviews/$id/result',
      {'result': result, if (note != null && note.isNotEmpty) 'note': note},
      headers: {'Idempotency-Key': key},
    );
  }

  @override
  Future<List<Map<String, dynamic>>> prnOrders() async => _maps(await api.getList('/prn-orders'));

  @override
  Future<Map<String, dynamic>> prnHistory(int prescriptionId) =>
      _object('/prescriptions/$prescriptionId/prn-administrations');

  @override
  Future<List<Map<String, dynamic>>> prnDoctors() async => _maps(await api.getList('/prn-doctors'));

  @override
  Future<void> recordPrn(int prescriptionId, Map<String, dynamic> body, String key) async {
    await api.post('/prescriptions/$prescriptionId/prn-administrations', body, headers: {'Idempotency-Key': key});
  }

  @override
  Future<void> recordPrnEffect(int prescriptionId, int prnId, String effectiveness, String key) async {
    await api.post(
      '/prescriptions/$prescriptionId/prn-administrations/$prnId/effectiveness',
      {'effectiveness': effectiveness},
      headers: {'Idempotency-Key': key},
    );
  }
}
