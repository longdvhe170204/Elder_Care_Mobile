import 'dart:math';

import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/widgets/pick_time.dart';

const _residenceTypes = {
  'LONG_TERM_RESIDENTIAL': 'Nội trú dài hạn',
  'SHORT_TERM_RESIDENTIAL': 'Nội trú ngắn ngày',
  'DAY_CARE': 'Bán trú',
};

// Q-564: tăng hay hạ mức đều chờ Bác sĩ đánh giá lại
const _careLevels = {'BASIC': 'Cơ bản', 'REGULAR': 'Thường xuyên', 'SPECIAL': 'Đặc biệt'};

// Gợi ý lý do theo nội dung thay đổi; người đại diện chạm để điền rồi sửa tiếp
const _reasonSuggestions = {
  'RESIDENCE_TYPE': ['Đổi lịch sinh hoạt', 'Muốn người thân ở lại viện qua đêm'],
  // Bán trú không qua đêm: không gợi ý ở lại qua đêm (kiểm thử BF-08 2026-12-20)
  'DAY_CARE': ['Đổi lịch sinh hoạt', 'Muốn người thân về nhà buổi tối'],
  'ARRIVAL_SCHEDULE': ['Đổi ngày đưa người thân đến viện', 'Đổi giờ đón người thân'],
  'DURATION': ['Muốn gia hạn thời gian lưu trú', 'Muốn kết thúc lưu trú sớm hơn'],
  'BED': ['Muốn người thân ở phòng ít người hơn', 'Muốn giảm chi phí phòng'],
  'SERVICE': ['Muốn người thân tập phục hồi thêm', 'Muốn viện đưa người thân đi khám'],
  'CARE_LEVEL': ['Người thân yếu hơn, cần chăm sóc nhiều hơn', 'Người thân đã hồi phục, tự sinh hoạt được'],
};

const _periods = {'MONTH': 'tháng', 'DAY': 'ngày', 'SESSION': 'buổi'};

// Kỳ tính phí hợp loại lưu trú mới khi đổi loại lưu trú (Q-462, FR-037); cổng không trả kỳ hiện hành nên:
// sang dài hạn chỉ có giá tháng, gửi luôn; từ dài hạn kỳ tháng vẫn hợp, không gửi; giữa bán trú và ngắn ngày kỳ cũ
// (ngày, buổi) có thể không hợp, người đại diện chọn kỳ mới.
List<String> _periodChoices(String? from, String? to) {
  if (to == null || from == null || from == to) return const [];
  if (to == 'LONG_TERM_RESIDENTIAL') return const ['MONTH'];
  if (from == 'LONG_TERM_RESIDENTIAL') return const [];
  return to == 'SHORT_TERM_RESIDENTIAL' ? const ['MONTH', 'DAY'] : const ['MONTH', 'SESSION'];
}

// Tên loại phòng kèm phí lưu trú theo kỳ của hợp đồng (Q-548), ví dụ "Phòng đôi – 9.000.000 đ/tháng"
String _roomTypeLabel(Map<String, dynamic> option) {
  final price = option['unitPrice'];
  if (price is! num) return '${option['name']} – chưa có đơn giá';
  final grouped = price.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  final period = _periods[option['billingPeriod']];
  return '${option['name']} – $grouped đ${period == null ? '' : '/$period'}';
}

const _reasonMax = 2000;

// dayOfWeek của backend: 1 là thứ Hai, 7 là Chủ nhật
const _weekdays = {1: 'Thứ Hai', 2: 'Thứ Ba', 3: 'Thứ Tư', 4: 'Thứ Năm', 5: 'Thứ Sáu', 6: 'Thứ Bảy', 7: 'Chủ nhật'};

const _defaultArrival = TimeOfDay(hour: 7, minute: 30);
const _defaultDeparture = TimeOfDay(hour: 17, minute: 0);

