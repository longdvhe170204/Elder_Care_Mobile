import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/format/date_time.dart';
import '../../common/notifications/notification_api.dart';
import '../../common/offline/offline_queue.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/status_pill.dart';

/// Chỉ số sinh tồn của một người cao tuổi trên app nhân viên (007 T018; US1, FR-010 → FR-018), cùng nội dung, thứ tự và
/// chữ với phần "Chỉ số" của web: hộp thoại giữa màn (chủ dự án 2026-12-12) có nút "Ghi chỉ số", form ghi hoặc đo lại,
/// rồi lịch sử mới nhất trước. Mất mạng lúc lưu thì vào hàng đợi ngoại tuyến (`M06.BAN_GHI_CHI_SO`, Q-01).

const vitalLevelLabels = {
  'NORMAL': 'Bình thường',
  'WARNING': 'Vượt ngưỡng',
  'DANGEROUS': 'Vượt ngưỡng nguy hiểm',
  'NO_THRESHOLD': 'Chưa có ngưỡng',
};

const _recordLabels = {
  'IMMEDIATE_ACTION': 'Xử lý ngay',
  'NOT_REMEASURED': 'Chưa đo lại',
  'LATE_RECORDED': 'Ghi nhận muộn',
  'OFFLINE_RECORDED': 'Ghi ngoại tuyến',
};

StatusTone _tone(String? level) => switch (level) {
  'DANGEROUS' => StatusTone.urgent,
  'WARNING' => StatusTone.attention,
  _ => StatusTone.neutral,
};

List<Map<String, dynamic>> _maps(List<dynamic> rows) => [for (final r in rows) Map<String, dynamic>.from(r as Map)];

List<Map<String, dynamic>> _partsOf(Map<String, dynamic>? indicator) =>
    _maps(indicator?['components'] as List? ?? const []);

/// "150/95 mmHg", giá trị theo thứ tự thành phần của danh mục.
String vitalValueText(Map<String, dynamic> record, Map<String, dynamic>? indicator) {
  final values = record['values'] as Map? ?? const {};
  final codes = indicator == null ? values.keys : _partsOf(indicator).map((p) => p['code']);
  final text = [
    for (final code in codes)
      if (values[code] != null) '${values[code]}'.replaceAll('.', ','),
  ].join('/');
  return indicator == null ? text : '$text ${indicator['unit']}';
}

Future<void> showVitalSignsDialog(
  BuildContext context, {
  required ApiClient api,
  required int residentId,
  required String residentName,
  required bool canRecord,
  OfflineQueue? queue,
  int? accountId,
}) => showDialog<void>(
  context: context,
  builder: (context) => _PopupFrame(
    title: 'Chỉ số: $residentName',
    child: VitalSignsPanel(api: api, residentId: residentId, canRecord: canRecord, queue: queue, accountId: accountId),
  ),
);

/// Đo lại ngay ở checklist cho công việc đo đang chờ xác nhận (005 FR-034, BR-M06-04); `true` khi đã lưu.
Future<bool?> showTaskRemeasureDialog(
  BuildContext context, {
  required ApiClient api,
  required int residentId,
  required int taskId,
}) => showDialog<bool>(
  context: context,
  builder: (context) => _PopupFrame(
    title: 'Đo lại',
    child: TaskRemeasurePanel(
      api: api,
      residentId: residentId,
      taskId: taskId,
      onSaved: () => Navigator.pop(context, true),
    ),
  ),
);

class _PopupFrame extends StatelessWidget {
  const _PopupFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                ),
                IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.x)),
              ],
            ),
          ),
          Flexible(child: child),
        ],
      ),
    ),
  );
}

class VitalSignsPanel extends StatefulWidget {
  const VitalSignsPanel({
    super.key,
    required this.api,
    required this.residentId,
    required this.canRecord,
    this.queue,
    this.accountId,
  });

  final ApiClient api;
  final int residentId;
  final bool canRecord;

  /// Có thì mất mạng lúc lưu sẽ vào hàng đợi ngoại tuyến.
  final OfflineQueue? queue;
  final int? accountId;

  @override
  State<VitalSignsPanel> createState() => _VitalSignsPanelState();
}

class _VitalSignsPanelState extends State<VitalSignsPanel> {
  List<Map<String, dynamic>>? catalog;
  List<Map<String, dynamic>> records = const [];
  Map<String, dynamic>? pending;
  bool adding = false;
  String? message;
  Object? failure;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  /// Form đo lại và kết quả lưu nằm đầu khung: đưa về đầu để người đo thấy ngay.
  void showTop() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> load() async {
    try {
      final indicators = _maps(await widget.api.getList('/vital-sign-catalog'));
      final history = _maps(await widget.api.getList('/residents/${widget.residentId}/vital-signs'))
        ..sort((a, b) => (b['measuredAt'] as String).compareTo(a['measuredAt'] as String));
      if (mounted) {
        setState(() {
          catalog = indicators;
          records = history;
          failure = null;
        });
      }
    } on Exception catch (e) {
      if (mounted) setState(() => failure = e);
    }
  }

