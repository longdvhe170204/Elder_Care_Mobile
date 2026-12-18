import 'dart:math';

import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/widgets/pick_time.dart';

const _careLevels = {'BASIC': 'Cơ bản', 'REGULAR': 'Thường xuyên', 'SPECIAL': 'Đặc biệt'};
const _residenceTypes = {
  'LONG_TERM_RESIDENTIAL': 'Nội trú dài hạn',
  'SHORT_TERM_RESIDENTIAL': 'Nội trú ngắn ngày',
  'DAY_CARE': 'Bán trú',
};

// Gợi ý lý do theo nội dung thay đổi; người đại diện chạm để điền rồi sửa tiếp
const _reasonSuggestions = {
  'RESIDENCE_TYPE': ['Gia đình đổi lịch sinh hoạt', 'Gia đình muốn người thân ở lại viện qua đêm'],
  'ARRIVAL_SCHEDULE': ['Gia đình đổi ngày đưa người thân đến viện', 'Gia đình đổi giờ đón người thân'],
  'DURATION': ['Gia đình muốn gia hạn thời gian lưu trú', 'Gia đình muốn kết thúc lưu trú sớm hơn'],
};

const _reasonMax = 2000;

// dayOfWeek của backend: 1 là thứ Hai, 7 là Chủ nhật
const _weekdays = {1: 'Thứ Hai', 2: 'Thứ Ba', 3: 'Thứ Tư', 4: 'Thứ Năm', 5: 'Thứ Sáu', 6: 'Thứ Bảy', 7: 'Chủ nhật'};

const _defaultArrival = TimeOfDay(hour: 7, minute: 30);
const _defaultDeparture = TimeOfDay(hour: 16, minute: 30);

class _Slot {
  const _Slot(this.arrive, this.depart);
  final TimeOfDay arrive;
  final TimeOfDay depart;
}

