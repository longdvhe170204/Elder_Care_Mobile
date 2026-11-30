import 'dart:math';

import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/format/date_time.dart';
import '../../common/widgets/page_body.dart';
import 'day_care_attendance_gateway.dart';

/// T031: chỉ trực tuyến; nguồn thật và quyền do adapter cung cấp, không tự ghi điểm danh.
class DayCareAttendanceScreen extends StatefulWidget {
  const DayCareAttendanceScreen({super.key, required this.gateway, required this.date, this.onOpenPickups});
  final DayCareAttendanceGateway gateway;
  final String date;

  /// Mở màn Quy trình đón để ghi đón khi người cao tuổi chưa có bản ghi đón dùng được.
  final Future<void> Function()? onOpenPickups;
  @override
  State<DayCareAttendanceScreen> createState() => _DayCareAttendanceScreenState();
}

const _pickupLabels = {'DAY_CARE_DEPARTURE': 'Bán trú về', 'SELF_RETURN': 'Tự về'};

/// Giờ Việt Nam dạng dd/MM/yyyy HH:mm của một thời điểm ISO.
String _vnText(Object? iso) {
  final parsed = iso is String ? DateTime.tryParse(iso) : null;
  if (parsed == null) return '';
  final v = parsed.toUtc().add(const Duration(hours: 7));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(v.day)}/${two(v.month)}/${v.year} ${two(v.hour)}:${two(v.minute)}';
}

class _DayCareAttendanceScreenState extends State<DayCareAttendanceScreen> {
  static const labels = {
    'NOT_ARRIVED': 'Chưa đến',
    'PRESENT': 'Có mặt',
    'LEFT': 'Đã về',
    'REPORTED_ABSENT': 'Vắng có báo',
    'UNREPORTED_ABSENT': 'Vắng không báo',
    'HOLIDAY_CANCELLED': 'Đã hủy do ngày nghỉ',
  };

  /// Trạng thái còn điểm danh đến được (FR-013); "Vắng có báo" bị backend chặn.
  static const canArrive = {'NOT_ARRIVED', 'UNREPORTED_ABSENT', 'HOLIDAY_CANCELLED'};
  late final TextEditingController _date;
  final _keys = <String, String>{};
  DayCareAttendanceData? _data;
  String? _shownDate;
  int? _resident;
  bool _loading = true, _busy = false;
  int _generation = 0;
  String? _error, _message;
  @override
  void initState() {
    super.initState();
    _date = TextEditingController(text: widget.date.split('-').reversed.join('/'));
    _load(widget.date);
  }

  @override
  void dispose() {
    _date.dispose();
    super.dispose();
  }

  String? _isoDate(String text) {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(text);
    if (m == null) return null;
    final d = int.parse(m[1]!), month = int.parse(m[2]!), y = int.parse(m[3]!);
    final value = DateTime.utc(y, month, d);
    if (value.day != d || value.month != month || value.year != y) return null;
    return '${m[3]}-${m[2]}-${m[1]}';
  }

