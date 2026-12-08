import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/widgets/person_picker_field.dart';
import 'bf06_shared.dart';

/// Việc tiếp theo của sự cố (007 FR-045b), cùng cách làm với web: lập bằng công việc phát sinh của 005, căn cứ là sự cố.
/// Chỉ hiện nút cho người có quyền lập việc (`TASK_CHECKLIST:CREATE`) khi sự cố còn mở.
class FollowUpSection extends StatefulWidget {
  const FollowUpSection({
    super.key,
    required this.api,
    required this.incidentId,
    required this.residentId,
    required this.open,
    this.hospitalized = false,
  });

  final ApiClient api;
  final int incidentId;
  final int residentId;
  final bool open;

  /// Đang nằm viện thì máy chủ không nhận việc: ẩn nút và nói rõ lý do.
  final bool hospitalized;

  @override
  State<FollowUpSection> createState() => _FollowUpSectionState();
}

class _FollowUpSectionState extends State<FollowUpSection> {
  List<Map<String, dynamic>> _tasks = const [];
  bool _canAdd = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Không tải được thì ẩn phần này, không chặn việc xử lý sự cố
    try {
      final grants = (await widget.api.getList('/me/permissions')).whereType<Map<String, dynamic>>();
      final canAdd = grants.any((g) => g['function'] == 'TASK_CHECKLIST' && g['operation'] == 'CREATE');
      if (mounted) setState(() => _canAdd = canAdd);
      final tasks = await widget.api.getList('/incidents/${widget.incidentId}/follow-up-tasks');
      if (mounted) setState(() => _tasks = tasks.whereType<Map<String, dynamic>>().toList());
    } on Exception {
      return;
    }
  }

  Future<void> _add() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FollowUpForm(api: widget.api, incidentId: widget.incidentId, residentId: widget.residentId),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final mayAdd = _canAdd && widget.open;
    final canAdd = mayAdd && !widget.hospitalized;
    if (!mayAdd && _tasks.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_tasks.isNotEmpty) Text('Việc tiếp theo', style: text.titleMedium),
          for (final t in _tasks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                [
                  '${t['content'] ?? t['taskType'] ?? ''}',
                  '${t['performer'] ?? 'Việc chung của tầng'}',
                  if (const {'COMPLETED', 'COMPLETED_LATE'}.contains(t['status'])) 'Đã làm',
                ].join(' · '),
                style: text.bodyMedium,
              ),
            ),
          if (mayAdd && widget.hospitalized)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('Đang ở bệnh viện, trở về rồi mới giao việc được.', style: text.bodyMedium),
            ),
          if (canAdd)
            SizedBox(
              height: 52,
              child: OutlinedButton(onPressed: _add, child: const Text('Giao việc tiếp theo')),
            ),
        ],
      ),
    );
  }
}

class _FollowUpForm extends StatefulWidget {
  const _FollowUpForm({required this.api, required this.incidentId, required this.residentId});

  final ApiClient api;
  final int incidentId;
  final int residentId;

  @override
  State<_FollowUpForm> createState() => _FollowUpFormState();
}

class _FollowUpFormState extends State<_FollowUpForm> {
  final _content = TextEditingController();
  final _performer = TextEditingController();
  final _key = newIdempotencyKey();
  List<Map<String, dynamic>> _types = const [];
  int? _typeId;
  DateTime _at = DateTime.now().add(const Duration(hours: 1));
  String _importance = 'MANDATORY';
  String? _error;
  bool _submitted = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _loadTypes();
  }

  @override
  void dispose() {
    _content.dispose();
    _performer.dispose();
    super.dispose();
  }

  Future<void> _loadTypes() async {
    try {
      final rows = (await widget.api.getList('/task-types')).whereType<Map<String, dynamic>>();
      if (mounted) setState(() => _types = rows.where((t) => t['status'] == 'ACTIVE').toList());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _chooseTime() async {
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (picked == null || !mounted) return;
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    // Giờ đã qua là việc cho ngày mai
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    setState(() => _at = at);
  }

  Future<void> _submit() async {
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (_typeId == null || _content.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final performer = int.tryParse(_performer.text.trim());
      await widget.api.post(
        '/care-tasks/ad-hoc',
        {
          'residentId': widget.residentId,
          'taskTypeId': _typeId,
          'basis': {'type': 'INCIDENT_FOLLOW_UP', 'id': widget.incidentId},
          'content': _content.text.trim(),
          'plannedAt': _at.toUtc().toIso8601String(),
          'importance': _importance,
          if (performer != null) 'performerId': performer else 'shared': true,
        },
        headers: {'Idempotency-Key': _key},
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiUnreachable {
      if (mounted) setState(() => _error = 'Mất kết nối, chưa giao được việc. Thử lại khi có mạng.');
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String two(int n) => n.toString().padLeft(2, '0');
    final day = _at.day == DateTime.now().day ? 'hôm nay' : 'ngày mai';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Giao việc tiếp theo', style: text.titleLarge),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _typeId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Loại công việc',
                errorText: _submitted && _typeId == null ? 'Chọn loại công việc' : null,
              ),
              items: [for (final t in _types) DropdownMenuItem(value: t['id'] as int, child: Text('${t['name']}'))],
              onChanged: (v) => setState(() => _typeId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _content,
              maxLength: 1000,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Việc cần làm',
                counterText: '',
                errorText: _submitted && _content.text.trim().isEmpty ? 'Nhập việc cần làm' : null,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _chooseTime, child: Text('Làm lúc ${two(_at.hour)}:${two(_at.minute)} $day')),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'NORMAL', label: Text('Thường')),
                ButtonSegment(value: 'IMPORTANT', label: Text('Quan trọng')),
                ButtonSegment(value: 'MANDATORY', label: Text('Bắt buộc')),
              ],
              selected: {_importance},
              onSelectionChanged: (v) => setState(() => _importance = v.first),
            ),
            const SizedBox(height: 12),
            PersonPickerField(
              load: () => loadStaffOptions(widget.api),
              controller: _performer,
              label: 'Người làm (không bắt buộc)',
              fallbackLabel: 'Mã nhân viên làm (không bắt buộc)',
              helperText: 'Không chọn thì là việc chung của tầng.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: FilledButton(onPressed: _busy ? null : _submit, child: const Text('Lưu việc tiếp theo')),
            ),
          ],
        ),
      ),
    );
  }
}
