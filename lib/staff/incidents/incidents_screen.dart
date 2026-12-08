import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../alerts/emergency_assist_screen.dart' show dialPhone;
import 'bf06_shared.dart';
import 'follow_up_section.dart';
import 'record_incident_screen.dart';
import 'transfer_out_screen.dart';

/// Sự cố trên app nhân viên (007 T037, T042; US4, US5; FR-045, FR-047, FR-048, FR-049; BF-06). Danh sách có tên người cao
/// tuổi, loại, mức; chi tiết mở trang riêng: diễn biến và ghi nhanh một chạm, thẻ thông tin khẩn cấp (gọi người liên hệ
/// chính), Gọi 115, Chuyển viện (từ sự cố, kèm phiếu tóm tắt PDF), Đóng. Giao người, đổi mức, đính chính làm trên web.
class IncidentsScreen extends StatefulWidget {
  const IncidentsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<IncidentsScreen> createState() => _IncidentsScreenState();
}

class _IncidentsScreenState extends State<IncidentsScreen> {
  late final ResidentDirectory _dir = ResidentDirectory(widget.api);
  List<Map<String, dynamic>>? _incidents;
  Map<int, Map<String, dynamic>> _types = const {};
  final Map<int, ResidentInfo> _info = {};
  String? _error, _notice;
  bool _showClosed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_types.isEmpty) {
        _types = {for (final t in await loadIncidentTypes(widget.api)) t['id'] as int: t};
      }
      var rows = (await widget.api.getList(
        _showClosed ? '/incidents?status=CLOSED' : '/incidents?status=NEW&status=IN_PROGRESS&status=MONITORING',
      )).cast<Map<String, dynamic>>();
      if (_showClosed) {
        // Chỉ xem lại: 20 sự cố đóng gần nhất
        rows = [...rows]..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
        rows = rows.take(20).toList();
      }
      if (!mounted) return;
      setState(() {
        _incidents = rows;
        _error = null;
      });
      for (final i in rows) {
        final id = (i['content'] as Map?)?['residentId'] as int?;
        if (id != null && !_info.containsKey(id)) {
          final info = await _dir.lookup(id);
          if (info != null && mounted) setState(() => _info[id] = info);
        }
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _setClosed(bool closed) async {
    if (_showClosed == closed) return;
    setState(() {
      _showClosed = closed;
      _incidents = null;
    });
    await _load();
  }

  Future<void> _report() async {
    final saved = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => RecordIncidentScreen(api: widget.api)));
    if (saved == true && mounted) {
      setState(() => _notice = 'Đã ghi nhận sự cố.');
    }
    await _load();
  }

  Future<void> _open(Map<String, dynamic> incident) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => IncidentDetailPage(api: widget.api, incidentId: incident['id'] as int, residents: _dir),
      ),
    );
    if (!mounted) return;
    setState(() => _notice = message);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              onPressed: _report,
              icon: const Icon(LucideIcons.plus),
              label: const Text('Báo sự cố'),
            ),
          ),
          if (_notice != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_notice!, style: text.bodyLarge),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(label: const Text('Đang xử lý'), selected: !_showClosed, onSelected: (_) => _setClosed(false)),
              ChoiceChip(label: const Text('Đã đóng'), selected: _showClosed, onSelected: (_) => _setClosed(true)),
            ],
          ),
          const SizedBox(height: 12),
          if (_error != null) ...[
            Text(_error!, style: text.bodyMedium),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ] else if (_incidents == null)
            const Center(child: CircularProgressIndicator())
          else if (_incidents!.isEmpty)
            Text(_showClosed ? 'Chưa có sự cố nào đã đóng.' : 'Không có sự cố đang xử lý.', style: text.bodyLarge)
          else
            for (final i in _incidents!)
              Builder(
                builder: (context) {
                  final content = (i['content'] as Map?) ?? const {};
                  final info = _info[content['residentId']];
                  final type = _types[i['currentTypeId'] ?? content['incidentTypeId']];
                  return Card(
                    child: ListTile(
                      minTileHeight: 72,
                      leading: Icon(typeIcon(type?['code'] as String?)),
                      title: Text(
                        info == null ? (content['residentId'] == null ? 'Không gắn cụ' : 'Người cao tuổi') : info.name,
                        style: text.titleMedium,
                      ),
                      subtitle: Text(
                        [
                          if (type != null) 'Loại: ${typeShortName(type)}',
                          hhmm(content['discoveredAt'] as String?),
                          incidentStatusNames[i['status']] ?? '${i['status']}',
                        ].where((s) => s.isNotEmpty).join(' · '),
                      ),
                      trailing: LevelPill(i['level'] as String?),
                      onTap: () => _open(i),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}

/// Chi tiết một sự cố, trang riêng có nút Quay lại; trả câu báo khi đã làm lệnh thay đổi trạng thái.
class IncidentDetailPage extends StatefulWidget {
  const IncidentDetailPage({
    super.key,
    required this.api,
    required this.incidentId,
    this.residents,
    this.dial = dialPhone,
    this.autoReceive = false,
  });

  /// Mở ngay sau khi chuyển từ cảnh báo: người chuyển đang xử lý nên nhận xử lý luôn (nếu được phép).
  final bool autoReceive;

  final ApiClient api;
  final int incidentId;
  final ResidentDirectory? residents;
  final Future<bool> Function(String phone) dial;

  @override
  State<IncidentDetailPage> createState() => _IncidentDetailPageState();
}

/// Sự cố đang mở trên màn hình (đếm từng trang): hộp thoại khẩn cấp không hiện cho sự cố người dùng đang xem, ví dụ
/// sự cố vừa tự kích hoạt từ cảnh báo.
final Map<int, int> viewingIncidents = {};

class _IncidentDetailPageState extends State<IncidentDetailPage> {
  late final ResidentDirectory _dir = widget.residents ?? ResidentDirectory(widget.api);
  Map<String, dynamic>? _i;
  ResidentInfo? _info;
  Map<int, Map<String, dynamic>> _types = const {};
  List<Map<String, dynamic>> _progressionTypes = const [];
  final _keys = <String, String>{};
  Map<String, dynamic>? _call;
  String? _callResult, _error, _done;
  bool _busy = false, _autoReceived = false;

  @override
  void initState() {
    super.initState();
    viewingIncidents.update(widget.incidentId, (n) => n + 1, ifAbsent: () => 1);
    _load();
  }

  @override
  void dispose() {
    final n = (viewingIncidents[widget.incidentId] ?? 1) - 1;
    if (n <= 0) {
      viewingIncidents.remove(widget.incidentId);
    } else {
      viewingIncidents[widget.incidentId] = n;
    }
    _noteCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      if (_types.isEmpty) {
        _types = {for (final t in await loadIncidentTypes(widget.api)) t['id'] as int: t};
        _progressionTypes = (await widget.api.getList('/progression-types')).cast<Map<String, dynamic>>();
      }
      final i = await widget.api.get('/incidents/${widget.incidentId}');
      if (!mounted || i == null) return;
      setState(() => _i = i);
      if (widget.autoReceive && !_autoReceived && _commands.contains('receive')) {
        _autoReceived = true;
        unawaited(_simple('receive', 'Đã chuyển thành sự cố, bạn là người xử lý.'));
      }
      final residentId = (i['content'] as Map?)?['residentId'] as int?;
      if (_info == null && residentId != null) {
        final info = await _dir.lookup(residentId);
        if (mounted) setState(() => _info = info);
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  List<String> get _commands => ((_i?['allowedCommands'] as List?) ?? const []).cast<String>();

  Future<bool> _post(String path, Map<String, dynamic> body, String key) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(path, body, headers: {'Idempotency-Key': _keys.putIfAbsent(key, newIdempotencyKey)});
      _keys.remove(key);
      return true;
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Mất kết nối, lệnh chưa được gửi. Thử lại khi có mạng.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  int? _progressionId(String code) =>
      _progressionTypes.where((t) => t['code'] == code).map((t) => t['id'] as int).firstOrNull;

  Future<void> _quick(String code, String content) async {
    final typeId = _progressionId(code);
    if (typeId == null) return;
    if (await _post('/incidents/${widget.incidentId}/progressions', {
      'progressionTypeId': typeId,
      'content': content,
    }, 'p:$content')) {
      await _load();
    }
  }

  final _noteCtl = TextEditingController();

  String? _noteError;

  /// Diễn biến: 3 đến 500 ký tự, có chữ, không lặp một ký tự quá nhiều lần liền nhau.
  String? _noteCheck(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return 'Nhập diễn biến trước khi gửi';
    if (v.length < 3) return 'Diễn biến quá ngắn';
    if (v.length > 500) return 'Diễn biến tối đa 500 ký tự';
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(v)) return 'Diễn biến phải có chữ';
    if (RegExp(r'(.)\1{7,}', dotAll: true).hasMatch(v)) return 'Diễn biến không hợp lệ (lặp một ký tự)';
    return null;
  }

  /// Năm diễn biến mới nhất, xếp theo thời gian từ trên xuống: cũ ở trên, mới ở dưới sát ô nhập.
  List<Map<String, dynamic>> _lastFive(List<Map<String, dynamic>> all) {
    final sorted = [...all]..sort((a, b) => '${a['occurredAt']}'.compareTo('${b['occurredAt']}'));
    return sorted.length > 5 ? sorted.sublist(sorted.length - 5) : sorted;
  }

  Future<void> _sendNote() async {
    final content = _noteCtl.text.trim();
    final problem = _noteCheck(content);
    if (problem != null) {
      setState(() => _noteError = problem);
      return;
    }
    setState(() => _noteError = null);
    _noteCtl.clear();
    await _quick('OTHER_ACTION', content);
  }

  // Diễn biến nhóm đánh giá: Chuyển theo dõi cần một diễn biến đánh giá và một diễn biến xử lý (BR-M05-20).
  Future<void> _assess() async {
    final content = await askText(context, title: 'Ghi đánh giá', label: 'Thấy gì: chỉ số, tình trạng');
    if (content != null) await _quick('OTHER_ASSESSMENT', content);
  }

  Future<void> _close() async {
    final resolution = await askText(context, title: 'Đóng sự cố', label: 'Kết quả xử lý', action: 'Đóng sự cố');
    if (resolution == null || !mounted) return;
    if (await _post('/incidents/${widget.incidentId}/close', {'resolution': resolution}, 'close') && mounted) {
      Navigator.of(context).pop('Đã đóng sự cố.');
    }
  }

  Future<void> _simple(String command, String done, [Map<String, dynamic> body = const {}]) async {
    if (await _post('/incidents/${widget.incidentId}/$command', body, command)) {
      setState(() => _done = done);
      await _load();
    }
  }

  Future<void> _reopen() async {
    final reason = await askText(context, title: 'Mở lại xử lý', label: 'Lý do', action: 'Mở lại');
    if (reason != null) await _simple('reopen', 'Đã mở lại xử lý.', {'reason': reason});
  }

  Future<void> _transfer() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TransferOutScreen(
          api: widget.api,
          incidentId: widget.incidentId,
          residentName: _info?.name,
          residentId: (_i?['content'] as Map?)?['residentId'] as int?,
        ),
      ),
    );
    if (done == true && mounted) {
      setState(() => _done = 'Đã chuyển viện.');
      await _load();
    }
  }

  Future<void> _call115() async {
    if (_call == null) {
      try {
        final call = await widget.api.post(
          '/incidents/${widget.incidentId}/call-115',
          {},
          headers: {'Idempotency-Key': _keys.putIfAbsent('call-115', newIdempotencyKey)},
        );
        if (mounted) setState(() => _call = call);
      } catch (_) {
        // Không ghi được lượt gọi vẫn quay số
      }
    }
    await widget.dial('115');
  }

  Future<void> _callResultTap(String result) async {
    final id = _call?['id'];
    if (id == null) return;
    try {
      await widget.api.post('/call-115-attempts/$id/result', {'result': result});
      if (mounted) setState(() => _callResult = result);
      await _load();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  void _openCard() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _EmergencyCardSheet(api: widget.api, incidentId: widget.incidentId, dial: widget.dial),
  );

  @override
  Widget build(BuildContext context) {
    final i = _i;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () => Navigator.of(context).pop(_done),
        ),
        title: Text('Sự cố #${widget.incidentId}'),
      ),
      body: i == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : RefreshIndicator(onRefresh: _load, child: _body(context, i)),
    );
  }

  Widget _body(BuildContext context, Map<String, dynamic> i) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final content = (i['content'] as Map?) ?? const {};
    final type = _types[i['currentTypeId'] ?? content['incidentTypeId']];
    final progressions = ((i['progressions'] as List?) ?? const []).cast<Map<String, dynamic>>();
    // Sự cố đã có lượt gọi 115 được (kể cả lượt ghi từ cảnh báo trước khi chuyển sự cố)
    final calledBefore = progressions.any(
      (p) => p['typeCode'] == 'CALL_EMERGENCY' && '${p['content'] ?? ''}'.contains('Đã gọi được'),
    );
    final c = _commands;
    final open = i['status'] != 'CLOSED' && i['status'] != 'VOIDED';
    final critical = i['level'] == 'CRITICAL' || i['wasEmergency'] == true;
    final transferred =
        progressions.any((p) => p['typeCode'] == 'TRANSFERRED_OUT') &&
        !progressions.any((p) => p['typeCode'] == 'RETURNED_FROM_HOSPITAL');
    String pName(Object? id) =>
        _progressionTypes.where((t) => t['id'] == id).map((t) => '${t['name']}').firstOrNull ?? 'Diễn biến';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _info?.name ?? (content['residentId'] == null ? 'Không gắn cụ' : 'Người cao tuổi'),
                  style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (_info?.place.isNotEmpty ?? false) Text(_info!.place, style: text.bodyLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    LevelPill(i['level'] as String?),
                    Text(incidentStatusNames[i['status']] ?? '${i['status']}', style: text.titleSmall),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    if (type != null) typeShortName(type),
                    hhmm(content['discoveredAt'] as String?),
                    if (i['assignee'] != null) 'phụ trách ${i['assignee']}',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: text.bodyMedium,
                ),
                if ('${content['description'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('${content['description']}', style: text.bodyLarge),
                ],
              ],
            ),
          ),
        ),
        if (transferred) ...[
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(10)),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Cụ đang ở bệnh viện. Khi cụ về, trưởng tầng ghi nhận ở hồ sơ cụ; không cần mở lại sự cố.'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Diễn biến', style: text.titleMedium),
                const SizedBox(height: 4),
                // FR-041: mô tả luôn bắt buộc khi ghi, không có mô tả nghĩa là máy chủ đã ẩn phần sức khỏe
                if (content['residentId'] != null && content['description'] == null)
                  Text('Chỉ người chăm sóc được xem.', style: text.bodyMedium)
                else if (progressions.isEmpty)
                  Text('Chưa ghi diễn biến.', style: text.bodyMedium),
                for (final p in _lastFive(progressions))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 52, child: Text(hhmm(p['occurredAt'] as String?), style: text.bodyMedium)),
                        Expanded(
                          child: Text(
                            // Ghi nhanh, ghi chú: chỉ hiện nội dung, bỏ tên loại (khỏi lặp "Sơ cứu… · Đã sơ cứu…")
                            const {
                                      'OTHER_ACTION',
                                      'OTHER_ASSESSMENT',
                                      'FIRST_AID',
                                      'CALL_SUPPORT',
                                    }.contains(p['typeCode']) &&
                                    '${p['content'] ?? ''}'.isNotEmpty
                                ? '${p['content']}'
                                : '${pName(p['progressionTypeId'])}${'${p['content'] ?? ''}'.isEmpty ? '' : ' · ${p['content']}'}',
                            style: text.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (open && c.contains('progressions')) ...[
                  const SizedBox(height: 8),
                  // Ô ghi diễn biến hiện sẵn, không phải bấm thêm nút Ghi chú
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _noteCtl,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 2000,
                          onChanged: (_) => _noteError == null ? null : setState(() => _noteError = null),
                          decoration: InputDecoration(
                            hintText: 'Ghi diễn biến…',
                            counterText: '',
                            errorText: _noteError,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 56,
                        child: FilledButton(onPressed: _busy ? null : _sendNote, child: const Text('Gửi')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [ActionChip(label: const Text('Đánh giá…'), onPressed: _busy ? null : _assess)],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_done != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_done!, style: text.titleSmall),
            ),
          ),
        if (content['residentId'] != null)
          FollowUpSection(
            api: widget.api,
            incidentId: widget.incidentId,
            residentId: content['residentId'] as int,
            open: open,
          ),
        // Một nút chính: chưa tiếp nhận thì Tiếp nhận, sau đó mới tới Chuyển viện
        if (open && c.contains('receive')) _primary('Tiếp nhận xử lý', () => _simple('receive', 'Đã tiếp nhận.')),
        if (open && c.contains('transfer-out') && !transferred)
          c.contains('receive') ? _secondary('Chuyển viện', _transfer) : _primary('Chuyển viện', _transfer),
        if (open && critical && !transferred) ...[
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error, width: 1.5),
              ),
              onPressed: _call115,
              icon: const Icon(LucideIcons.phone),
              label: Text(calledBefore ? 'Gọi lại cấp cứu 115' : 'Gọi cấp cứu 115'),
            ),
          ),
          // Lần đầu: hỏi kết quả bằng hai nút to. Gọi lại: vẫn ghi lượt mới, kết quả chỉ là dòng nhỏ bỏ qua được
          if (_call != null && _callResult == null && !calledBefore) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(onPressed: () => _callResultTap('CONNECTED'), child: const Text('Đã gọi được')),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _callResultTap('NOT_CONNECTED'),
                    child: const Text('Không gọi được'),
                  ),
                ),
              ],
            ),
          ] else if (_call != null && _callResult == null) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Đã ghi lượt gọi lại. Kết quả?', style: text.bodyMedium),
                TextButton(onPressed: () => _callResultTap('CONNECTED'), child: const Text('Gọi được')),
                TextButton(onPressed: () => _callResultTap('NOT_CONNECTED'), child: const Text('Không được')),
              ],
            ),
          ],
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            if (critical) Expanded(child: _secondary('Thông tin cấp cứu', _openCard)),
            if (critical && open && c.contains('close')) const SizedBox(width: 8),
            if (open && c.contains('close')) Expanded(child: _secondary('Đóng sự cố', _close)),
          ],
        ),
        if (open && c.contains('move-to-monitoring'))
          TextButton(
            onPressed: _busy ? null : () => _simple('move-to-monitoring', 'Đã chuyển sang theo dõi.'),
            child: const Text('Chuyển sang theo dõi'),
          ),
        if (c.contains('reopen')) TextButton(onPressed: _busy ? null : _reopen, child: const Text('Mở lại xử lý')),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: text.bodyLarge?.copyWith(color: scheme.error)),
            ),
          ),
      ],
    );
  }

  Widget _primary(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      height: 56,
      child: FilledButton(onPressed: _busy ? null : onPressed, child: Text(label)),
    ),
  );

  Widget _secondary(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      height: 52,
      child: OutlinedButton(onPressed: _busy ? null : onPressed, child: Text(label)),
    ),
  );
}