  void saved(Map<String, dynamic>? record) {
    final awaiting = record?['confirmationStatus'] == 'AWAITING_REMEASUREMENT';
    setState(() {
      adding = false;
      pending = awaiting ? record : null;
      message = record == null
          ? 'Chưa đồng bộ. Lần đo đã lưu trên máy.'
          : awaiting
          ? null
          : 'Đã lưu chỉ số, mức ${(vitalLevelLabels[record['level']] ?? '').toLowerCase()}.';
    });
    showTop();
    // Mất mạng thì giữ lịch sử đang xem, không thay bằng lỗi tải
    if (record != null) load();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final indicators = catalog;
    if (failure != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(backendMessage(failure!), style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: load, child: const Text('Thử lại')),
          ],
        ),
      );
    }
    if (indicators == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SingleChildScrollView(
      controller: scroll,
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.canRecord && !adding && pending == null)
            FilledButton(
              onPressed: () => setState(() {
                adding = true;
                message = null;
              }),
              child: const Text('Ghi chỉ số'),
            ),
          if (adding || pending != null)
            VitalSignForm(
              key: ValueKey(pending?['id'] ?? 'new'),
              api: widget.api,
              residentId: widget.residentId,
              catalog: indicators,
              pending: pending,
              queue: widget.queue,
              accountId: widget.accountId,
              onSaved: saved,
              onCancel: () => setState(() {
                adding = false;
                pending = null;
              }),
            ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(liveRegion: true, child: Text(message!, style: text.bodyMedium)),
            ),
          const SizedBox(height: 8),
          if (records.isEmpty)
            Text('Chưa ghi lần đo nào cho người này.', style: text.bodyMedium)
          else
            for (final record in records) ...[_row(context, record), const Divider(height: 1)],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic> record) {
    final text = Theme.of(context).textTheme;
    final indicator = catalog!.where((i) => i['id'] == record['indicatorId']).firstOrNull;
    final name = indicator?['name'] as String? ?? 'Chỉ số ${record['indicatorId']}';
    final value = vitalValueText(record, indicator);
    final awaiting = record['confirmationStatus'] == 'AWAITING_REMEASUREMENT';
    final labels = [
      if (record['confirmationStatus'] == 'REMEASURED') 'Đã đo lại',
      for (final label in record['labels'] as List? ?? const []) _recordLabels[label] ?? '$label',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$name: $value', style: text.titleSmall),
          Text(
            '${formatDateTime(DateTime.parse(record['measuredAt'] as String))}, ${record['measuredBy']}',
            style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              StatusPill(
                label: vitalLevelLabels[record['level']] ?? '${record['level']}',
                tone: _tone(record['level'] as String?),
              ),
              if (awaiting) const StatusPill(label: 'Chờ đo lại', tone: StatusTone.attention),
              for (final label in labels) StatusPill(label: label, tone: StatusTone.neutral),
            ],
          ),
          if (awaiting && widget.canRecord)
            OutlinedButton(
              onPressed: () {
                setState(() {
                  adding = false;
                  message = null;
                  pending = record;
                });
                showTop();
              },
              child: Semantics(label: 'Đo lại $name $value', excludeSemantics: true, child: const Text('Đo lại')),
            ),
        ],
      ),
    );
  }
}

/// Đo lại của một công việc đo: tìm bản ghi "chờ đo lại" của công việc trong lịch sử chỉ số.
class TaskRemeasurePanel extends StatefulWidget {
  const TaskRemeasurePanel({
    super.key,
    required this.api,
    required this.residentId,
    required this.taskId,
    required this.onSaved,
  });

  final ApiClient api;
  final int residentId;
  final int taskId;
  final VoidCallback onSaved;

  @override
  State<TaskRemeasurePanel> createState() => _TaskRemeasurePanelState();
}

class _TaskRemeasurePanelState extends State<TaskRemeasurePanel> {
  List<Map<String, dynamic>>? catalog;
  Map<String, dynamic>? pending;
  String? failure;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final indicators = _maps(await widget.api.getList('/vital-sign-catalog'));
      final history = _maps(await widget.api.getList('/residents/${widget.residentId}/vital-signs'));
      final found = history
          .where((r) => r['taskId'] == widget.taskId && r['confirmationStatus'] == 'AWAITING_REMEASUREMENT')
          .firstOrNull;
      if (!mounted) return;
      setState(() {
        catalog = indicators;
        pending = found;
        failure = found == null ? 'Lần đo này không còn chờ đo lại.' : null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => failure = backendMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: failure != null
        ? Text(failure!, style: Theme.of(context).textTheme.bodyMedium)
        : pending == null
        ? const Center(child: CircularProgressIndicator())
        : VitalSignForm(
            api: widget.api,
            residentId: widget.residentId,
            catalog: catalog!,
            pending: pending,
            onSaved: (_) => widget.onSaved(),
          ),
  );
}

/// Form ghi mới (`pending` rỗng) hoặc đo lại bản ghi "chờ đo lại" (FR-016). `onSaved(null)`: đã vào hàng đợi ngoại tuyến.
class VitalSignForm extends StatefulWidget {
  const VitalSignForm({
    super.key,
    required this.api,
    required this.residentId,
    required this.catalog,
    required this.onSaved,
    this.pending,
    this.queue,
    this.accountId,
    this.onCancel,
  });

