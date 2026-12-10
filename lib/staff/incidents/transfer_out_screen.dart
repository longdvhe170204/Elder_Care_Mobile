import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/widgets/pick_time.dart';
import '../alerts/emergency_assist_screen.dart' show dialPhone;
import 'bf06_shared.dart';

/// Chuyển viện từ sự cố trên app nhân viên (007 FR-049, FR-050; BR-M05-14; api-007 `POST /incidents/{id}/transfer-out`).
/// Ít ô: chuyển đến, người đi cùng, nhân viên bàn giao; hỏi người liên hệ chính khi phiếu điều trị yêu cầu hỏi trước.
/// Xong thì gửi phiếu tóm tắt PDF qua bảng chia sẻ của máy (cùng tệp backend dựng như bản trên web); trả `true`.
class TransferOutScreen extends StatefulWidget {
  const TransferOutScreen({
    super.key,
    required this.api,
    required this.incidentId,
    this.residentName,
    this.residentId,
    this.dial = dialPhone,
    this.share = sharePdf,
  });

  final ApiClient api;
  final int incidentId;
  final String? residentName;

  /// Để đọc dị ứng, bệnh nền hiện ở phần "Trước khi chuyển".
  final int? residentId;
  final Future<bool> Function(String phone) dial;
  final Future<void> Function(Uint8List bytes, String name) share;

  @override
  State<TransferOutScreen> createState() => _TransferOutScreenState();
}

