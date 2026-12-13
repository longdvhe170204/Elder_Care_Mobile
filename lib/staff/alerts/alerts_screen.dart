import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/maps/place_map_screen.dart';
import '../care_tasks/care_result_form.dart';
import '../incidents/bf06_shared.dart';
import '../incidents/incidents_screen.dart' show IncidentDetailPage;
import 'alert_labels.dart';
import 'emergency_assist_screen.dart' show EmergencyAssistScreen, dialPhone;
import 'overdue_task_close.dart';

/// Cảnh báo trên app nhân viên (007 T031; US3; FR-027, FR-029, FR-033, FR-036; BR-M05-30, 31). Danh sách tự làm mới, mỗi
/// dòng có tên người cao tuổi; chi tiết mở trang riêng (nút Quay lại về danh sách). Cảnh báo từ nút SOS, nút hỗ trợ có
/// nơi đã chọn, vị trí GPS kèm "Chỉ đường", nút "Đã tới nơi" và "Gọi 115". Chuyển sự cố, kích hoạt khẩn cấp hỏi loại sự
/// cố bằng ô lớn. Lệnh khác (giao người, đổi mức) làm trên web.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({
    super.key,
    required this.api,
    this.dial = dialPhone,
    this.refreshEvery = const Duration(seconds: 10),
  });

  final ApiClient api;
  final Future<bool> Function(String phone) dial;
  final Duration refreshEvery;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  late final ResidentDirectory _residents = ResidentDirectory(widget.api);
  List<Map<String, dynamic>>? _alerts;
  final Map<int, ResidentInfo> _info = {};
  String? _error, _notice;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(widget.refreshEvery, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = (await widget.api.getList(
        '/alerts?status=NEW&status=ESCALATED&status=RECEIVED&status=IN_PROGRESS',
      )).cast<Map<String, dynamic>>();
      // Khẩn cấp lên đầu, rồi mới nhất trước
      rows.sort((a, b) {
        final la = levelOrder.indexOf(a['level'] as String? ?? '');
        final lb = levelOrder.indexOf(b['level'] as String? ?? '');
        if (la != lb) return la.compareTo(lb);
        return '${b['latestAt']}'.compareTo('${a['latestAt']}');
      });
      if (!mounted) return;
      setState(() {
        _alerts = rows;
        _error = null;
      });
      for (final a in rows) {
        final id = a['residentId'] as int?;
        if (id != null && !_info.containsKey(id)) {
          final info = await _residents.ofAlert(a['id'] as int, id);
          if (info != null && mounted) setState(() => _info[id] = info);
        }
      }
    } on Exception catch (e) {
      if (mounted && _alerts == null) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _open(Map<String, dynamic> alert) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AlertDetailPage(
          api: widget.api,
          alertId: alert['id'] as int,
          residents: _residents,
          dial: widget.dial,
          refreshEvery: widget.refreshEvery,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _notice = message);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_notice != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_notice!, style: text.bodyLarge),
              ),
            ),
          if (_error != null) ...[
            Text(_error!, style: text.bodyMedium),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ] else if (_alerts == null)
            const Center(child: CircularProgressIndicator())
          else if (_alerts!.isEmpty)
            Text('Không có cảnh báo đang mở.', style: text.bodyLarge)
          else
            for (final a in _alerts!)
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: a['level'] == 'CRITICAL' && a['arrivedAt'] == null
                      ? BorderSide(color: scheme.error, width: 2)
                      : BorderSide(color: scheme.outlineVariant),
                ),
                child: ListTile(
                  minTileHeight: 72,
                  leading: Icon(
                    a['level'] == 'CRITICAL' ? LucideIcons.siren : LucideIcons.bell,
                    color: a['level'] == 'CRITICAL' ? scheme.error : scheme.primary,
                  ),
                  title: Text(_title(a, _info[a['residentId']]), style: text.titleMedium),
                  subtitle: Text(
                    [
                      _fixedButton(a)
                          ? 'Nút bấm tại chỗ'
                          // Việc quá hạn: ghi luôn tên việc (mô tả có sẵn), để phân biệt các dòng cùng cụ
                          : a['type'] == 'OVERDUE_CARE_TASK' && ('${a['description'] ?? ''}').isNotEmpty
                          ? '${a['description']}'
                          : alertTypeName(a['type'] as String?),
                      // Nút tại chỗ đã gắn cụ: nơi cần đến là chỗ đặt nút, không phải phòng của cụ
                      if (_fixedButton(a) && _info[a['residentId']] != null)
                        '${a['description']}'.replaceFirst('Nút khẩn cấp: ', '')
                      else if (_info[a['residentId']]?.place.isNotEmpty ?? false)
                        _info[a['residentId']]!.place
                      else if (a['floorName'] != null)
                        '${a['floorName']}',
                      alertStatusNames[a['status']] ?? '${a['status']}',
                    ].join(' · '),
                  ),
                  trailing: const Icon(LucideIcons.chevronRight),
                  onTap: () => _open(a),
                ),
              ),
        ],
      ),
    );
  }
}

