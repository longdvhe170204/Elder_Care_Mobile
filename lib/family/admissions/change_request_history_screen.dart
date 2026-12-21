import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/notifications/notification_api.dart' show newIdempotencyKey;
import '../../common/theme/app_theme.dart' show Tones;
import '../balance/family_documents_screen.dart' show FileSharer, shareFile;
import 'arrival_schedule_text.dart';

const _changeTypes = {
  'RESIDENCE_TYPE': 'Loại lưu trú',
  'CARE_LEVEL': 'Mức chăm sóc',
  'SERVICE': 'Dịch vụ',
  'DURATION': 'Ngày kết thúc',
  'BED': 'Loại phòng',
  'ARRIVAL_SCHEDULE': 'Lịch đến',
};
const _careLevels = {'BASIC': 'Cơ bản', 'REGULAR': 'Thường xuyên', 'SPECIAL': 'Đặc biệt'};
const _residenceTypes = {
  'LONG_TERM_RESIDENTIAL': 'Nội trú dài hạn',
  'SHORT_TERM_RESIDENTIAL': 'Nội trú ngắn ngày',
  'DAY_CARE': 'Bán trú',
};

/// Hỏi lý do hủy đề nghị; trả lý do khi người dùng xác nhận.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog();

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  final _reason = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String? get _error {
    final r = _reason.text.trim();
    if (r.isEmpty) return 'Nhập lý do hủy';
    if (r.length < 5) return 'Lý do quá ngắn';
    return null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Hủy đề nghị?'),
    content: TextField(
      controller: _reason,
      autofocus: true,
      maxLength: 500,
      minLines: 2,
      maxLines: 4,
      decoration: InputDecoration(labelText: 'Lý do hủy', errorText: _submitted ? _error : null),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Không')),
      FilledButton(
        onPressed: () {
          setState(() => _submitted = true);
          if (_error == null) Navigator.of(context).pop(_reason.text.trim());
        },
        child: const Text('Hủy đề nghị'),
      ),
    ],
  );
}

class ChangeRequestHistory extends StatefulWidget {
  const ChangeRequestHistory({super.key, required this.api, required this.residentId, this.share = shareFile});

  final ApiClient api;
  final int residentId;
  final FileSharer share;

  @override
  State<ChangeRequestHistory> createState() => _ChangeRequestHistoryState();
}

class _ChangeRequestHistoryState extends State<ChangeRequestHistory> {
  // Đề nghị đã kết thúc, hiện ở tab "Đã xong"
  static const _finished = {'APPLIED', 'APPLY_FAILED', 'REJECTED', 'CANCELLED', 'SUPERSEDED'};

  List<Map<String, dynamic>>? _items;

  /// Đề nghị người xem được hủy (Nháp, Chờ duyệt, do chính mình gửi; backend trả `cancel` trong `allowedCommands`) kèm ETag
  /// để gửi `If-Match`.
  final Map<int, String> _cancellable = {};
  // Tên dịch vụ, loại phòng để hiện giá trị đề nghị trên thẻ
  final Map<int, String> _serviceNames = {};
  final Map<int, String> _roomTypeNames = {};
  bool _showDone = false;
  bool _busy = false;
  String? _error;
  int? _opening;