/// Thẻ thông tin khẩn cấp (BR-M05-13): dị ứng, thuốc, bệnh nền, nguyện vọng cuối đời (xác nhận đã xem), gọi người liên
/// hệ chính. Chỉ có khi sự cố đã kích hoạt khẩn cấp; người không có quyền xem sức khỏe chỉ thấy nhận dạng.
class _EmergencyCardSheet extends StatefulWidget {
  const _EmergencyCardSheet({required this.api, required this.incidentId, required this.dial});
  final ApiClient api;
  final int incidentId;
  final Future<bool> Function(String phone) dial;

  @override
  State<_EmergencyCardSheet> createState() => _EmergencyCardSheetState();
}

const _wishChoices = {
  'TRANSFER_TO_HOSPITAL': 'Chuyển bệnh viện điều trị tích cực',
  'RETURN_HOME': 'Đưa về nhà',
  'STAY_PALLIATIVE': 'Ở lại viện chăm sóc giảm nhẹ',
};

class _EmergencyCardSheetState extends State<_EmergencyCardSheet> {
  Map<String, dynamic>? _card;
  String? _error, _done;
  // Bệnh viện mong muốn theo nguyện vọng khi điều trị: chỉ để tham khảo
  List<String> _hospitals = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadHospitals() async {
    // Không được xem hoặc lỗi thì không có dòng này, thẻ vẫn dùng được
    try {
      final info = await widget.api.get('/incidents/${widget.incidentId}/transfer-out/info');
      final list = ((info?['treatmentWish'] as Map?)?['preferredHospitals'] as List?) ?? const [];
      if (mounted) setState(() => _hospitals = [for (final h in list) '${(h as Map)['name']}']);
    } on Exception {
      return;
    }
  }