/// Nút bấm cố định tại chỗ dùng loại hỗ trợ khẩn cấp, phân biệt bằng khóa `FIXED_BUTTON:<nút>`; mô tả ghi sẵn vị trí.
bool _fixedButton(Map<String, dynamic> a) => (a['typeKey'] as String? ?? '').startsWith('FIXED_BUTTON:');

String _title(Map<String, dynamic> a, ResidentInfo? info) {
  if (info != null) return info.name;
  if (_fixedButton(a)) return '${a['description']}';
  if (a['origin'] == 'ASSIST_BUTTON') return 'Nhân viên cần hỗ trợ';
  return alertTypeName(a['type'] as String?);
}

/// Chi tiết một cảnh báo, trang riêng có nút Quay lại; tự hỏi lại mỗi [refreshEvery]. Trả câu báo khi đã làm một lệnh.
class AlertDetailPage extends StatefulWidget {
  const AlertDetailPage({
    super.key,
    required this.api,
    required this.alertId,
    required this.residents,
    this.dial = dialPhone,
    this.refreshEvery = const Duration(seconds: 10),
  });

  final ApiClient api;
  final int alertId;
  final ResidentDirectory residents;
  final Future<bool> Function(String phone) dial;
  final Duration refreshEvery;

  @override
  State<AlertDetailPage> createState() => _AlertDetailPageState();
}

/// Cảnh báo đang mở trên màn hình (nhiều trang chồng nhau thì đếm từng trang): hộp thoại khẩn cấp không hiện cho cảnh báo
/// người dùng đang xem.
final Map<int, int> viewingAlerts = {};