class _TransferOutScreenState extends State<TransferOutScreen> {
  final _unit = TextEditingController();
  final _companion = TextEditingController();
  final _reason = TextEditingController();
  final _key = newIdempotencyKey();
  Map<String, dynamic>? _info;
  List<Map<String, dynamic>> _staff = const [];
  int? _handoverStaffId;
  bool? _reached;
  bool _includeWishes = false, _busy = false, _submitted = false;
  String? _error;
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _health = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _unit.dispose();
    _companion.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final info = await widget.api.get('/incidents/${widget.incidentId}/transfer-out/info');
      List<Map<String, dynamic>> staff = const [];
      try {
        staff = (await widget.api.getList('/staff?status=WORKING')).cast<Map<String, dynamic>>();
      } on Exception {
        // Danh sách trống: bỏ ô nhân viên bàn giao
      }
      List<Map<String, dynamic>> health = const [];
      if (widget.residentId != null) {
        try {
          health = (await widget.api.getList(
            '/residents/${widget.residentId}/health-items',
          )).cast<Map<String, dynamic>>();
        } on Exception {
          // Không có quyền xem sức khỏe: bỏ phần dị ứng, bệnh nền
        }
      }
      if (!mounted) return;
      setState(() {
        _info = info ?? const {};
        _staff = staff;
        _health = health;
        // Gợi ý từ phiếu nguyện vọng khi điều trị: bệnh viện mong muốn điền sẵn, in kèm nguyện vọng khi có
        final hospitals = ((_info?['treatmentWish'] as Map?)?['preferredHospitals'] as List?) ?? const [];
        if (_unit.text.isEmpty && hospitals.isNotEmpty) _unit.text = '${(hospitals.first as Map)['name']}';
        _includeWishes = _hasWish;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  bool get _mustAsk => _info?['mustAskFirst'] == true;
  bool get _emergency => _info?['isEmergency'] == true;
  bool get _hasWish {
    final eol = _info?['endOfLifeWish'] as Map?;
    return _info?['treatmentWish'] != null || (eol != null && eol['notRecorded'] != true);
  }

  bool _noCompanion = false;

  /// Giờ chuyển: mặc định "ngay bây giờ"; ghi nhận sau thì chọn giờ thực tế (không ở tương lai).
  bool _pickTime = false;
  TimeOfDay? _time;

  DateTime? get _transferAt {
    if (!_pickTime || _time == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, _time!.hour, _time!.minute);
  }

  String? get _timeError {
    if (!_pickTime) return null;
    final at = _transferAt;
    if (at == null) return 'Chọn giờ chuyển';
    if (at.isAfter(DateTime.now().add(const Duration(minutes: 1)))) return 'Giờ chuyển không được ở tương lai';
    return null;
  }

  Future<void> _chooseTime() async {
    final picked = await pickTime(context, initial: _time ?? TimeOfDay.now(), helpText: 'Giờ chuyển viện');
    if (picked != null && mounted) {
      setState(() {
        _time = picked;
        _error = null;
      });
    }
  }

  /// Gợi ý theo phiếu nguyện vọng khi điều trị của cụ (người đi cùng: người nhà, nhân viên viện, tùy ca).
  String? get _companionHint => switch ((_info?['treatmentWish'] as Map?)?['accompaniedBy']) {
    'FAMILY' => 'Nguyện vọng của cụ: người nhà đi cùng',
    'FACILITY_STAFF' => 'Nguyện vọng của cụ: nhân viên viện đi cùng',
    'CASE_BY_CASE' => 'Nguyện vọng của cụ: tùy từng trường hợp',
    _ => null,
  };

  /// Tên nơi, tên người: bắt buộc, 3 đến 200 ký tự, phải có chữ (không chỉ số hay dấu).
  String? _textCheck(String raw, String label, {required String empty}) {
    final v = raw.trim();
    if (v.isEmpty) return empty;
    if (v.length < 3) return '$label quá ngắn';
    if (v.length > 200) return '$label tối đa 200 ký tự';
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(v)) return '$label phải có chữ';
    return null;
  }

  String? get _unitError => _textCheck(_unit.text, 'Nơi chuyển đến', empty: 'Nhập nơi chuyển đến');

  String? get _companionError => _noCompanion
      ? null
      : _textCheck(_companion.text, 'Người đi cùng', empty: 'Nhập người đi cùng hoặc chọn Không có');

  String? get _formError {
    final timeProblem = _timeError;
    if (timeProblem != null) return timeProblem;
    final unit = _unitError;
    if (unit != null) return unit;
    final companion = _companionError;
    if (companion != null) return companion;
    if (_staff.isNotEmpty && _handoverStaffId == null) return 'Chọn nhân viên bàn giao';
    if (_mustAsk && _reached == null) return 'Chọn đã liên hệ người nhà chưa';
    if (_mustAsk && _reached == false && !_emergency && _reason.text.trim().isEmpty) return 'Nhập lý do chưa hỏi được';
    return null;
  }

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_formError != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final summary = await widget.api.post(
        '/incidents/${widget.incidentId}/transfer-out',
        {
          'transferUnit': _unit.text.trim(),
          if (_transferAt != null) 'transferAt': _transferAt!.toUtc().toIso8601String(),
          'companion': _noCompanion ? 'Không có người đi cùng' : _companion.text.trim(),
          if (_handoverStaffId != null) 'handoverStaffId': _handoverStaffId,
          if (_mustAsk) 'requiredContactReached': _reached,
          if (_mustAsk && _reached == false && _reason.text.trim().isNotEmpty)
            'notAskedFirstReason': _reason.text.trim(),
          if (_hasWish) 'includeWishes': _includeWishes,
        },
        headers: {'Idempotency-Key': _key},
      );
      if (mounted) setState(() => _summary = summary ?? const {});
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Mất kết nối, chưa chuyển viện. Thử lại khi có mạng.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePdf() async {
    final id = _summary?['id'];
    if (id == null) return;
    setState(() => _error = null);
    try {
      final bytes = await widget.api.getBytes('/transfer-summaries/$id/document');
      await widget.share(bytes, 'phieu-chuyen-vien-$id.pdf');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Quay lại',
        icon: const Icon(LucideIcons.chevronLeft),
        onPressed: () => Navigator.of(context).pop(_summary != null),
      ),
      title: Text(_summary == null ? 'Chuyển viện' : 'Đã chuyển viện'),
    ),
    body: _info == null
        ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
        : (_summary == null ? _form(context) : _done(context)),
  );