int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;
String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Người đại diện gửi yêu cầu thay đổi lưu trú (004 T047; US5, FR-037, FR-039; BF-08 bước 1): đổi loại lưu trú, đổi
/// lịch đến của hợp đồng bán trú, hoặc gia hạn, rút ngắn thời hạn của hợp đồng có ngày kết thúc (`DURATION`). Mức chăm sóc theo đánh giá của Bác sĩ (FR-043j), người đại diện không chọn mức. Yêu cầu
/// được tạo ở Nháp, Hành chính được báo để hoàn thiện và gửi Quản lý viện duyệt; người đại diện không trực tiếp thay đổi.
///
/// Kèm theo loại lưu trú mới (FR-041): sang bán trú gửi lịch đến (`ARRIVAL_SCHEDULE`), sang nội trú ngắn ngày gửi ngày kết
/// thúc (`DURATION`). Bán trú sang nội trú cần giường trống mà người đại diện không xem được, kỳ tính phí cũng do Hành
/// chính chọn (Q-462): hai phần này Hành chính bổ sung khi hoàn thiện. Dịch vụ không lập qua cổng (Q-492). Hợp đồng lấy qua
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
  final Map<int, _Slot> _schedule = {};
  final _key = _uuid();
  List<Map<String, dynamic>>? _contracts;
  int? _contractId;
  String? _type;
  String? _value;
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

  // Lịch đến gửi kèm khi sang bán trú, hoặc khi đổi riêng lịch đến của hợp đồng bán trú
  bool get _needsSchedule => _type == 'ARRIVAL_SCHEDULE' || (_type == 'RESIDENCE_TYPE' && _value == 'DAY_CARE');

  // Nội trú ngắn ngày bắt buộc có ngày kết thúc (backend: END_DATE_REQUIRED); loại Thời hạn thì đổi riêng ngày kết thúc
  bool get _needsEndDate => _type == 'DURATION' || (_type == 'RESIDENCE_TYPE' && _value == 'SHORT_TERM_RESIDENTIAL');

  // Ngày kết thúc hiện hành của hợp đồng (đã tính gia hạn); hợp đồng không kỳ hạn thì null
  static DateTime? _endOf(Map<String, dynamic>? contract) =>
      _parseIso(contract?['currentEndDate'] ?? contract?['endDate']);

  String? get _valueError {
    if (_type != 'RESIDENCE_TYPE') return null;
    if (_value == null) return 'Chọn giá trị mới';
    if (_value == 'DAY_CARE' && !_canChooseDayCare) return 'Bán trú chỉ áp dụng mức chăm sóc cơ bản.';
    if (_value == _currentValue) return 'Giá trị mới trùng giá trị hiện tại';
    return null;
  }

  String? get _scheduleError {
    if (!_needsSchedule) return null;
    if (_schedule.isEmpty) return 'Chọn ít nhất một ngày đến trong tuần';
    for (final e in _schedule.entries) {
      if (_minutes(e.value.depart) <= _minutes(e.value.arrive)) {
        return '${_weekdays[e.key]}: giờ về phải sau giờ đến (bán trú không qua đêm)';
      }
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

  Future<void> _pickTime(int day, {required bool arrival}) async {
    final slot = _schedule[day]!;
    final picked = await pickTime(
      context,
      initial: arrival ? slot.arrive : slot.depart,
      helpText: arrival ? 'Giờ đến' : 'Giờ về',
    );
    if (picked != null) {
      setState(() => _schedule[day] = arrival ? _Slot(picked, slot.depart) : _Slot(slot.arrive, picked));
    }
  }

  Map<String, dynamic> _newValue() {
    final schedule = [
      for (final day in _schedule.keys.toList()..sort())
        {
          'dayOfWeek': day,
          'arrivalTime': _hhmm(_schedule[day]!.arrive),
          'departureTime': _hhmm(_schedule[day]!.depart),
        },
    ];
    if (_type == 'ARRIVAL_SCHEDULE') return {'arrivalSchedule': schedule};
    if (_type == 'DURATION') return {'endDate': _iso(_parse(_endDate.text)!)};
    return {
      'residenceType': _value,
      if (_needsSchedule) 'arrivalSchedule': schedule,
      if (_needsEndDate) 'endDate': _iso(_parse(_endDate.text)!),
    };
  }

  // Loại thay đổi đi kèm (FR-041); không gửi BED vì cần newBedId, Hành chính thêm khi hoàn thiện
  List<String> _changeTypes() => [
    _type!,
    if (_type == 'RESIDENCE_TYPE' && _needsSchedule) 'ARRIVAL_SCHEDULE',
    if (_type == 'RESIDENCE_TYPE' && _needsEndDate) 'DURATION',
  ];

  String? get _reasonError {
    final reason = _reason.text.trim();
    if (reason.isEmpty) return 'Nhập lý do';
    if (reason.length < 5) return 'Lý do quá ngắn, ghi rõ hơn để Hành chính xem xét';
    return null;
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
          () => _done =
              'Đã gửi yêu cầu, Hành chính sẽ hoàn thiện và gửi Quản lý viện duyệt. '
              'Theo dõi ở mục "Đề nghị điều chỉnh đã gửi".',
        );
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Lịch đến hằng tuần: chọn thứ, mỗi thứ có giờ đến và giờ về (mặc định 07:30 → 16:30)
  List<Widget> _scheduleEditor(TextTheme text) {
    final error = _submitted ? _scheduleError : null;
    final days = _schedule.keys.toList()..sort();
    return [
      const SizedBox(height: 16),
      Text('Lịch đến hằng tuần', style: text.titleSmall),
      const SizedBox(height: 4),
      Text(
        'Chọn các thứ trong tuần người thân đến viện, rồi chỉnh giờ đến và giờ về. Bán trú không qua đêm. '
        'Nghỉ hoặc đi thêm ngày lẻ thì báo vắng hoặc đăng ký buổi phát sinh, không cần đổi lịch này.',
        style: text.bodySmall,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final d in _weekdays.entries)
            FilterChip(
              label: Text(d.value),
              selected: _schedule.containsKey(d.key),
              onSelected: (on) => setState(() {
                if (on) {
                  _schedule[d.key] = const _Slot(_defaultArrival, _defaultDeparture);
                } else {
                  _schedule.remove(d.key);
                }
              }),
            ),
        ],
      ),
      for (final day in days)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              SizedBox(width: 84, child: Text(_weekdays[day]!, style: text.bodyMedium)),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(day, arrival: true),
                  child: Text('Đến ${_hhmm(_schedule[day]!.arrive)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _pickTime(day, arrival: false),
                  child: Text('Về ${_hhmm(_schedule[day]!.depart)}'),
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
        child: Semantics(liveRegion: true, child: Text(_done!, style: text.bodyMedium)),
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
    final tomorrow = _today.add(const Duration(days: 1));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Đề nghị điều chỉnh hợp đồng', style: text.titleMedium),
        const SizedBox(height: 4),
        Text('Yêu cầu được lập ở Nháp, Hành chính hoàn thiện và gửi Quản lý viện duyệt.', style: text.bodySmall),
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
            // Lịch đến chỉ có ở hợp đồng bán trú; loại này không còn thì bỏ chọn
            if (_contract?['residenceType'] != 'DAY_CARE' && _type == 'ARRIVAL_SCHEDULE') _type = null;
            if (_endOf(_contract) == null && _type == 'DURATION') _type = null;
            _value = null;
            _schedule.clear();
            _endDate.clear();
          }),
        ),
        if (contract != null) ...[
          const SizedBox(height: 4),
          Text(
            [
              if (contract['residenceType'] != null) 'Hiện tại: ${_residenceTypes[contract['residenceType']]}',
              if (contract['careLevel'] != null) 'mức ${_careLevels[contract['careLevel']]}',
              if (_parseIso(contract['startDate']) != null) 'bắt đầu ${_display(_parseIso(contract['startDate'])!)}',
              if (_endOf(contract) != null) 'kết thúc ${_display(_endOf(contract)!)}',
            ].join(', '),
            style: text.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: InputDecoration(
            labelText: 'Nội dung thay đổi',
            errorText: _submitted && _type == null ? 'Chọn nội dung thay đổi' : null,
          ),
          items: [
            const DropdownMenuItem(value: 'RESIDENCE_TYPE', child: Text('Loại lưu trú')),
            // Chỉ hợp đồng bán trú có lịch đến (BR-M02-16)
            if (contract?['residenceType'] == 'DAY_CARE')
              const DropdownMenuItem(value: 'ARRIVAL_SCHEDULE', child: Text('Lịch đến (bán trú)')),
            // Gia hạn hoặc rút ngắn: chỉ hợp đồng có ngày kết thúc
            if (_endOf(contract) != null)
              const DropdownMenuItem(value: 'DURATION', child: Text('Ngày kết thúc hợp đồng')),
          ],
          onChanged: (v) => setState(() {
            _type = v;
            _value = null;
            if (!_needsEndDate) _endDate.clear();
            if (!_needsSchedule) _schedule.clear();
          }),
        ),
        const SizedBox(height: 4),
        // Đổi phòng cần giường trống và dịch vụ chỉ đổi qua mức chăm sóc (Q-445, Q-492): làm tại quầy
        Text('Muốn đổi phòng hoặc dịch vụ, vui lòng liên hệ Hành chính của viện.', style: text.bodySmall),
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
              if (!_needsSchedule) _schedule.clear();
              if (!_needsEndDate) _endDate.clear();
            }),
          ),
          if (current != 'DAY_CARE' && !_canChooseDayCare)
            Text('Bán trú chỉ áp dụng mức chăm sóc cơ bản.', style: text.bodySmall),
          if (_value != null && _value != 'DAY_CARE' && _value != 'SHORT_TERM_RESIDENTIAL') ...[
            const SizedBox(height: 4),
            Text(
              _currentValue == 'DAY_CARE'
                  ? 'Đổi từ bán trú sang nội trú cần giường: Hành chính sẽ chọn giường phù hợp và liên hệ gia đình.'
                  : 'Kỳ tính phí do Hành chính chọn khi hoàn thiện yêu cầu.',
              style: text.bodySmall,
            ),
          ],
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
            helperText: 'Duyệt muộn hơn ngày này thì thay đổi tính từ ngày duyệt.',
            errorText: _submitted ? _dateError : null,
            suffixIcon: IconButton(
              tooltip: 'Chọn ngày trên lịch',
              icon: const Icon(Icons.calendar_month),
              onPressed: _pickDate,
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              label: Text('Ngày mai (${_display(tomorrow)})'),
              onPressed: () => setState(() => _date.text = _display(tomorrow)),
            ),
            ActionChip(
              label: const Text('Đầu tháng sau'),
              onPressed: () => setState(() => _date.text = _display(DateTime(_today.year, _today.month + 1))),
            ),
          ],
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
              for (final s in _reasonSuggestions[_type]!) ActionChip(label: Text(s), onPressed: () => _reason.text = s),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(_error!, style: text.bodySmall)),
        ],
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy ? null : _send, child: const Text('Gửi yêu cầu')),
      ],
    );
  }
}

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