class _AlertDetailPageState extends State<AlertDetailPage> {
  Map<String, dynamic>? _a;
  ResidentInfo? _info;
  List<Map<String, dynamic>>? _types;
  final _keys = <String, String>{};
  Map<String, dynamic>? _call;
  String? _callResult, _error, _done;
  // Việc quá hạn của cảnh báo "Công việc Bắt buộc quá hạn": hiện rõ việc gì, trễ bao lâu và ghi kết quả ngay tại đây
  Map<String, dynamic>? _task;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    viewingAlerts.update(widget.alertId, (n) => n + 1, ifAbsent: () => 1);
    _load();
    _timer = Timer.periodic(widget.refreshEvery, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    final n = (viewingAlerts[widget.alertId] ?? 1) - 1;
    if (n <= 0) {
      viewingAlerts.remove(widget.alertId);
    } else {
      viewingAlerts[widget.alertId] = n;
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await widget.api.get('/alerts/${widget.alertId}');
      if (!mounted || a == null) return;
      setState(() => _a = a);
      await _loadTask(a);
      if (_info == null && a['residentId'] != null) {
        final info = await widget.residents.ofAlert(widget.alertId, a['residentId'] as int);
        if (mounted) setState(() => _info = info);
      }
    } on Exception catch (e) {
      if (mounted && _a == null) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _loadTask(Map<String, dynamic> a) async {
    if (a['type'] != 'OVERDUE_CARE_TASK') return;
    final sources = ((a['sources'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final source = sources.where((s) => s['sourceType'] == 'M04.TASK').lastOrNull;
    if (source == null) return;
    try {
      final task = await widget.api.get('/care-tasks/${source['sourceId']}');
      if (mounted) setState(() => _task = task);
    } on Exception {
      // Không đọc được việc thì giữ cách đóng cảnh báo thường
    }
  }

  /// Việc còn ghi được kết quả ngay (chưa có kết quả, máy chủ cho lệnh ghi).
  bool get _canRecordTask {
    final task = _task;
    if (task == null || _a?['status'] == 'CLOSED') return false;
    return ((task['allowedCommands'] as List?) ?? const []).contains('record');
  }

  /// Mở form ghi kết quả của việc (cùng form với Checklist ca, có ô lý do hoàn thành trễ). Ghi xong, máy chủ tự đóng cảnh báo.
  Future<void> _recordTask() async {
    final task = _task;
    if (task == null) return;
    var values = <Map<String, dynamic>>[];
    try {
      values = (await widget.api.getList('/result-values')).cast<Map<String, dynamic>>();
    } on Exception {
      // Việc cần mã kết quả mà không tải được thì form tự báo thiếu
    }
    if (!mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialog) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: CareResultForm(
          task: task,
          newKey: newIdempotencyKey,
          resultValues: values,
          dialog: true,
          onRecord: (body, key) async {
            await widget.api.post('/care-tasks/${task['id']}/record', body, headers: {'Idempotency-Key': key});
            if (dialog.mounted) Navigator.of(dialog).pop(true);
          },
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _load();
    if (!mounted) return;
    if (_a?['status'] == 'CLOSED') {
      Navigator.of(context).pop('Đã ghi kết quả, cảnh báo đã tự đóng.');
    } else {
      setState(() => _done = 'Đã ghi kết quả việc.');
    }
  }

  /// Thẻ việc quá hạn: việc gì, của cụ nào, hẹn lúc mấy giờ, trễ bao lâu.
  Widget _overdueTaskCard(TextTheme text) {
    final task = _task!;
    final name = [
      if ((task['taskType'] as String?)?.isNotEmpty ?? false) task['taskType'] as String,
      if ((task['content'] as String?)?.trim().isNotEmpty ?? false) (task['content'] as String).trim(),
    ].join(' · ');
    final planned = DateTime.tryParse('${task['plannedAt']}')?.toLocal();
    var late = '';
    if (planned != null) {
      String two(int n) => n.toString().padLeft(2, '0');
      final minutes = DateTime.now().difference(planned).inMinutes;
      final span = minutes >= 120 ? '${minutes ~/ 60} giờ' : '$minutes phút';
      late = 'Hẹn lúc ${two(planned.hour)}:${two(planned.minute)}${minutes > 0 ? ', trễ $span' : ''}';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Việc quá hạn', style: text.labelLarge),
              const SizedBox(height: 4),
              Text(name.isEmpty ? 'Công việc' : name, style: text.titleMedium),
              if (late.isNotEmpty) Text(late, style: text.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }

  List<String> get _commands => ((_a?['allowedCommands'] as List?) ?? const []).cast<String>();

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

  Future<void> _command(String command, String done, [Map<String, dynamic> body = const {}]) async {
    if (await _post('/alerts/${widget.alertId}/$command', body, command)) {
      setState(() => _done = done);
      await _load();
    }
  }

  Future<void> _toIncident(String command) async {
    _types ??= await loadIncidentTypes(widget.api);
    if (!mounted) return;
    final type = await pickIncidentType(context, _types!);
    if (type == null || !mounted) return;
    final body = <String, dynamic>{'incidentTypeId': type['id']};
    if (_a?['residentId'] == null) {
      final picked = await _pickResident();
      if (picked == null) return;
      body['residentId'] = picked.id;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    Future<Map<String, dynamic>?> send(Map<String, dynamic> content) => widget.api.post(
      '/alerts/${widget.alertId}/$command',
      content,
      headers: {'Idempotency-Key': _keys.putIfAbsent(command, newIdempotencyKey)},
    );
    int? linkedTo;
    try {
      Map<String, dynamic>? result;
      try {
        result = await send(body);
      } on ApiProblem catch (e) {
        final open = (e.properties['incidentId'] as num?)?.toInt();
        if (e.errorCode != 'OPEN_EMERGENCY_INCIDENT_EXISTS' || open == null || !mounted) rethrow;
        // FR-041: đang có sự cố Khẩn cấp mở thì người chuyển chọn cùng vụ hay vụ khác, không tự gộp
        final same = await _askSameCase(open);
        if (same == null) return;
        // Thân lệnh khác lần trước nên là lệnh mới, khóa mới
        _keys.remove(command);
        if (same) linkedTo = open;
        result = await send(same ? {'existingIncidentId': open} : {...body, 'createDespiteOpen': true});
      }
      _keys.remove(command);
      final incident = (result?['incident'] as Map<String, dynamic>?) ?? result;
      final incidentId = linkedTo ?? (incident?['id'] as num?)?.toInt();
      if (!mounted) return;
      if (incidentId == null) {
        Navigator.of(context).pop('Đã chuyển thành sự cố ${typeShortName(type).toLowerCase()}.');
        return;
      }
      // Người chuyển đang xử lý: mở thẳng sự cố vừa tạo và nhận xử lý luôn, khỏi phải đi tìm rồi bấm Tiếp nhận lại
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<String>(
          builder: (_) => IncidentDetailPage(
            api: widget.api,
            incidentId: incidentId,
            residents: widget.residents,
            dial: widget.dial,
            // Gắn vào sự cố có sẵn thì sự cố đó đã có người lo, không tự nhận (như web)
            autoReceive: linkedTo == null,
          ),
        ),
      );
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Mất kết nối, lệnh chưa được gửi. Thử lại khi có mạng.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// `true` gắn vào sự cố đang mở, `false` tạo sự cố riêng, rỗng là thôi.
  Future<bool?> _askSameCase(int incidentId) => showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Đang có sự cố Khẩn cấp'),
      content: Text('Người cao tuổi này đang có sự cố #$incidentId chưa đóng.'),
      // Ba nút xếp dọc, cùng rộng, cao 48 (DESIGN.md 15.3, 2.5.5): nút chính trên cùng
      actionsOverflowDirection: VerticalDirection.down,
      actions: [
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text('Cùng vụ: gắn vào #$incidentId'),
          ),
        ),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Vụ khác: tạo sự cố riêng'),
          ),
        ),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Thôi')),
        ),
      ],
    ),
  );

  Future<ResidentInfo?> _pickResident() => showModalBottomSheet<ResidentInfo>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _ResidentSearch(residents: widget.residents, suggestions: widget.residents.inAlertRoom(widget.alertId)),
  );

  /// Cảnh báo nút bấm chưa rõ là ai: chọn cụ ngay khi đang xử lý. Gắn rồi không đổi được nên hỏi lại một lần.
  Future<void> _attachResident() async {
    final picked = await _pickResident();
    if (picked == null || !mounted) return;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Gắn ${picked.name} vào cảnh báo?'),
        content: const Text('Gắn rồi thì không đổi được người khác.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Thôi')),
          FilledButton(onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Gắn')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _command('resident', 'Đã gắn người cao tuổi vào cảnh báo.', {'residentId': picked.id});
  }

  /// Đã có người tiếp nhận (không còn Mới, Leo thang).
  bool _received(Map<String, dynamic> a) => a['status'] != 'NEW' && a['status'] != 'ESCALATED';

  bool get _canAssess => _commands.any(
    ['close', 'close-false-alarm', 'start-handling', 'activate-emergency', 'convert-to-incident'].contains,
  );

  /// Nhân viên chăm sóc với cảnh báo nhắc việc: máy chủ chỉ cho lệnh đóng, không có Tiếp nhận hay xử lý (BF-06).
  bool get _careReminderOnly =>
      const ['LOW_WATER_INTAKE', 'OVERDUE_CARE_TASK'].contains(_a?['type']) &&
      _commands.contains('close') &&
      !_commands.any(['receive', 'start-handling', 'activate-emergency', 'convert-to-incident'].contains);

  /// Cảnh báo việc quá hạn: đóng kèm xử lý luôn việc đó (để sau, hoàn thành muộn, không thực hiện), như bản web. Trả về
  /// false khi không áp dụng (không tìm thấy việc, hoặc không có gì để chọn) để dùng cách đóng thường.
  Future<bool> _closeOverdueWithTask() async {
    final sources = ((_a?['sources'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final source = sources.where((s) => s['sourceType'] == 'M04.TASK').lastOrNull;
    if (_a?['type'] != 'OVERDUE_CARE_TASK' || source == null) return false;
    final taskId = '${source['sourceId']}';
    OverdueTaskOptions options;
    try {
      final task = await widget.api.get('/care-tasks/$taskId');
      final reasons = (await widget.api.getList('/non-performance-reason-types')).cast<Map<String, dynamic>>();
      if (task == null) return false;
      options = OverdueTaskOptions(task: task, reasons: reasons);
    } on Exception {
      return false;
    }
    if (!options.hasChoice || !mounted) return false;
    final result = await showModalBottomSheet<OverdueCloseResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => OverdueTaskCloseSheet(
        options: options,
        onOpenTask: () {
          Navigator.of(sheet).pop();
          unawaited(_recordTask());
        },
      ),
    );
    if (result == null || !mounted) return true;
    if (result.choice != TaskChoice.keep) {
      final done = result.choice == TaskChoice.done;
      final ok = await _post(
        '/care-tasks/$taskId/${done ? 'record' : 'not-perform'}',
        done ? recordBody(result.text) : notPerformBody(result.reasonTypeId!, result.text),
        'task',
      );
      if (!ok || !mounted) return true;
      await _load();
      // Ghi việc xong thì cảnh báo thường tự đóng theo việc
      if (_a?['status'] == 'CLOSED' && mounted) {
        Navigator.of(context).pop('Đã ghi việc và đóng cảnh báo.');
        return true;
      }
    }
    if (!await _ensureHandling()) return true;
    final body = {'resolution': result.text, 'reason': result.text};
    if (await _post('/alerts/${widget.alertId}/close', body, 'close') && mounted) {
      Navigator.of(context).pop('Đã đóng cảnh báo.');
    }
    return true;
  }

  Future<void> _careFinished() async {
    if (await _closeOverdueWithTask() || !mounted) return;
    final done = await askText(
      context,
      title: 'Đã làm xong',
      label: 'Đã làm gì (ví dụ: đã cho cụ uống nước)',
      action: 'Đóng cảnh báo',
      maxLength: 200,
    );
    if (done == null || !mounted) return;
    final body = {'resolution': done, 'reason': done};
    if (await _post('/alerts/${widget.alertId}/close', body, 'close') && mounted) {
      Navigator.of(context).pop('Đã đóng cảnh báo.');
    }
  }

  /// Máy chủ chỉ cho đóng khi Đang xử lý: đã nhận mà chưa bắt đầu thì tự bắt đầu xử lý trước, khỏi bấm thêm.
  Future<bool> _ensureHandling() async {
    if (!_commands.contains('start-handling')) return true;
    if (!await _post('/alerts/${widget.alertId}/start-handling', {}, 'start-handling')) return false;
    await _load();
    return true;
  }

  /// "Cụ ổn, đóng cảnh báo": một hộp nhập lý do, có ô tích "Cụ bấm nhầm" (SOS); tích thì lý do không bắt buộc.
  Future<void> _assessOk() async {
    if (await _closeOverdueWithTask() || !mounted) return;
    final result = await showModalBottomSheet<({String text, bool mistaken, int? residentId})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CloseWellSheet(
        allowMistaken: _a?['type'] == 'RESIDENT_HELP_REQUEST',
        pickResident: _a?['residentId'] == null ? _pickResident : null,
      ),
    );
    if (result == null || !mounted) return;
    if (!await _ensureHandling()) return;
    final body = <String, dynamic>{
      'resolution': result.mistaken && result.text.isEmpty ? 'Cụ bấm nhầm' : result.text,
      if (result.mistaken) 'falseAlarm': true,
      if (result.residentId != null) 'residentId': result.residentId,
      // Cảnh báo việc quá hạn đóng phải có lý do (BR-M04-06), như bản web
      if (_a?['type'] == 'OVERDUE_CARE_TASK') 'reason': result.text,
    };
    if (await _post('/alerts/${widget.alertId}/close', body, 'close') && mounted) {
      Navigator.of(context).pop(result.mistaken ? 'Đã đóng là báo nhầm. Bác sĩ trực được báo.' : 'Đã đóng cảnh báo.');
    }
  }

  /// "Cụ cần xử lý y tế, tạo sự cố": chọn loại sự cố; SOS mức Khẩn cấp thì thành sự cố Khẩn cấp.
  Future<void> _assessMedical() async {
    if (!_commands.contains('activate-emergency') && !_commands.contains('convert-to-incident')) {
      if (!await _ensureHandling()) return;
    }
    if (!mounted) return;
    await _toIncident(_commands.contains('activate-emergency') ? 'activate-emergency' : 'convert-to-incident');
  }

  Future<void> _followUp() async {
    final content = await askText(context, title: 'Ghi theo dõi', label: 'Kết quả theo dõi');
    if (content == null || !mounted) return;
    if (await _post('/alerts/${widget.alertId}/follow-ups', {'content': content}, 'follow-up')) {
      setState(() => _done = 'Đã ghi theo dõi.');
      await _load();
    }
  }

  Future<void> _call115() async {
    if (_call == null) {
      try {
        final call = await widget.api.post(
          '/alerts/${widget.alertId}/call-115',
          {},
          headers: {'Idempotency-Key': _keys.putIfAbsent('call-115', newIdempotencyKey)},
        );
        if (mounted) setState(() => _call = call);
      } catch (_) {
        // Không ghi được lượt gọi vẫn mở trình quay số: gọi cấp cứu không chờ máy chủ.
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
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () => Navigator.of(context).pop(_done),
        ),
        title: Text(
          a == null
              ? 'Cảnh báo'
              : (a['origin'] == 'SOS'
                    ? 'Cụ gọi khẩn cấp'
                    : _fixedButton(a)
                    ? 'Nút bấm tại chỗ'
                    : (a['origin'] == 'ASSIST_BUTTON' ? 'Cần hỗ trợ' : 'Cảnh báo')),
        ),
      ),
      body: a == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : _body(context, a),
    );
  }

  /// Cảnh báo SOS: hai dòng rõ ràng, giường của cụ (tầng chịu trách nhiệm) và nơi cụ báo đang ở. Khác tầng thì thêm khung
  /// giải thích, vì tầng đó cũng được báo để tới giúp còn tầng giường vẫn chịu trách nhiệm.
  List<Widget> _sosPlaceLines(Map<String, dynamic> a, TextTheme text, Color onColor) {
    final note = a['placeNote'] as String?;
    final chosen = a['chosenPlace'];
    // Giường của cụ đã nằm ngay dòng "Phòng · Tầng" phía trên nên chỉ hiện một dòng: nơi cụ báo đang ở.
    final place = chosen == null ? null : (chosen == 'OTHER' ? 'chỗ khác' : (placeNames[chosen] ?? '$chosen'));
    return [
      Text(
        place == null ? 'Cụ chưa báo đang ở đâu' : 'Cụ đang ở: $place${note == null ? '' : ' · $note'}',
        style: text.titleMedium?.copyWith(color: onColor, fontWeight: FontWeight.w700),
      ),
    ];
  }

  Widget _body(BuildContext context, Map<String, dynamic> a) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final pressed = a['origin'] == 'SOS' || a['origin'] == 'ASSIST_BUTTON';
    final critical = a['level'] == 'CRITICAL';
    final sources = ((a['sources'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final helpers = ((a['helpers'] as List?) ?? const []).cast<Object>();
    final location = a['latestLocation'] as Map<String, dynamic>?;
    final c = _commands;
    final onColor = critical ? scheme.onError : scheme.onSurface;
    final headline = [
      if (_info?.place.isNotEmpty ?? false) _info!.place else if (a['floorName'] != null) '${a['floorName']}',
    ].join();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Ai, ở đâu: điều nhân viên cần trước tiên
        DecoratedBox(
          decoration: BoxDecoration(
            color: critical ? scheme.error : scheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: critical ? null : Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _info?.name ??
                      (_fixedButton(a)
                          ? '${a['description']}'
                          : a['origin'] == 'ASSIST_BUTTON'
                          ? 'Nhân viên cần hỗ trợ'
                          : alertTypeName(a['type'] as String?)),
                  style: text.headlineSmall?.copyWith(color: onColor, fontWeight: FontWeight.w700),
                ),
                if (headline.isNotEmpty) Text(headline, style: text.bodyLarge?.copyWith(color: onColor)),
                if (a['pressedBy'] != null)
                  Text('Người bấm: ${a['pressedBy']}', style: text.bodyLarge?.copyWith(color: onColor)),
                const SizedBox(height: 8),
                if (pressed && a['origin'] == 'SOS')
                  ..._sosPlaceLines(a, text, onColor)
                else if (_fixedButton(a)) ...[
                  // Đã gắn cụ thì tên cụ ở trên, vẫn phải thấy chỗ đặt nút
                  if (_info != null) Text('${a['description']}', style: text.titleMedium?.copyWith(color: onColor)),
                ] else ...[
                  if (pressed)
                    Text(
                      a['chosenPlace'] != null
                          ? 'Nơi đã chọn: ${placeNames[a['chosenPlace']] ?? a['chosenPlace']}'
                          : 'Chưa chọn nơi',
                      style: text.titleMedium?.copyWith(color: onColor),
                    ),
                  if (pressed && a['placeNote'] != null)
                    Text('Vị trí: ${a['placeNote']}', style: text.titleMedium?.copyWith(color: onColor)),
                ],
                if (a['eventType'] != null)
                  Text(
                    assistEvents.where((e) => e.$1 == a['eventType']).map((e) => e.$2).firstOrNull ??
                        '${a['eventType']}',
                    style: text.titleMedium?.copyWith(color: onColor),
                  ),
                Text(
                  sources.length > 1
                      ? 'Báo ${sources.length} lần, gần nhất ${hhmm(a['latestAt'] as String?)}'
                      : 'Lúc ${hhmm((a['firstAt'] ?? a['latestAt']) as String?)}',
                  style: text.bodyMedium?.copyWith(color: onColor),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (a['origin'] == 'ASSIST_BUTTON' &&
            a['residentId'] == null &&
            const ['NEW', 'ESCALATED', 'RECEIVED', 'IN_PROGRESS'].contains(a['status']))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _attachResident,
              icon: const Icon(LucideIcons.userPlus),
              label: const Text('Chọn người cao tuổi'),
            ),
          ),
        if (pressed && !_fixedButton(a) && a['arrivedAt'] == null && (location == null || location['latitude'] == null))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              a['origin'] == 'ASSIST_BUTTON' ? 'Chưa có vị trí GPS từ máy người bấm.' : 'Chưa có vị trí GPS từ máy cụ.',
              style: text.bodyMedium,
            ),
          ),
        if (location != null && location['latitude'] != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Icon(LucideIcons.mapPin, color: scheme.error),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Vị trí GPS · sai số ${(location['accuracyMeters'] as num? ?? 0).round()} m',
                          style: text.titleSmall,
                        ),
                        Text(
                          '${hhmm(location['measuredAt'] as String?)}'
                          '${location['isPrimary'] == true ? '' : ' · trong viện chỉ để tham khảo'}',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => PlaceMapScreen(
                          latitude: (location['latitude'] as num).toDouble(),
                          longitude: (location['longitude'] as num).toDouble(),
                          accuracyMeters: (location['accuracyMeters'] as num?)?.toDouble(),
                          title: a['origin'] == 'ASSIST_BUTTON' ? 'Vị trí người bấm' : 'Vị trí của cụ',
                          caption:
                              'Đo lúc ${hhmm(location['measuredAt'] as String?)}, sai số '
                              '${(location['accuracyMeters'] as num? ?? 0).round()} m'
                              '${location['isPrimary'] == true ? '' : ' · trong viện chỉ để tham khảo'}',
                        ),
                      ),
                    ),
                    icon: const Icon(LucideIcons.navigation),
                    label: const Text('Chỉ đường'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          [
            switch (a['status']) {
              'NEW' || 'ESCALATED' => 'Chờ tiếp nhận',
              'RECEIVED' => '${a['assignee'] ?? 'Nhân viên'} đã nhận',
              'IN_PROGRESS' => 'Đang xử lý',
              _ => alertStatusNames[a['status']] ?? '${a['status']}',
            },
            if (a['arrivedAt'] != null) 'đã tới lúc ${hhmm(a['arrivedAt'] as String?)}',
            if (helpers.isNotEmpty)
              'đang đến: ${helpers.join(', ')}'
            else if (a['assignee'] != null && a['status'] == 'IN_PROGRESS')
              'phụ trách: ${a['assignee']}',
          ].join(' · '),
          style: text.bodyLarge,
        ),
        const SizedBox(height: 16),
        if (_task != null) _overdueTaskCard(text),
        if (_done != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_done!, style: text.titleSmall),
            ),
          ),
        // Chưa nhận: một nút Tiếp nhận. Đã nhận: hỏi thẳng tình trạng của cụ, hai nút, không có nút trung gian.
        // Cảnh báo việc quá hạn: nút chính ghi kết quả việc ngay tại đây, xong cảnh báo tự đóng (khỏi sang Checklist ca)
        if (_canRecordTask) _primary('Ghi kết quả việc này', _recordTask),
        if (_careReminderOnly)
          (_canRecordTask
              ? _secondary('Không làm được, đóng cảnh báo', _careFinished)
              : _primary('Đã làm xong', _careFinished))
        else if (c.contains('receive'))
          _primary('Tiếp nhận', () => _command('receive', 'Đã tiếp nhận.'))
        else if (_received(a) && _canAssess) ...[
          _assessButton('Đóng cảnh báo', LucideIcons.circleCheck, _assessOk),
          _assessButton('Tạo sự cố', LucideIcons.siren, _assessMedical),
        ],
        if (c.contains('call-115')) ...[
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              onPressed: _call115,
              icon: const Icon(LucideIcons.phone),
              label: const Text('Gọi cấp cứu 115'),
            ),
          ),
          if (_call != null && _callResult == null) ...[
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
          ],
          if (_callResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_callResult == 'CONNECTED' ? 'Đã ghi: đã gọi được 115.' : 'Đã ghi: không gọi được 115.'),
            ),
          const SizedBox(height: 8),
        ],
        if (c.contains('assist-details'))
          _secondary(
            'Bổ sung cụ và nơi xảy ra',
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Bổ sung thông tin')),
                  body: EmergencyAssistScreen(api: widget.api, existingAlertId: widget.alertId),
                ),
              ),
            ),
          ),
        if (c.contains('join-help'))
          _secondary('Tôi đến giúp', () => _command('join-help', 'Đã báo bạn đang đến giúp.')),
        if (a['incidentId'] != null)
          _secondary(
            'Mở sự cố đã tạo',
            () => Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => IncidentDetailPage(
                  api: widget.api,
                  incidentId: (a['incidentId'] as num).toInt(),
                  residents: widget.residents,
                  dial: widget.dial,
                ),
              ),
            ),
          ),
        // Các lần ghi theo dõi hiện ngay trên nút ghi
        if (((a['followUps'] as List?) ?? const []).isNotEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Theo dõi', style: text.titleSmall),
                  for (final f in ((a['followUps'] as List?) ?? const []).cast<Map<String, dynamic>>())
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${hhmm(f['at'] as String?)} · ${f['recordedBy'] ?? ''}: ${f['content']}',
                        style: text.bodyMedium,
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (c.contains('mark-arrived') && a['arrivedAt'] == null && _received(a))
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : () => _command('mark-arrived', 'Đã ghi tới nơi.'),
            child: const Text('Ghi mốc đã tới nơi'),
          ),
        // Ghi theo dõi chỉ sau khi đã tiếp nhận, dạng chữ nhỏ ở cuối
        if (c.contains('follow-up') && _received(a))
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : _followUp,
            child: const Text('Ghi theo dõi'),
          ),
        if (c.isEmpty) Text('Bạn chỉ xem được cảnh báo này.', style: text.bodyMedium),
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

  Widget _assessButton(String label, IconData icon, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SizedBox(
      height: 56,
      child: OutlinedButton.icon(onPressed: _busy ? null : onPressed, icon: Icon(icon), label: Text(label)),
    ),
  );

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