  final ApiClient api;
  final int residentId;
  final List<Map<String, dynamic>> catalog;
  final Map<String, dynamic>? pending;
  final OfflineQueue? queue;
  final int? accountId;
  final ValueChanged<Map<String, dynamic>?> onSaved;
  final VoidCallback? onCancel;

  @override
  State<VitalSignForm> createState() => _VitalSignFormState();
}

class _VitalSignFormState extends State<VitalSignForm> {
  final note = TextEditingController();
  final values = <String, TextEditingController>{};
  final key = newIdempotencyKey();
  late int? indicatorId = widget.pending?['indicatorId'] as int?;
  bool immediate = false;
  bool busy = false;
  String? error;

  Map<String, dynamic>? get indicator => widget.catalog.where((i) => i['id'] == indicatorId).firstOrNull;

  TextEditingController field(String code) => values.putIfAbsent(code, TextEditingController.new);

  @override
  void dispose() {
    note.dispose();
    for (final controller in values.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    final parts = _partsOf(indicator);
    final measured = {
      for (final part in parts)
        part['code'] as String: num.tryParse(field(part['code'] as String).text.trim().replaceAll(',', '.')),
    };
    if (parts.isEmpty || measured.values.any((v) => v == null || !v.isFinite)) {
      setState(() => error = indicator == null ? 'Chọn chỉ số.' : 'Nhập đủ giá trị trước khi lưu.');
      return;
    }
    final original = widget.pending?['id'] as int?;
    final body = <String, dynamic>{'values': measured, if (note.text.trim().isNotEmpty) 'note': note.text.trim()};
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final record = await widget.api.post(
        original == null ? '/residents/${widget.residentId}/vital-signs' : '/vital-sign-records/$original/remeasure',
        original == null
            ? {
                'indicatorId': indicatorId,
                'values': measured,
                'immediateAction': immediate,
                // Thân REST của 007 gọi ghi chú là `notes`, hàng đợi ngoại tuyến gọi là `note`
                if (note.text.trim().isNotEmpty) 'notes': note.text.trim(),
              }
            : {'values': measured, if (note.text.trim().isNotEmpty) 'notes': note.text.trim()},
        headers: {'Idempotency-Key': key},
      );
      widget.onSaved(record);
    } on ApiUnreachable {
      final queue = widget.queue;
      if (queue == null || widget.accountId == null) {
        if (mounted) setState(() => error = 'Chưa gửi được. Giữ nguyên nội dung để thử lại.');
        return;
      }
      await queue.enqueue(
        accountId: widget.accountId!,
        recordType: 'M06.BAN_GHI_CHI_SO',
        content: {
          'residentId': widget.residentId,
          'indicatorId': indicatorId,
          ...body,
          'immediateAction': immediate,
          'originalRecordId': ?original,
        },
      );
      widget.onSaved(null);
    } on Exception catch (e) {
      if (mounted) setState(() => error = backendMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pending = widget.pending;
    final deadline = pending?['remeasurementDeadline'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pending != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                'Cần đo lại ${indicator?['name'] ?? 'chỉ số'}: lần đo ${vitalValueText(pending, indicator)} vượt ngưỡng '
                'nguy hiểm.${deadline == null ? '' : ' Đo lại trước ${formatDateTime(DateTime.parse(deadline))}.'}',
                style: theme.textTheme.titleSmall,
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: DropdownButtonFormField<int>(
              key: const ValueKey('vital.indicator'),
              initialValue: indicatorId,
              isExpanded: true,
              icon: const Icon(LucideIcons.chevronDown),
              decoration: const InputDecoration(labelText: 'Chỉ số'),
              items: [
                for (final i in widget.catalog.where((i) => i['active'] != false))
                  DropdownMenuItem(value: i['id'] as int, child: Text(i['name'] as String)),
              ],
              onChanged: (v) => setState(() {
                indicatorId = v;
                for (final controller in values.values) {
                  controller.clear();
                }
              }),
            ),
          ),
        for (final part in _partsOf(indicator))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              key: ValueKey('vital.${part['code']}'),
              controller: field(part['code'] as String),
              enabled: !busy,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${part['name']} (${indicator!['unit']})'),
            ),
          ),
        if (pending == null)
          CheckboxListTile(
            value: immediate,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: busy ? null : (v) => setState(() => immediate = v ?? false),
            title: const Text('Xử lý ngay, không đo lại nếu giá trị nguy hiểm'),
          ),
        TextField(
          controller: note,
          enabled: !busy,
          maxLength: 2000,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Ghi chú'),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
          ),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.menu)),
            ),
            onPressed: busy ? null : save,
            child: Text(pending == null ? 'Lưu chỉ số' : 'Lưu kết quả đo lại'),
          ),
        ),
        if (widget.onCancel != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(onPressed: busy ? null : widget.onCancel, child: Text(pending == null ? 'Hủy' : 'Để sau')),
        ],
      ],
    );
  }
}