class _Slot {
  const _Slot(this.arrive, this.depart);
  final TimeOfDay arrive;
  final TimeOfDay depart;
}

int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;
String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Người đại diện gửi yêu cầu thay đổi lưu trú (004 T047; US5, FR-037, FR-039; BF-08 bước 1): đổi loại lưu trú, đổi
/// lịch đến của hợp đồng bán trú, hoặc gia hạn, rút ngắn thời hạn của hợp đồng có ngày kết thúc (`DURATION`). Mức chăm sóc (Q-564): tăng hay hạ đều chờ Bác sĩ đánh giá lại. Yêu cầu
/// được tạo ở Nháp, Hành chính được báo để hoàn thiện và gửi Quản lý viện duyệt; người đại diện không trực tiếp thay đổi.
///
/// Kèm theo loại lưu trú mới (FR-041): sang bán trú gửi lịch đến (`ARRIVAL_SCHEDULE`), sang nội trú ngắn ngày gửi ngày kết
/// thúc (`DURATION`). Bán trú sang nội trú cần giường trống mà người đại diện không xem được: Hành chính chọn giường
/// khi hoàn thiện. Kỳ tính phí mới gửi kèm theo `_periodChoices` (Q-462, FR-037). Dịch vụ không lập qua cổng (Q-492). Hợp đồng lấy qua
/// cổng người thân (api-012 `GET /family-portal/residents/{residentId}/contract`, chỉ người đại diện). Chỉ trực tuyến.
class ChangeRequestScreen extends StatefulWidget {
  const ChangeRequestScreen({super.key, required this.api, required this.residentId, this.today});

  final ApiClient api;
  final int residentId;

  /// Ngày hôm nay, để test cố định ngày; mặc định theo đồng hồ máy.
  final DateTime? today;

  @override
  State<ChangeRequestScreen> createState() => _ChangeRequestScreenState();
}

class _ChangeRequestScreenState extends State<ChangeRequestScreen> {
  final _date = TextEditingController();
  final _reason = TextEditingController();
  final _endDate = TextEditingController();
  // Lịch đến: các thứ đã chọn và một giờ đến, giờ về chung (D yêu cầu 2026-12-18, như web)
  final Set<int> _schedule = {};
  _Slot _slot = const _Slot(_defaultArrival, _defaultDeparture);
  final _key = _uuid();
  List<Map<String, dynamic>>? _contracts;
  int? _contractId;
  String? _type;
  String? _value;
  // Kỳ tính phí mới khi đổi loại lưu trú cần chọn (Q-462)
  String? _period;

  /// Loại phòng mong muốn khi đổi từ bán trú sang nội trú.
  String? _wishRoom;
  // Loại phòng chọn được khi đề nghị đổi loại phòng (Q-548); null là chưa tải
  List<Map<String, dynamic>>? _roomTypes;
  // Dịch vụ thêm được (Q-550) và các dịch vụ đã chọn; null là chưa tải
  List<Map<String, dynamic>>? _serviceOptions;
  final Set<int> _services = {};
  bool _submitted = false;
  bool _busy = false;
  String? _error;
  String? _done;
  Object? _loadError;