/// Tìm người cao tuổi khi cảnh báo chưa gắn ai (nút hỗ trợ của nhân viên).
class _ResidentSearch extends StatefulWidget {
  const _ResidentSearch({required this.residents, this.suggestions});
  final ResidentDirectory residents;

  /// Các cụ ở phòng đặt nút (nếu có): hiện sẵn để chọn một lần chạm, khỏi gõ tìm.
  final Future<List<ResidentInfo>>? suggestions;

  @override
  State<_ResidentSearch> createState() => _ResidentSearchState();
}

class _ResidentSearchState extends State<_ResidentSearch> {
  List<ResidentInfo> _found = const [];
  List<ResidentInfo> _inRoom = const [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.suggestions?.then((list) {
      if (mounted) setState(() => _inRoom = list);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final found = await widget.residents.search(q);
      if (mounted) setState(() => _found = found);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Sự việc xảy ra với ai?', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (_inRoom.isNotEmpty) ...[
          Text('Các cụ ở phòng đặt nút (${_inRoom.first.room ?? ''})', style: Theme.of(context).textTheme.labelLarge),
          for (final r in _inRoom)
            ListTile(
              minTileHeight: 56,
              title: Text(r.name),
              subtitle: Text(r.place),
              onTap: () => Navigator.of(context).pop(r),
            ),
          const Divider(),
        ],
        TextField(
          autofocus: _inRoom.isEmpty,
          decoration: const InputDecoration(labelText: 'Tìm tên hoặc phòng', prefixIcon: Icon(LucideIcons.search)),
          onChanged: _search,
        ),
        for (final r in _found)
          ListTile(
            minTileHeight: 56,
            title: Text(r.name),
            subtitle: Text(r.place),
            onTap: () => Navigator.of(context).pop(r),
          ),
      ],
    ),
  );
}