  Widget _form(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    // Lỗi của ô nơi chuyển đến, người đi cùng, nhân viên bàn giao đã hiện ngay dưới ô nên không lặp ở cuối form.
    final fieldError =
        _timeError != null ||
        _unitError != null ||
        _companionError != null ||
        (_staff.isNotEmpty && _handoverStaffId == null);
    final error = _submitted && !fieldError ? _formError : null;
    Widget seg(String label, bool on, VoidCallback onTap) => Expanded(
      child: SizedBox(
        height: 52,
        child: on
            ? FilledButton(onPressed: onTap, child: Text(label))
            : OutlinedButton(onPressed: onTap, child: Text(label)),
      ),
    );
    final contact = _info?['primaryContact'] as Map?;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.residentName != null) Text(widget.residentName!, style: text.headlineSmall),
        Text('Từ sự cố #${widget.incidentId}', style: text.bodyMedium),
        const SizedBox(height: 12),
        _beforeTransfer(context),
        const SizedBox(height: 16),
        Text('Chuyển lúc', style: text.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Ngay bây giờ'),
              selected: !_pickTime,
              onSelected: (_) => setState(() => _pickTime = false),
            ),
            ChoiceChip(
              label: Text(_pickTime && _time != null ? 'Lúc ${_time!.format(context)}' : 'Chọn giờ khác'),
              selected: _pickTime,
              onSelected: (_) async {
                setState(() => _pickTime = true);
                if (_time == null) await _chooseTime();
              },
            ),
            if (_pickTime) TextButton(onPressed: _chooseTime, child: const Text('Đổi giờ')),
          ],
        ),
        if (_submitted && _timeError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_timeError!, style: text.bodySmall?.copyWith(color: scheme.error)),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _unit,
          decoration: InputDecoration(labelText: 'Chuyển đến (bệnh viện)', errorText: _submitted ? _unitError : null),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _companion,
          enabled: !_noCompanion,
          decoration: InputDecoration(
            labelText: 'Người đi cùng (họ tên, chức danh)',
            helperText: _companionHint,
            helperMaxLines: 2,
            errorText: _submitted ? _companionError : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _noCompanion,
          onChanged: (v) => setState(() {
            _noCompanion = v ?? false;
            _error = null;
          }),
          title: const Text('Không có người đi cùng'),
        ),
        if (_staff.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _handoverStaffId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Nhân viên bàn giao cụ (bắt buộc)',
              errorText: _submitted && _handoverStaffId == null ? 'Chọn nhân viên bàn giao' : null,
            ),
            items: [
              for (final s in _staff)
                DropdownMenuItem(value: s['id'] as int, child: Text('${s['fullName']} · ${s['position'] ?? ''}')),
            ],
            onChanged: (v) => setState(() {
              _handoverStaffId = v;
              _error = null;
            }),
          ),
        ],
        if (_mustAsk) ...[
          const SizedBox(height: 16),
          Text(
            'Phiếu điều trị yêu cầu hỏi người nhà trước${contact == null ? '' : ' (${contact['fullName']})'}. Đã liên hệ được chưa?',
            style: text.titleSmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              seg('Đã liên hệ', _reached == true, () => setState(() => _reached = true)),
              const SizedBox(width: 8),
              seg('Chưa được', _reached == false, () => setState(() => _reached = false)),
            ],
          ),
          if (contact?['phoneNumber'] != null)
            TextButton.icon(
              onPressed: () => widget.dial('${contact['phoneNumber']}'),
              icon: const Icon(LucideIcons.phone),
              label: Text('Gọi ${contact!['fullName']}'),
            ),
          if (_reached == false && !_emergency)
            TextField(
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Lý do chưa hỏi được'),
              onChanged: (_) => setState(() {}),
            ),
        ],
        if (_hasWish)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _includeWishes,
            onChanged: (v) => setState(() => _includeWishes = v ?? false),
            title: const Text('In kèm nguyện vọng điều trị trên phiếu'),
          ),
        if (error != null || _error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(error ?? _error!, style: text.bodyLarge?.copyWith(color: scheme.error)),
          ),
        const SizedBox(height: 16),
        SizedBox(
          height: 60,
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Đang gửi…' : 'Xác nhận chuyển viện'),
          ),
        ),
      ],
    );
  }

  /// "Trước khi chuyển": điều bác sĩ, điều dưỡng cần xem nhanh (dị ứng, bệnh nền, nguyện vọng, người nhà) để báo cho
  /// bệnh viện; cùng nội dung sẽ in trên phiếu tóm tắt.
  Widget _beforeTransfer(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    String names(String type) => _health
        .where((h) => h['type'] == type)
        .map((h) {
          final name = (h['allergen'] as Map?)?['name'] ?? h['freeText'] ?? '';
          final severity = h['severity'] == null ? '' : ' (${h['severity']})';
          return '$name$severity';
        })
        .where((s) => s.isNotEmpty)
        .join(' · ');
    final treatment = _info?['treatmentWish'] as Map?;
    final hospitals = ((treatment?['preferredHospitals'] as List?) ?? const [])
        .map((h) => '${(h as Map)['name']}')
        .join(', ');
    final eol = _info?['endOfLifeWish'] as Map?;
    const choices = {
      'TRANSFER_TO_HOSPITAL': 'Chuyển bệnh viện điều trị tích cực',
      'RETURN_HOME': 'Đưa về nhà',
      'STAY_PALLIATIVE': 'Ở lại viện chăm sóc giảm nhẹ',
    };
    final contact = _info?['primaryContact'] as Map?;
    Widget row(String label, String value, {bool alert = false}) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 104, child: Text(label, style: text.bodySmall)),
                Expanded(
                  child: Text(value, style: text.titleSmall?.copyWith(color: alert ? scheme.error : null)),
                ),
              ],
            ),
          );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Trước khi chuyển', style: text.titleMedium),
            if (widget.residentId != null)
              row(
                'Dị ứng',
                names('ALLERGY').isEmpty ? 'Chưa ghi nhận' : names('ALLERGY'),
                alert: names('ALLERGY').isNotEmpty,
              ),
            row('Bệnh nền', names('CHRONIC_CONDITION')),
            row('Bệnh viện mong muốn', hospitals),
            if (treatment?['askFamilyFirst'] == true)
              row('Lưu ý', 'Hỏi ý kiến gia đình trước khi đưa đi bệnh viện (nếu không phải cấp cứu)'),
            row(
              'Nguyện vọng cuối đời',
              eol == null || eol['notRecorded'] == true ? 'Chưa có' : (choices[eol['choice']] ?? '${eol['choice']}'),
            ),
            if (contact != null)
              Row(
                children: [
                  Expanded(child: row('Người liên hệ', '${contact['fullName']}')),
                  if (contact['phoneNumber'] != null)
                    TextButton.icon(
                      onPressed: () => widget.dial('${contact['phoneNumber']}'),
                      icon: const Icon(LucideIcons.phone),
                      label: const Text('Gọi'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _done(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final contact = _info?['primaryContact'] as Map?;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Icon(LucideIcons.circleCheck, size: 64, color: scheme.primary),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            '${widget.residentName ?? 'Cụ'} đã chuyển đến ${_unit.text.trim()}',
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Phiếu tóm tắt đã lập. Cùng một phiếu PDF với bản trên máy tính; in nhiều bản thì in ở máy tính.',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _sharePdf,
            icon: const Icon(LucideIcons.share2),
            label: const Text('Gửi phiếu tóm tắt (PDF)'),
          ),
        ),
        if (contact?['phoneNumber'] != null) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: OutlinedButton.icon(
              onPressed: () => widget.dial('${contact['phoneNumber']}'),
              icon: const Icon(LucideIcons.phone),
              label: Text('Gọi người nhà: ${contact!['fullName']}'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: OutlinedButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Xong')),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_error!, style: text.bodyMedium?.copyWith(color: scheme.error)),
          ),
      ],
    );
  }
}