  DateTime get _today {
    final now = widget.today ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  Map<String, dynamic>? get _contract {
    for (final c in _contracts ?? const <Map<String, dynamic>>[]) {
      if (c['id'] == _contractId) return c;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _date.dispose();
    _endDate.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final body = await widget.api.get('/family-portal/residents/${widget.residentId}/contract');
      final items = ((body?['contracts'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _contracts = items.where((c) => c['status'] == 'ACTIVE').toList();
        if (_contracts!.length == 1) _contractId = _contracts!.single['id'] as int;
        _loadError = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _display(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';
  static String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  static DateTime? _parseIso(Object? value) {
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  // Ngày hiệu lực nhập dd/MM/yyyy; sai định dạng hoặc ngày không có thật (31/02) thì null
  DateTime? _parsedDate() => _parse(_date.text);

  static DateTime? _parse(String input) {
    final parts = input.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null || year < 1000) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) return null;
    return date;
  }

  String? get _dateError {
    if (_date.text.trim().isEmpty) return 'Nhập ngày hiệu lực mong muốn';
    final date = _parsedDate();
    if (date == null) return 'Ngày không hợp lệ, nhập theo dạng dd/MM/yyyy';
    if (date.isBefore(_today)) return 'Ngày hiệu lực không được trước hôm nay';
    final start = _parseIso(_contract?['startDate']);
    if (start != null && date.isBefore(start)) {
      return 'Ngày hiệu lực không được sớm hơn ngày bắt đầu hợp đồng (${_display(start)})';
    }
    return null;
  }

  bool get _canChooseDayCare => _contract?['careLevel'] == 'BASIC';

  String? get _currentValue => _contract?['residenceType'] as String?;

  String? get _currentCareLevel => _contract?['careLevel'] as String?;

  // Lịch đến gửi kèm khi sang bán trú
  bool get _needsSchedule => _type == 'RESIDENCE_TYPE' && _value == 'DAY_CARE';

  // Bán trú sang nội trú: gia đình chọn loại phòng mong muốn, Hành chính chọn giường (như Q-548; D 2026-12-19)
  bool get _needsRoom =>
      _type == 'RESIDENCE_TYPE' && _currentValue == 'DAY_CARE' && _value != null && _value != 'DAY_CARE';

  String? get _roomError => _needsRoom && _wishRoom == null ? 'Chọn loại phòng mong muốn' : null;

  // Nội trú ngắn ngày bắt buộc có ngày kết thúc (backend: END_DATE_REQUIRED); loại Thời hạn thì đổi riêng ngày kết thúc
  bool get _needsEndDate => _type == 'DURATION' || (_type == 'RESIDENCE_TYPE' && _value == 'SHORT_TERM_RESIDENTIAL');

  // Ngày kết thúc hiện hành của hợp đồng (đã tính gia hạn); hợp đồng không kỳ hạn thì null
  static DateTime? _endOf(Map<String, dynamic>? contract) =>
      _parseIso(contract?['currentEndDate'] ?? contract?['endDate']);

  List<String> get _periodOptions => _type == 'RESIDENCE_TYPE' ? _periodChoices(_currentValue, _value) : const [];

  // Kỳ gửi đi: chỉ một kỳ hợp lệ thì gửi kỳ đó, nhiều kỳ thì kỳ người đại diện chọn
  String? get _billingPeriod => _periodOptions.length == 1 ? _periodOptions.single : _period;

  String? get _periodError => _periodOptions.length > 1 && _period == null ? 'Chọn cách tính phí sau khi đổi' : null;

  String? get _valueError {
    if (_type == 'BED') return _value == null ? 'Chọn loại phòng mong muốn' : null;
    if (_type == 'SERVICE') return _services.isEmpty ? 'Chọn ít nhất một dịch vụ' : null;
    if (_type == 'CARE_LEVEL') return _value == null ? 'Chọn mức chăm sóc mong muốn' : null;
    if (_type != 'RESIDENCE_TYPE') return null;
    if (_value == null) return 'Chọn giá trị mới';
    if (_value == 'DAY_CARE' && !_canChooseDayCare) return 'Bán trú chỉ áp dụng mức chăm sóc cơ bản.';
    if (_value == _currentValue) return 'Giá trị mới trùng giá trị hiện tại';
    return null;
  }

  String? get _scheduleError {
    if (!_needsSchedule) return null;
    if (_schedule.isEmpty) return 'Chọn ít nhất một ngày đến trong tuần';
    if (_minutes(_slot.depart) <= _minutes(_slot.arrive)) return 'Giờ về phải sau giờ đến (bán trú không qua đêm)';
    // Q-567: giờ đến 07:00–07:30, giờ về 17:00–18:00
    if (_minutes(_slot.arrive) < 7 * 60 || _minutes(_slot.arrive) > 7 * 60 + 30) {
      return 'Giờ đến trong khoảng 07:00 – 07:30';
    }
    if (_minutes(_slot.depart) < 17 * 60 || _minutes(_slot.depart) > 18 * 60) {
      return 'Giờ về trong khoảng 17:00 – 18:00';
    }
    return null;
  }

  String? get _endDateError {
    if (!_needsEndDate) return null;
    if (_endDate.text.trim().isEmpty) {
      return _type == 'DURATION' ? 'Nhập ngày kết thúc mới' : 'Nhập ngày kết thúc của nội trú ngắn ngày';
    }
    final end = _parse(_endDate.text);
    if (end == null) return 'Ngày không hợp lệ, nhập theo dạng dd/MM/yyyy';
    final current = _endOf(_contract);
    if (_type == 'DURATION' && current != null && end == current) {
      return 'Ngày kết thúc mới trùng ngày hiện tại (${_display(current)})';
    }
    final effective = _parsedDate();
    if (effective != null && end.isBefore(effective)) return 'Ngày kết thúc phải từ ngày hiệu lực trở đi';
    final start = _parseIso(_contract?['startDate']);
    if (start != null && !end.isAfter(start)) {
      return 'Ngày kết thúc phải sau ngày bắt đầu hợp đồng (${_display(start)})';
    }
    return null;
  }

  Future<void> _pickEndDate() async {
    final first = _parsedDate() != null && !_parsedDate()!.isBefore(_today) ? _parsedDate()! : _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _parse(_endDate.text) != null && !_parse(_endDate.text)!.isBefore(first)
          ? _parse(_endDate.text)!
          : first,
      firstDate: first,
      lastDate: DateTime(_today.year + 5),
      helpText: 'Ngày kết thúc',
    );
    if (picked != null) setState(() => _endDate.text = _display(picked));
  }

  Future<void> _pickTime({required bool arrival}) async {
    final picked = await pickTime(
      context,
      initial: arrival ? _slot.arrive : _slot.depart,
      helpText: arrival ? 'Giờ đến' : 'Giờ về',
    );
    if (picked != null) {
      setState(() => _slot = arrival ? _Slot(picked, _slot.depart) : _Slot(_slot.arrive, picked));
    }
  }

  Map<String, dynamic> _newValue() {
    final schedule = [
      for (final day in _schedule.toList()..sort())
        {'dayOfWeek': day, 'arrivalTime': _hhmm(_slot.arrive), 'departureTime': _hhmm(_slot.depart)},
    ];
    if (_type == 'DURATION') return {'endDate': _iso(_parse(_endDate.text)!)};
    if (_type == 'BED') return {'preferredRoomTypeId': int.parse(_value!)};
    if (_type == 'CARE_LEVEL') return {'careLevel': _value};
    if (_type == 'SERVICE') {
      return {
        'services': [
          for (final id in _services) {'serviceId': id, 'action': 'ADD'},
        ],
      };
    }
    return {
      'residenceType': _value,
      if (_billingPeriod != null) 'residencyFeeBillingPeriod': _billingPeriod,
      if (_needsSchedule) 'arrivalSchedule': schedule,
      if (_needsEndDate) 'endDate': _iso(_parse(_endDate.text)!),
      if (_needsRoom) 'preferredRoomTypeId': int.parse(_wishRoom!),
    };
  }

  // Loại thay đổi đi kèm (FR-041). Loại phòng (BED) chỉ gửi loại phòng mong muốn, Hành chính chọn giường (Q-548)
  List<String> _changeTypes() => [
    _type!,
    if (_type == 'RESIDENCE_TYPE' && _needsSchedule) 'ARRIVAL_SCHEDULE',
    if (_type == 'RESIDENCE_TYPE' && _needsEndDate) 'DURATION',
    if (_needsRoom) 'BED',
  ];

  String? get _reasonError {
    final reason = _reason.text.trim();
    if (reason.isEmpty) return 'Nhập lý do';
    if (reason.length < 5) return 'Lý do quá ngắn, ghi rõ hơn để Hành chính xem xét';
    return null;
  }

  Future<void> _loadRoomTypes({String? period}) async {
    final contractId = _contractId;
    setState(() => _roomTypes = null);
    try {
      final items = await widget.api.getList(
        '/residency-change-requests/room-type-options?contractId=$contractId'
        '${period == null ? '' : '&residencyFeeBillingPeriod=$period'}',
      );
      if (mounted && contractId == _contractId) setState(() => _roomTypes = items.cast<Map<String, dynamic>>());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadServices() async {
    final contractId = _contractId;
    setState(() => _serviceOptions = null);
    try {
      final items = await widget.api.getList('/residency-change-requests/service-options?contractId=$contractId');
      if (mounted && contractId == _contractId) setState(() => _serviceOptions = items.cast<Map<String, dynamic>>());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pickDate() async {
    final start = _parseIso(_contract?['startDate']);
    final first = start != null && start.isAfter(_today) ? start : _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _parsedDate() != null && !_parsedDate()!.isBefore(first) ? _parsedDate()! : first,
      firstDate: first,
      lastDate: DateTime(_today.year + 5),
      helpText: 'Ngày hiệu lực mong muốn',
    );
    if (picked != null) setState(() => _date.text = _display(picked));
  }

  Future<void> _send() async {
    setState(() => _submitted = true);
    if (_contractId == null ||
        _type == null ||
        _valueError != null ||
        _periodError != null ||
        _roomError != null ||
        _scheduleError != null ||
        _endDateError != null ||
        _dateError != null ||
        _reasonError != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(
        '/residency-change-requests',
        {
          'contractId': _contractId,
          'changeTypes': _changeTypes(),
          'newValue': _newValue(),
          'requestedEffectiveDate': _iso(_parsedDate()!),
          'reason': _reason.text.trim(),
        },
        headers: {'Idempotency-Key': _key},
      );
      if (mounted) {
        setState(
          // Đổi mức: Bác sĩ đánh giá lại trước (Q-564); tên mục theo màn Điều chỉnh hợp đồng
          () => _done = _type == 'CARE_LEVEL'
              ? 'Đã gửi yêu cầu. Bác sĩ sẽ đánh giá lại mức chăm sóc và trao đổi với bạn. '
                    'Theo dõi ở mục "Đề nghị đã gửi".'
              : 'Đã gửi yêu cầu. Theo dõi ở mục "Đề nghị đã gửi".',
        );
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Lịch đến hằng tuần: chọn thứ, một giờ đến và giờ về chung (mặc định 07:30 → 16:30)
  List<Widget> _scheduleEditor(TextTheme text) {
    final error = _submitted ? _scheduleError : null;
    return [
      const SizedBox(height: 16),
      Text('Lịch đến hằng tuần', style: text.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final d in _weekdays.entries)
            FilterChip(
              // Không hiện dấu tích để chọn ngày không làm các nút đổi kích thước, nhảy chỗ (kiểm thử 2026-12-20)
              showCheckmark: false,
              label: Text(d.value),
              selected: _schedule.contains(d.key),
              onSelected: (on) => setState(() => on ? _schedule.add(d.key) : _schedule.remove(d.key)),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pickTime(arrival: true),
                child: Text('Giờ đến ${_hhmm(_slot.arrive)}'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pickTime(arrival: false),
                child: Text('Giờ về ${_hhmm(_slot.depart)}'),
              ),
            ),
          ],
        ),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            liveRegion: true,
            child: Text(error, style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(backendMessage(_loadError!), style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ],
        ),
      );
    }
    if (_contracts == null) return const Center(child: CircularProgressIndicator());
    if (_done != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(liveRegion: true, child: Text(_done!, style: text.bodyMedium)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Xem đề nghị đã gửi')),
          ],
        ),
      );
    }
    if (_contracts!.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Người thân chưa có hợp đồng đang hiệu lực nên chưa gửi được yêu cầu thay đổi. Liên hệ Hành chính của viện.',
          style: text.bodyMedium,
        ),
      );
    }
    const values = _residenceTypes;
    final contract = _contract;
    final current = _currentValue;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Đề nghị điều chỉnh hợp đồng', style: text.titleMedium),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(
          initialValue: _contractId,
          decoration: InputDecoration(
            labelText: 'Hợp đồng',
            errorText: _submitted && _contractId == null ? 'Chọn hợp đồng' : null,
          ),
          items: [
            for (final c in _contracts!)
              DropdownMenuItem(value: c['id'] as int, child: Text('Hợp đồng ${c['contractNumber']}')),
          ],
          onChanged: (v) => setState(() {
            _contractId = v;
            if (_endOf(_contract) == null && _type == 'DURATION') _type = null;
            if (_contract?['residenceType'] == 'DAY_CARE' && _type == 'BED') _type = null;
            if (_type == 'BED') _loadRoomTypes();
            if (_type == 'SERVICE') _loadServices();
            _services.clear();
            _value = null;
            _period = null;
            _wishRoom = null;
            _schedule.clear();
            _endDate.clear();
          }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: InputDecoration(
            labelText: 'Loại điều chỉnh',
            errorText: _submitted && _type == null ? 'Chọn nội dung thay đổi' : null,
          ),
          items: [
            const DropdownMenuItem(value: 'RESIDENCE_TYPE', child: Text('Loại lưu trú')),
            // D 2026-12-19: gia đình không đề nghị đổi riêng lịch đến bán trú trên app (liên hệ Hành chính); lịch đến chỉ
            // gửi kèm khi đổi sang bán trú
            // Gia hạn hoặc rút ngắn: chỉ hợp đồng có ngày kết thúc
            if (_endOf(contract) != null)
              const DropdownMenuItem(value: 'DURATION', child: Text('Ngày kết thúc hợp đồng')),
            // Q-548: người đại diện chọn loại phòng mong muốn, Hành chính chọn giường; bán trú không có phòng
            if (contract != null && contract['residenceType'] != 'DAY_CARE')
              const DropdownMenuItem(value: 'BED', child: Text('Loại phòng')),
            // Q-550: người đại diện chỉ đề nghị thêm dịch vụ; bớt dịch vụ liên hệ Hành chính
            const DropdownMenuItem(value: 'SERVICE', child: Text('Thêm dịch vụ')),
            // Q-564: người đại diện đề nghị đổi mức chăm sóc
            // Bán trú chỉ có mức Cơ bản (DAY_CARE_BASIC_ONLY) nên không có gì để đổi
            if (contract?['careLevel'] != null && contract?['residenceType'] != 'DAY_CARE')
              const DropdownMenuItem(value: 'CARE_LEVEL', child: Text('Mức chăm sóc')),
          ],
          onChanged: (v) => setState(() {
            _type = v;
            _value = null;
            _error = null;
            _period = null;
            _wishRoom = null;
            if (v == 'BED') _loadRoomTypes();
            if (v == 'SERVICE') _loadServices();
            _services.clear();
            if (!_needsEndDate) _endDate.clear();
            if (!_needsSchedule) _schedule.clear();
          }),
        ),
        if (_type == 'BED') ..._roomTypeEditor(),
        if (_type == 'SERVICE') ..._serviceEditor(),
        if (_type == 'CARE_LEVEL') ..._careLevelEditor(),
        if (_type == 'RESIDENCE_TYPE') ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('$_contractId-$_type'),
            initialValue: _value,
            decoration: InputDecoration(
              labelText: 'Giá trị mới',
              helperText: current != null ? 'Hiện tại: ${values[current]}' : null,
              errorText: _submitted ? _valueError : null,
            ),
            items: [
              for (final e in values.entries)
                if (e.key != current && (e.key != 'DAY_CARE' || _canChooseDayCare))
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() {
              _value = v;
              _error = null;
              _period = null;
              _wishRoom = null;
              if (!_needsSchedule) _schedule.clear();
              if (!_needsEndDate) _endDate.clear();
              if (_needsRoom && _billingPeriod != null) _loadRoomTypes(period: _billingPeriod);
            }),
          ),
          if (current != 'DAY_CARE' && !_canChooseDayCare)
            Text('Bán trú chỉ áp dụng mức chăm sóc cơ bản.', style: text.bodySmall),
          if (_periodOptions.length == 1) ...[
            const SizedBox(height: 4),
            Text('Sau khi đổi, phí lưu trú tính theo ${_periods[_periodOptions.single]}.', style: text.bodySmall),
          ],
          if (_periodOptions.length > 1) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('period-$_contractId-$_value'),
              initialValue: _period,
              decoration: InputDecoration(
                labelText: 'Tính phí sau khi đổi',
                errorText: _submitted ? _periodError : null,
              ),
              items: [for (final p in _periodOptions) DropdownMenuItem(value: p, child: Text('Theo ${_periods[p]}'))],
              onChanged: (v) => setState(() {
                _period = v;
                _wishRoom = null;
                if (_needsRoom && v != null) _loadRoomTypes(period: v);
              }),
            ),
          ],
          if (_needsRoom && _billingPeriod != null) ..._wishRoomEditor(),
        ],
        if (_needsEndDate) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _endDate,
            keyboardType: TextInputType.datetime,
            decoration: InputDecoration(
              labelText: _type == 'DURATION'
                  ? 'Ngày kết thúc mới (dd/MM/yyyy)'
                  : 'Ngày kết thúc nội trú ngắn ngày (dd/MM/yyyy)',
              helperText: _type == 'DURATION' && _endOf(contract) != null
                  ? 'Hiện tại: kết thúc ${_display(_endOf(contract)!)}'
                  : null,
              errorText: _submitted ? _endDateError : null,
              suffixIcon: IconButton(
                tooltip: 'Chọn ngày kết thúc trên lịch',
                icon: const Icon(Icons.calendar_month),
                onPressed: _pickEndDate,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (_needsSchedule) ..._scheduleEditor(text),
        const SizedBox(height: 12),
        TextField(
          controller: _date,
          keyboardType: TextInputType.datetime,
          decoration: InputDecoration(
            labelText: 'Ngày hiệu lực mong muốn (dd/MM/yyyy)',
            errorText: _submitted ? _dateError : null,
            suffixIcon: IconButton(
              tooltip: 'Chọn ngày trên lịch',
              icon: const Icon(Icons.calendar_month),
              onPressed: _pickDate,
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          maxLength: _reasonMax,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: 'Lý do', errorText: _submitted ? _reasonError : null),
        ),
        if (_type != null && _reason.text.trim().isEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final s
                  in _reasonSuggestions[_type == 'RESIDENCE_TYPE' && _value == 'DAY_CARE' ? 'DAY_CARE' : _type]!)
                ActionChip(label: Text(s), onPressed: () => _reason.text = s),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(_error!, style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: const Text('Gửi yêu cầu')),
      ],
    );
  }
}

extension on _ChangeRequestScreenState {
  List<Widget> _serviceEditor() {
    final options = _serviceOptions;
    if (options == null) return const [SizedBox(height: 12), LinearProgressIndicator()];
    final error = _submitted ? _valueError : null;
    return [
      const SizedBox(height: 12),
      Text('Dịch vụ muốn thêm', style: Theme.of(context).textTheme.titleSmall),
      if (options.isEmpty) const Text('Viện chưa có dịch vụ nào thêm được vào hợp đồng.'),
      for (final o in options)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _services.contains(o['serviceId']),
          title: Text(_serviceLabel(o)),
          // ignore: invalid_use_of_protected_member
          onChanged: (v) => setState(() {
            final id = o['serviceId'] as int;
            v == true ? _services.add(id) : _services.remove(id);
          }),
        ),
      if (error != null) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ];
  }