/// Hộp "Đóng cảnh báo, cụ ổn": lý do và ô tích "Cụ bấm nhầm" (chỉ SOS). Tích bấm nhầm thì lý do không bắt buộc.
class _CloseWellSheet extends StatefulWidget {
  const _CloseWellSheet({required this.allowMistaken, this.pickResident});

  final bool allowMistaken;

  /// Có giá trị khi cảnh báo chưa gắn người cao tuổi.
  final Future<ResidentInfo?> Function()? pickResident;

  @override
  State<_CloseWellSheet> createState() => _CloseWellSheetState();
}

class _CloseWellSheetState extends State<_CloseWellSheet> {
  final _text = TextEditingController();
  bool _mistaken = false;
  String? _error;
  ResidentInfo? _resident;
  bool _unknown = false;
  String? _residentError;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _text.text.trim();
    if (!_mistaken && value.isEmpty) {
      setState(() => _error = 'Nhập lý do');
      return;
    }
    if (widget.pickResident != null && _resident == null && !_unknown) {
      setState(() => _residentError = 'Chọn người cao tuổi, hoặc tích "Không xác định hoặc bấm nhầm"');
      return;
    }
    Navigator.of(context).pop((text: value, mistaken: _mistaken, residentId: _unknown ? null : _resident?.id));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.pickResident == null ? 'Đóng cảnh báo, cụ ổn' : 'Đóng cảnh báo',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (widget.pickResident != null) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _unknown
                ? null
                : () async {
                    final picked = await widget.pickResident!();
                    if (picked == null || !mounted) return;
                    setState(() {
                      _resident = picked;
                      _residentError = null;
                    });
                  },
            icon: const Icon(LucideIcons.userSearch),
            label: Text(_resident?.name ?? 'Chọn người cao tuổi liên quan'),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _unknown,
            onChanged: (v) => setState(() {
              _unknown = v ?? false;
              _residentError = null;
            }),
            title: const Text('Không xác định hoặc bấm nhầm'),
          ),
          if (_residentError != null)
            Text(_residentError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        TextField(
          controller: _text,
          maxLength: 190,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: _mistaken ? 'Lý do (không bắt buộc)' : 'Lý do (ví dụ: đã tới, cụ ổn)',
            errorText: _error,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        if (widget.allowMistaken)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _mistaken,
            onChanged: (v) => setState(() {
              _mistaken = v ?? false;
              _error = null;
            }),
            title: const Text('Cụ bấm nhầm'),
          ),
        const SizedBox(height: 8),
        SizedBox(
          height: 56,
          child: FilledButton(onPressed: _submit, child: const Text('Đóng cảnh báo')),
        ),
      ],
    ),
  );
}