  Future<void> _load() async {
    try {
      final card = await widget.api.get('/incidents/${widget.incidentId}/emergency-card');
      if (mounted) setState(() => _card = card);
      unawaited(_loadHospitals());
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Mất kết nối, chưa mở được thông tin cấp cứu.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _confirmWish() async {
    try {
      await widget.api.post(
        '/incidents/${widget.incidentId}/confirm-wish-check',
        {},
        headers: {'Idempotency-Key': newIdempotencyKey()},
      );
      if (mounted) setState(() => _done = 'Đã ghi: đã xem nguyện vọng.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  String _items(String key) => ((_card?[key] as List?) ?? const [])
      .map((e) {
        if (e is! Map) return '$e';
        return '${e['name'] ?? e['substanceName'] ?? e['medicationName'] ?? e['title'] ?? e['description'] ?? ''}';
      })
      .where((s) => s.isNotEmpty)
      .join(' · ');

  /// Mục không có dữ liệu không được ghi "Chưa ghi nhận": nguồn lỗi hoặc người xem không có quyền khác với cụ không có.
  String _section(String key) {
    if (((_card?['unavailable'] as List?) ?? const []).contains(key)) return 'Không tải được, xem hồ sơ';
    if (_card?[key] == null) return 'Bạn không được xem mục này';
    final items = _items(key);
    return items.isEmpty ? 'Chưa ghi nhận' : items;
  }

  /// Giờ chụp thẻ theo giờ Việt Nam.
  String _snapshot(String iso) {
    final t = DateTime.parse(iso).toUtc().add(const Duration(hours: 7));
    return '${hhmm(iso)} ${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final card = _card;
    if (card == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!, style: text.bodyLarge)),
      );
    }
    final id = (card['identification'] as Map?) ?? const {};
    final wish = card['endOfLifeWish'] as Map?;
    final contact = card['primaryContact'] as Map?;
    Widget row(String label, String value, {bool alert = false}) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 96, child: Text(label, style: text.bodySmall)),
                Expanded(
                  child: Text(value, style: text.titleSmall?.copyWith(color: alert ? scheme.error : null)),
                ),
              ],
            ),
          );
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        Text('Thông tin cấp cứu', style: text.titleLarge),
        Text('${id['fullName'] ?? ''}${id['roomBed'] != null ? ' · ${id['roomBed']}' : ''}', style: text.titleMedium),
        if (card['snapshotAt'] != null)
          Text(
            'Thông tin chụp lúc ${_snapshot(card['snapshotAt'] as String)}; thuốc, dị ứng sau đó có thể đã đổi.',
            style: text.bodySmall,
          ),
        const SizedBox(height: 8),
        row('Dị ứng', _section('allergies'), alert: _items('allergies').isNotEmpty),
        row('Thuốc đang dùng', _section('currentMedications')),
        row('Bệnh nền', _section('chronicConditions')),
        if (card['careNotes'] != null) row('Ghi chú', '${card['careNotes']}'),
        if (wish != null) ...[
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Nguyện vọng cuối đời', style: text.bodySmall),
                  Text(
                    wish['notRecorded'] == true
                        ? 'Chưa có nguyện vọng'
                        : (_wishChoices[wish['choice']] ?? '${wish['choice'] ?? 'Đã ghi'}'),
                    style: text.titleMedium,
                  ),
                  if (wish['firstContact'] != null)
                    Text('Liên hệ trước: ${wish['firstContact']}', style: text.titleSmall),
                  if (wish['note'] != null) Text('${wish['note']}', style: text.bodyMedium),
                  if (wish['notRecorded'] != true) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _done == null ? _confirmWish : null,
                      child: const Text('Tôi đã xem nguyện vọng'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (_hospitals.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Cụ muốn đến (tham khảo, không bắt buộc)', style: text.bodySmall),
          Text(_hospitals.join('; '), style: text.titleSmall),
        ],
        if (contact != null) ...[
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 56,
            title: Text('${contact['fullName']}', style: text.titleMedium),
            subtitle: const Text('Người liên hệ chính'),
            trailing: contact['phoneNumber'] == null
                ? null
                : FilledButton.icon(
                    onPressed: () => widget.dial('${contact['phoneNumber']}'),
                    icon: const Icon(LucideIcons.phone),
                    label: const Text('Gọi'),
                  ),
          ),
        ],
        if (_done != null) Text(_done!, style: text.titleSmall),
        if (_error != null) Text(_error!, style: text.bodyMedium?.copyWith(color: scheme.error)),
      ],
    );
  }
}