  List<Widget> _careLevelEditor() {
    final current = _currentCareLevel;
    return [
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('$_contractId-$_type'),
        initialValue: _value,
        decoration: InputDecoration(
          labelText: 'Mức chăm sóc mong muốn',
          helperText: current != null ? 'Hiện tại: ${_careLevels[current]}' : null,
          errorText: _submitted ? _valueError : null,
        ),
        items: [
          for (final e in _careLevels.entries)
            if (e.key != current) DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        // ignore: invalid_use_of_protected_member
        onChanged: (v) => setState(() => _value = v),
      ),
    ];
  }

  // Bán trú sang nội trú: chọn loại phòng mong muốn, giá theo kỳ tính phí sau khi đổi; Hành chính chọn giường
  List<Widget> _wishRoomEditor() {
    final options = _roomTypes;
    if (options == null) return const [SizedBox(height: 12), LinearProgressIndicator()];
    return [
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('wish-room-$_contractId-$_value-$_billingPeriod'),
        initialValue: _wishRoom,
        decoration: InputDecoration(
          labelText: 'Loại phòng mong muốn',
          helperText: options.isEmpty ? 'Viện chưa có loại phòng' : null,
          errorText: _submitted ? _roomError : null,
        ),
        items: [for (final o in options) DropdownMenuItem(value: '${o['roomTypeId']}', child: Text(_roomTypeLabel(o)))],
        // ignore: invalid_use_of_protected_member
        onChanged: (v) => setState(() => _wishRoom = v),
      ),
    ];
  }

  List<Widget> _roomTypeEditor() {
    final options = _roomTypes;
    if (options == null) return const [SizedBox(height: 12), LinearProgressIndicator()];
    final current = options.where((o) => o['current'] == true).map((o) => o['name'] as String).firstOrNull;
    // Chỉ loại phòng còn giường Trống phù hợp (tầng đúng mức chăm sóc, giới tính...) mới chọn được
    final others = options.where((o) => o['current'] != true && o['hasFreeBed'] != false).toList();
    final transferPending = options.any((o) => o['transferPending'] == true);
    return [
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('room-$_contractId'),
        initialValue: _value,
        decoration: InputDecoration(
          labelText: 'Loại phòng mong muốn',
          helperText: others.isEmpty
              ? (transferPending
                    ? 'Đang có lịch chuyển giường chờ thực hiện'
                    : 'Hiện chưa có loại phòng khác còn giường phù hợp')
              : current != null
              ? 'Hiện tại: $current'
              : null,
          errorText: _submitted ? _valueError : null,
        ),
        items: [for (final o in others) DropdownMenuItem(value: '${o['roomTypeId']}', child: Text(_roomTypeLabel(o)))],
        // ignore: invalid_use_of_protected_member
        onChanged: (v) => setState(() => _value = v),
      ),
    ];
  }
}

// Tên dịch vụ kèm đơn giá theo đơn vị (Q-550), ví dụ "Tập đi – 800.000 đ/tháng"
String _serviceLabel(Map<String, dynamic> option) {
  final price = option['unitPrice'];
  if (price is! num) return '${option['name']} – chưa có đơn giá';
  final grouped = price.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  final unit = option['unit'] as String?;
  return '${option['name']} – $grouped đ${unit == null || unit.isEmpty ? '' : '/$unit'}';
}

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