  /// Bản scan phụ lục đã ký (PDF, JPG hoặc PNG) mở bằng bảng chia sẻ như bản hợp đồng (Q-558).
  Future<void> _openSigned(Map<String, dynamic> r) async {
    final fileId = (r['addendum'] as Map<String, dynamic>)['signedFileId'] as int;
    setState(() => _opening = fileId);
    try {
      final bytes = await widget.api.getBytes('/files/$fileId');
      final (ext, mime) = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
          ? ('png', 'image/png')
          : bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8
          ? ('jpg', 'image/jpeg')
          : ('pdf', 'application/pdf');
      final no = (r['addendum'] as Map<String, dynamic>)['addendumNo'];
      await widget.share(bytes, 'phu-luc-${no ?? r['approvalRequestId']}.$ext', mime);
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(backendMessage(e))));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final body = await widget.api.get('/family-portal/residents/${widget.residentId}/contract');
      final contracts = ((body?['contracts'] as List?) ?? const []).cast<Map<String, dynamic>>();
      final items = <Map<String, dynamic>>[];
      for (final c in contracts) {
        final rows = await widget.api.getList('/residency-change-requests?contractId=${c['id']}');
        items.addAll(rows.cast<Map<String, dynamic>>());
        final cid = c['id'];
        final used = rows.cast<Map<String, dynamic>>().expand((r) => (r['changeTypes'] as List?) ?? const []).toSet();
        try {
          if (used.contains('SERVICE')) {
            final options = await widget.api.getList('/residency-change-requests/service-options?contractId=$cid');
            for (final o in options.cast<Map<String, dynamic>>()) {
              _serviceNames[o['serviceId'] as int] = o['name'] as String;
            }
          }
          if (used.contains('BED')) {
            final options = await widget.api.getList('/residency-change-requests/room-type-options?contractId=$cid');
            for (final o in options.cast<Map<String, dynamic>>()) {
              _roomTypeNames[o['roomTypeId'] as int] = o['name'] as String;
            }
          }
        } on Exception {
          // không có tên thì chỉ hiện loại thay đổi
        }
      }
      items.sort((a, b) => (b['approvalRequestId'] as int).compareTo(a['approvalRequestId'] as int));
      // Quyền hủy theo backend (000 allowedCommands); lỗi khi tra thì chỉ không hiện nút
      final cancellable = <int, String>{};
      for (final r in items.where((r) => r['status'] == 'DRAFT' || r['status'] == 'PENDING_APPROVAL')) {
        final id = r['approvalRequestId'] as int;
        try {
          final res = await widget.api.requestResponse('GET', '/approval-requests/$id');
          final commands = ((res.body as Map<String, dynamic>?)?['allowedCommands'] as List?) ?? const [];
          final etag = res.headers['etag'];
          if (commands.contains('cancel') && etag != null) cancellable[id] = etag;
        } on Exception {
          // bỏ qua
        }
      }
      if (mounted) {
        setState(() {
          _items = items;
          _cancellable
            ..clear()
            ..addAll(cancellable);
        });
      }
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Cần có mạng để xem yêu cầu đã gửi. Kiểm tra kết nối rồi thử lại.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  /// Hủy đề nghị (BF-08 bước 7): bắt buộc lý do; `POST /approval-requests/{id}/cancel` kèm `If-Match`.
  Future<void> _cancel(int id) async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _CancelDialog());
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await widget.api.post(
        '/approval-requests/$id/cancel',
        {'reason': reason},
        headers: {'If-Match': _cancellable[id]!, 'Idempotency-Key': newIdempotencyKey()},
      );
      messenger?.showSnackBar(const SnackBar(content: Text('Đã hủy đề nghị')));
    } on ApiUnreachable {
      messenger?.showSnackBar(const SnackBar(content: Text('Cần có mạng để hủy đề nghị. Thử lại sau.')));
    } on Exception catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(backendMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  static String _date(Object? iso) {
    final d = iso is String ? DateTime.tryParse(iso) : null;
    if (d == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}';
  }

  /// Loại phòng kèm vị trí giường mới (khi yêu cầu đã duyệt) để người đại diện biết đi thăm.
  String _bedText(String type, Map<String, dynamic> r, Map<String, dynamic>? value) {
    final base = _newValue(type, value);
    final where = r['newBedLocation'];
    if (type != 'BED' || where is! String || where.isEmpty) return base;
    return base.isEmpty || base == 'đổi phòng' ? where : '$base, $where';
  }

  String _newValue(String type, Map<String, dynamic>? value) {
    switch (type) {
      case 'CARE_LEVEL':
        return _careLevels[value?['careLevel']] ?? '';
      case 'RESIDENCE_TYPE':
        return _residenceTypes[value?['residenceType']] ?? '';
      case 'DURATION':
        final end = value?['endDate'];
        return end is String && DateTime.tryParse(end) != null ? 'đến ${_date(end)}' : '';
      case 'ARRIVAL_SCHEDULE':
        return arrivalScheduleText(value?['arrivalSchedule']);
      case 'SERVICE':
        final lines = ((value?['services'] as List?) ?? const []).cast<Map<String, dynamic>>();
        String names(String action) => lines
            .where((s) => s['action'] == action)
            .map((s) => _serviceNames[s['serviceId']])
            .whereType<String>()
            .join(', ');
        return [
          if (names('ADD').isNotEmpty) 'thêm ${names('ADD')}',
          if (names('REMOVE').isNotEmpty) 'bớt ${names('REMOVE')}',
        ].join('; ');
      case 'BED':
        // Hành chính chọn giường (Q-548); người đại diện không đọc được tên giường
        return _roomTypeNames[value?['preferredRoomTypeId']] ?? (value?['newBedId'] != null ? 'đổi phòng' : '');
      default:
        return '';
    }
  }

  /// Trạng thái hiển thị cho người thân (D chốt 2026-12-20): không hiện các bước nội bộ của viện, chỉ tách "Chờ bạn đến
  /// ký" vì đó là việc của người đại diện.
  static String status(Map<String, dynamic> r) {
    final addendum = r['addendum'] as Map<String, dynamic>?;
    switch (r['status']) {
      case 'DRAFT':
      case 'PENDING_APPROVAL':
        return 'Đang xử lý';
      case 'APPROVED':
        return addendum?['status'] == 'PENDING_SIGNATURE' ? 'Chờ bạn đến ký' : 'Chờ áp dụng';
      case 'APPLIED':
        return 'Thành công';
      case 'APPLY_FAILED':
      case 'REJECTED':
        return 'Không thành công';
      case 'CANCELLED':
        return 'Đã hủy';
      case 'SUPERSEDED':
        return 'Được thay thế bằng yêu cầu mới';
      default:
        return '${r['status']}';
    }
  }

  /// Màu và biểu tượng của trạng thái (DESIGN.md 3.5): thành công xanh lá, không thành công đỏ, chờ bạn ký vàng, đã hủy xám.
  static (Color, IconData) _statusStyle(BuildContext context, Map<String, dynamic> r) {
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final addendum = r['addendum'] as Map<String, dynamic>?;
    return switch (r['status']) {
      'APPLIED' => (tones.settledInk, Icons.check_circle_outline),
      'APPLY_FAILED' || 'REJECTED' => (scheme.error, Icons.error_outline),
      'APPROVED' when addendum?['status'] == 'PENDING_SIGNATURE' => (tones.attentionInk, Icons.edit_note_outlined),
      'APPROVED' => (tones.occupiedInk, Icons.schedule_outlined),
      'CANCELLED' => (scheme.error, Icons.cancel_outlined),
      'SUPERSEDED' => (scheme.onSurfaceVariant, Icons.cancel_outlined),
      _ => (scheme.secondary, Icons.hourglass_empty_outlined),
    };
  }

  /// Dòng "Nhãn: giá trị": nhãn trước dấu hai chấm tô đậm, màu chữ chính.
  static Widget _labeled(BuildContext context, String label, String value, {TextStyle? style}) {
    final base = style ?? Theme.of(context).textTheme.bodyMedium!;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label:',
            style: base.copyWith(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface),
          ),
          TextSpan(text: value.isEmpty ? '' : ' $value'),
        ],
      ),
      style: base,
    );
  }

  /// Dòng kèm trạng thái: ngày hẹn ký (Q-559), ngày hiệu lực, lý do không thành công.
  static String? statusDetail(Map<String, dynamic> r) {
    final addendum = r['addendum'] as Map<String, dynamic>?;
    final effective = _date(addendum?['effectiveDate'] ?? r['requestedEffectiveDate']);
    switch (r['status']) {
      case 'APPROVED':
        if (addendum?['status'] != 'PENDING_SIGNATURE') return 'Hiệu lực từ $effective';
        final appointment = addendum?['signingAppointmentDate'];
        return appointment == null
            ? 'Viện sẽ hẹn ngày ký phụ lục'
            : 'Hẹn ký phụ lục tại viện ngày ${_date(appointment)}';
      case 'APPLIED':
        return 'Áp dụng từ $effective';
      case 'APPLY_FAILED':
        return 'Liên hệ Hành chính của viện';
      case 'REJECTED':
        final reason = r['returnReason'];
        return reason is String && reason.isNotEmpty ? 'Viện từ chối: $reason' : null;
      case 'CANCELLED':
        // Lý do hủy do Hành chính ghi (vd. không có phòng trống); đề nghị đổi mức đã thống nhất giữ mức có câu riêng
        final why = r['returnReason'];
        return decisionText(r) == null && why is String && why.isNotEmpty ? 'Lý do hủy: $why' : null;
      default:
        return null;
    }
  }

  /// Q-565: quyết định Bác sĩ đã ghi sau khi trao đổi với người đại diện (mức đánh giá khác mức đề nghị)
  static String? decisionText(Map<String, dynamic> r) {
    final decision = r['careLevelDecision'] as Map<String, dynamic>?;
    final assessed = _careLevels[(r['assessedCareLevel'] as Map<String, dynamic>?)?['careLevel']];
    // Q-571: yêu cầu chỉ đổi mức mà hai bên thống nhất giữ mức hiện tại thì đã hủy
    final current = _careLevels[(r['previousValue'] as Map<String, dynamic>?)?['careLevel']];
    if (decision == null &&
        r['status'] == 'CANCELLED' &&
        r['careLevelReview'] == 'AWAITING_FAMILY_DECISION' &&
        assessed != null &&
        assessed == current) {
      final wanted = _careLevels[(r['newValue'] as Map<String, dynamic>?)?['careLevel']];
      return 'Sau khi trao đổi với Bác sĩ, bạn thống nhất giữ mức chăm sóc hiện tại ($assessed), '
          '${wanted == null ? 'không đổi mức' : 'không đổi sang mức $wanted đã đề nghị'} nên đề nghị này đã hủy.';
    }
    if (decision == null || assessed == null) return null;
    if (decision['decision'] == 'FOLLOW_ASSESSMENT') {
      // Q-571: mức chốt trùng mức hợp đồng thì phần đổi mức đã bị gỡ khỏi đề nghị
      final types = r['changeTypes'] as List<dynamic>?;
      if (types != null && !types.contains('CARE_LEVEL')) {
        return 'Bạn giữ mức chăm sóc $assessed, không đổi mức; các thay đổi khác vẫn được xử lý.';
      }
      final first = _careLevels[decision['requestedCareLevel']];
      return first == null
          ? 'Sau khi trao đổi với Bác sĩ, bạn chốt mức chăm sóc $assessed.'
          : 'Sau khi trao đổi với Bác sĩ, bạn chốt mức chăm sóc $assessed thay cho mức $first đã đề nghị.';
    }
    final wanted = _careLevels[(r['newValue'] as Map<String, dynamic>?)?['careLevel']] ?? '';
    return 'Sau khi trao đổi với Bác sĩ, bạn giữ mức $wanted đã đề nghị.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_error!, style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ],
        ),
      );
    }
    final all = _items;
    if (all == null) return const Center(child: CircularProgressIndicator());
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Bạn chưa gửi đề nghị điều chỉnh hợp đồng nào.', style: text.bodyMedium),
      );
    }
    final active = all.where((r) => !_finished.contains(r['status'])).toList();
    final done = all.where((r) => _finished.contains(r['status'])).toList();
    final items = _showDone ? done : active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text('Đang xử lý (${active.length})')),
              ButtonSegment(value: true, label: Text('Đã xong (${done.length})')),
            ],
            selected: {_showDone},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _showDone = s.single),
          ),
        ),
        Expanded(child: _list(context, items)),
      ],
    );
  }

  Widget _list(BuildContext context, List<Map<String, dynamic>> items) {
    final text = Theme.of(context).textTheme;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              _showDone ? 'Chưa có đề nghị nào đã xong.' : 'Không có đề nghị nào đang xử lý.',
              style: text.bodyMedium,
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final r = items[i];
          final types = ((r['changeTypes'] as List?) ?? const []).cast<String>();
          final newValue = r['newValue'] as Map<String, dynamic>?;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final t in types)
                    _labeled(context, _changeTypes[t] ?? t, _bedText(t, r, newValue), style: text.titleSmall),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (context) {
                      final (color, icon) = _statusStyle(context, r);
                      return Row(
                        children: [
                          Icon(icon, size: 20, color: color),
                          const SizedBox(width: 6),
                          Text(
                            status(r),
                            style: text.titleSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
                          ),
                        ],
                      );
                    },
                  ),
                  if (statusDetail(r) case final detail?) ...[
                    const SizedBox(height: 4),
                    Text(detail, style: text.bodyMedium),
                  ],
                  if (decisionText(r) case final decided?) ...[
                    const SizedBox(height: 4),
                    Text(
                      decided,
                      style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                  const Divider(height: 24),
                  _labeled(
                    context,
                    'Ngày hiệu lực mong muốn',
                    _date(r['requestedEffectiveDate']),
                    style: text.bodyMedium,
                  ),
                  if (r['reason'] is String) ...[
                    const SizedBox(height: 2),
                    _labeled(context, 'Lý do', '${r['reason']}', style: text.bodyMedium),
                  ],
                  // Q-562: chỉ khi đã ký mới xem được phụ lục
                  if ((r['addendum'] as Map<String, dynamic>?)?['signedFileId'] is int) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _opening != null ? null : () => _openSigned(r),
                        icon: const Icon(Icons.description_outlined),
                        label: const Text('Xem phụ lục đã ký'),
                      ),
                    ),
                  ],
                  if (r['careLevelReview'] == 'AWAITING_FAMILY_DECISION' &&
                      _cancellable.containsKey(r['approvalRequestId'])) ...[
                    const SizedBox(height: 8),
                    // Q-565: Bác sĩ trao đổi với gia đình rồi ghi quyết định; gia đình không tự bấm tiếp tục
                    Text('Bác sĩ đang ghi mức chăm sóc đã trao đổi với bạn.', style: text.bodySmall),
                  ],
                  if (_cancellable.containsKey(r['approvalRequestId'])) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                        onPressed: _busy ? null : () => _cancel(r['approvalRequestId'] as int),
                        icon: const Icon(Icons.close),
                        label: const Text('Hủy đề nghị'),
                      ),
                    ),
                  ],
                  // Đã duyệt chỉ người duyệt hủy (BF-08 bước 7)
                  if (r['status'] == 'APPROVED') ...[
                    const SizedBox(height: 8),
                    Text('Muốn hủy, vui lòng liên hệ Hành chính của viện.', style: text.bodySmall),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Đích khi mở thông báo về yêu cầu điều chỉnh hợp đồng (004 M3: `RESIDENCY_CHANGE_SUBMITTED`, `RESIDENCY_CHANGE_OUTCOME`,
/// `ADDENDUM_APPLIED`, nguồn `M02.RESIDENCY_CHANGE`). Thông báo không mang mã người cao tuổi nên tra danh sách người thân
/// đại diện (`GET /residents`): một người thì mở thẳng lịch sử đề nghị, nhiều người thì chọn người. Chỉ trực tuyến.
class ChangeRequestHistoryFromNotice extends StatefulWidget {
  const ChangeRequestHistoryFromNotice({super.key, required this.api});

  final ApiClient api;

  @override
  State<ChangeRequestHistoryFromNotice> createState() => _ChangeRequestHistoryFromNoticeState();
}

class _ChangeRequestHistoryFromNoticeState extends State<ChangeRequestHistoryFromNotice> {
  List<Map<String, dynamic>>? _residents;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final page = await widget.api.get('/residents');
      final items = ((page?['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
      if (mounted) setState(() => _residents = items);
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Cần có mạng để xem đề nghị. Kiểm tra kết nối rồi thử lại.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  static String _name(Map<String, dynamic> r) =>
      ((r['personalInfo'] as Map<String, dynamic>?)?['fullName'] as String?) ?? 'Người thân của bạn';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final residents = _residents;
    Widget body;
    if (_error != null) {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_error!, style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ],
        ),
      );
    } else if (residents == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (residents.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Chưa có người cao tuổi nào để xem đề nghị.', style: text.bodyMedium),
      );
    } else if (residents.length == 1) {
      body = ChangeRequestHistory(api: widget.api, residentId: residents.single['id'] as int);
    } else {
      body = ListView(
        children: [
          for (final r in residents)
            ListTile(
              title: Text(_name(r)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(_name(r))),
                    body: ChangeRequestHistory(api: widget.api, residentId: r['id'] as int),
                  ),
                ),
              ),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Đề nghị đã gửi')),
      body: body,
    );
  }
}