  Future<void> _load(String date) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _data = null;
    });
    try {
      final data = await widget.gateway.load(date);
      if (mounted && generation == _generation) {
        setState(() {
          _data = data;
          _shownDate = date;
        });
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(
          () => _error = error is ApiProblem
              ? error.detail ?? 'Bạn không có quyền xem điểm danh.'
              : 'Chưa tải được trạng thái. Kiểm tra kết nối rồi thử lại.',
        );
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  String _uuid() {
    final r = Random.secure(), b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Trả true khi lệnh thành công.
  Future<bool> _command(String signature, Future<void> Function(String) send, String message) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    final key = _keys.putIfAbsent(signature, _uuid);
    try {
      await send(key);
      _keys.remove(signature);
      if (mounted) {
        setState(() => _message = message);
        final date = _isoDate(_date.text);
        if (date != null) await _load(date);
      }
      return true;
    } on ApiProblem catch (e) {
      if (mounted) setState(() => _error = e.detail ?? 'Chưa đủ điều kiện điểm danh. Kiểm tra thông tin rồi thử lại.');
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Điểm danh cần kết nối mạng. Thông tin đang nhập được giữ lại.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Chưa gửi được lệnh. Thông tin đang nhập được giữ lại.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  String _time(Object? value) {
    final parsed = value is String ? DateTime.tryParse(value) : null;
    return parsed == null ? 'Chưa điểm danh' : formatDateTime(parsed);
  }

  String _name(Map<String, dynamic> row) =>
      _data?.residents.where((p) => p['id'] == row['residentId']).map((p) => p['fullName'] as String).firstOrNull ??
      'Người cao tuổi · mã ${row['residentId']}';

  void _arrive(int residentId) =>
      _command('arrive:$residentId', (key) => widget.gateway.checkIn(residentId, key), 'Đã điểm danh đến.');

  /// Điểm danh về: chọn bản ghi đón Chưa dùng loại bán trú thay cho nhập mã (FR-013, 012 FR-026).
  Future<void> _checkout(Map<String, dynamic> row) async {
    final id = row['id'] as int;
    final pickup = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CheckoutSheet(
        name: _name(row),
        load: () => widget.gateway.pickupRecords(row['residentId'] as int),
        onOpenPickups: widget.onOpenPickups,
      ),
    );
    if (pickup == null || !mounted) return;
    await _command(
      'leave:$id:$pickup',
      (key) => widget.gateway.checkOut(id, pickup, key),
      'Đã điểm danh về và xử lý công việc chưa đến hạn.',
    );
  }

  /// Đính chính giờ đến hoặc về của đúng bản ghi điểm danh (FR-015).
  Future<void> _correct(Map<String, dynamic> row, bool arrival) async {
    final recordId = row[arrival ? 'arrivalRecordId' : 'departureRecordId'] as int;
    final result = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CorrectionSheet(
        title: 'Đính chính giờ ${arrival ? 'đến' : 'về'} của ${_name(row)}',
        current: _vnText(row[arrival ? 'arrivedAt' : 'leftAt']),
      ),
    );
    if (result == null || !mounted) return;
    final (at, reason) = result;
    await _command(
      'correct:$recordId:$at:$reason',
      (key) => widget.gateway.correct(recordId, at, reason, key),
      'Đã gửi đính chính giờ theo quyền và quy trình phê duyệt.',
    );
  }

  Widget _field(TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextField(
      controller: c,
      enabled: !_busy,
      decoration: InputDecoration(labelText: label),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final data = _data;
    final present = {
      for (final r in data?.rows ?? const <Map<String, dynamic>>[])
        if (!canArrive.contains(r['status'])) r['residentId'],
    };
    final arrivable = [
      for (final p in data?.residents ?? const <Map<String, dynamic>>[])
        if (!present.contains(p['id'])) p,
    ];
    final today = DateTime.now().toUtc().add(const Duration(hours: 7)).toIso8601String().substring(0, 10);
    return PageBody(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Điểm danh bán trú', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            _field(_date, 'Ngày xem trạng thái (dd/MM/yyyy)'),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () {
                      final date = _isoDate(_date.text);
                      if (date == null) {
                        setState(() => _error = 'Ngày chưa hợp lệ.');
                      } else {
                        _load(date);
                      }
                    },
              child: const Text('Xem trạng thái'),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(_error!)),
              ),
            if (_message != null)
              Semantics(
                liveRegion: true,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text(_message!)),
              ),
            if (data != null && data.canCreate) ...[
              const SizedBox(height: 16),
              const Text('Người có lịch đến hôm nay điểm danh ngay trên thẻ; chọn ở đây cho buổi phát sinh.'),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                key: const Key('attendance-resident'),
                initialValue: arrivable.any((p) => p['id'] == _resident) ? _resident : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Người cao tuổi đến'),
                items: [
                  for (final p in arrivable)
                    DropdownMenuItem(value: p['id'] as int, child: Text(p['fullName'] as String)),
                ],
                onChanged: _busy ? null : (v) => setState(() => _resident = v),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy || _resident == null ? null : () => _arrive(_resident!),
                child: const Text('Điểm danh đến'),
              ),
            ],
            if (data != null) ...[
              if (data.rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Chưa có trạng thái có mặt trong ngày đã chọn.'),
                ),
              for (final row in data.rows)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_name(row), style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Text(labels[row['status']] ?? 'Chưa xác định'),
                        if (row['adHocSession'] == true) const Text('Buổi phát sinh'),
                        if (row['lateAbsenceReported'] == true) const Text('Đã lưu kèm báo vắng muộn.'),
                        Text('Đến: ${_time(row['arrivedAt'])}'),
                        Text('Về: ${_time(row['leftAt'])}'),
                        Text('Dự kiến về: ${row['currentExpectedReturn'] ?? 'Chưa có'}'),
                        if (data.canCreate) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (_shownDate == today && canArrive.contains(row['status']))
                                FilledButton(
                                  onPressed: _busy ? null : () => _arrive(row['residentId'] as int),
                                  child: Semantics(
                                    label: 'Điểm danh đến cho ${_name(row)}',
                                    excludeSemantics: true,
                                    child: const Text('Điểm danh đến'),
                                  ),
                                ),
                              if (row['status'] == 'PRESENT')
                                FilledButton(
                                  key: Key('attendance-leave-${row['id']}'),
                                  onPressed: _busy ? null : () => _checkout(row),
                                  child: const Text('Điểm danh về'),
                                ),
                              if (row['arrivalRecordId'] is int)
                                OutlinedButton(
                                  onPressed: _busy ? null : () => _correct(row, true),
                                  child: const Text('Đính chính giờ đến'),
                                ),
                              if (row['departureRecordId'] is int)
                                OutlinedButton(
                                  onPressed: _busy ? null : () => _correct(row, false),
                                  child: const Text('Đính chính giờ về'),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({required this.name, required this.load, this.onOpenPickups});
  final String name;
  final Future<List<Map<String, dynamic>>> Function() load;
  final Future<void> Function()? onOpenPickups;
  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  List<Map<String, dynamic>>? _records;
  String? _error;
  int? _selected;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _records = null;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final list = (await widget.load()).where((r) {
        final expires = r['expiresAt'] is String ? DateTime.tryParse(r['expiresAt'] as String) : null;
        return r['status'] == 'UNUSED' &&
            _pickupLabels.containsKey(r['type']) &&
            (expires == null || expires.isAfter(now));
      }).toList()..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
      if (!mounted) return;
      setState(() {
        _records = list;
        _selected = list.length == 1 ? list.first['id'] as int : null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _records = [];
          _error = e is ApiProblem ? e.detail ?? 'Không xem được bản ghi đón.' : 'Chưa tải được bản ghi đón.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Điểm danh về cho ${widget.name}', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Chọn bản ghi đón đã ghi ở quy trình đón. "Viện đưa về" ghi điểm danh về cùng lệnh ghi đón.'),
              if (records == null) const LinearProgressIndicator(),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!)),
              if (records != null && records.isEmpty && _error == null)
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('Chưa có bản ghi đón nào còn dùng được.')),
              if (records != null && records.isNotEmpty)
                RadioGroup<int>(
                  groupValue: _selected,
                  onChanged: (v) => setState(() => _selected = v),
                  child: Column(
                    children: [
                      for (final r in records)
                        RadioListTile<int>(
                          value: r['id'] as int,
                          title: Text(_pickupLabels[r['type']] ?? '${r['type']}'),
                          subtitle: Text('Ghi lúc ${_vnText(r['at'])}'),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _selected == null ? null : () => Navigator.pop(context, _selected),
                child: const Text('Xác nhận điểm danh về'),
              ),
              if (widget.onOpenPickups != null)
                OutlinedButton(
                  onPressed: () async {
                    await widget.onOpenPickups!();
                    if (mounted) await _reload();
                  },
                  child: const Text('Ghi đón mới'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({required this.title, required this.current});
  final String title, current;
  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  late final _at = TextEditingController(text: widget.current);
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _at.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final m = RegExp(r'^(\d{2})/(\d{2})/(\d{4}) (\d{2}):(\d{2})$').firstMatch(_at.text.trim());
    if (m == null || _reason.text.trim().isEmpty) {
      setState(() => _error = 'Nhập thời điểm đúng (dd/MM/yyyy HH:mm) và lý do đính chính.');
      return;
    }
    final day = int.parse(m[1]!), month = int.parse(m[2]!), year = int.parse(m[3]!);
    final hour = int.parse(m[4]!), minute = int.parse(m[5]!);
    final local = DateTime.utc(year, month, day, hour, minute);
    if (local.day != day || local.month != month || hour > 23 || minute > 59) {
      setState(() => _error = 'Thời điểm đúng chưa hợp lệ.');
      return;
    }
    if (local.subtract(const Duration(hours: 7)).isAfter(DateTime.now().toUtc())) {
      setState(() => _error = 'Thời điểm đúng không được sau thời điểm hiện tại.');
      return;
    }
    Navigator.pop(context, ('${m[3]}-${m[2]}-${m[1]}T${m[4]}:${m[5]}:00+07:00', _reason.text.trim()));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('Đã ghi: ${widget.current.isEmpty ? 'Chưa có' : widget.current}'),
            const SizedBox(height: 16),
            TextField(
              controller: _at,
              decoration: const InputDecoration(labelText: 'Thời điểm đúng (dd/MM/yyyy HH:mm)'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              maxLength: 2000,
              decoration: const InputDecoration(labelText: 'Lý do đính chính'),
            ),
            if (_error != null) Text(_error!),
            FilledButton(onPressed: _submit, child: const Text('Gửi đính chính giờ')),
          ],
        ),
      ),
    ),
  );
}
