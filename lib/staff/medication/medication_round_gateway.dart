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
  Future<List<Map<String, dynamic>>> rounds() async => _maps(await api.getList('/medication-doses/rounds'));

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
