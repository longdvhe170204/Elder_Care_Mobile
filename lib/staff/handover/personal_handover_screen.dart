import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/format/date_time.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/page_body.dart';
import '../../common/widgets/status_pill.dart';
import '../incidents/bf06_shared.dart' show newIdempotencyKey;

// Q-476: Trưởng tầng duyệt và chỉ định người nhận; người được chỉ định bấm Nhận mới chuyển cả gói.
// Điều kiện vai trò, tầng, ca và chứng chỉ được kiểm ở backend.
class PersonalHandoverScreen extends StatefulWidget {
  const PersonalHandoverScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<PersonalHandoverScreen> createState() => _PersonalHandoverScreenState();
}

class _PersonalHandoverScreenState extends State<PersonalHandoverScreen> {
  List<Map<String, dynamic>> _bundles = [];
  int? _shiftId;
  bool _loading = true, _busy = false;
  bool _hasLoaded = false;
  final _keys = <String, String>{};
  final _recipients = <String, int>{};
  int _loadVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    try {
      final shifts = (await widget.api.getList('/me/shifts')).cast<Map<String, dynamic>>();
      final bundles = (await widget.api.getList('/personal-handovers')).cast<Map<String, dynamic>>();
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _shiftId = shifts
            .where((s) => (s['allowedCommands'] as List<dynamic>? ?? []).contains('createPersonalHandover'))
            .map((s) => s['id'] as int)
            .firstOrNull;
        _bundles = bundles;
        _recipients.removeWhere(
          (key, id) => !bundles.any(
            (b) =>
                b['key'] == key &&
                (b['recipients'] as List<dynamic>? ?? []).any(
                  (dynamic r) => (r as Map<String, dynamic>)['staffId'] == id,
                ),
          ),
        );
        _hasLoaded = true;
        _loading = false;
      });
    } on Exception catch (e) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _loading = false;
        });
        _notice(backendMessage(e));
      }
    }
  }

  Future<void> _run(String key, Future<void> Function(String idempotency) command, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await command(_keys.putIfAbsent(key, newIdempotencyKey));
      _keys.remove(key);
      if (mounted) _notice(done);
      await _load();
    } on Exception catch (e) {
      if (mounted) _notice(backendMessage(e));
      // Đơn có thể đã bị người giao hủy hoặc đã được duyệt ở nơi khác: tải lại để bỏ đơn cũ và nút không còn dùng được.
      if (mounted && e is ApiProblem && e.status == 409) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _give() => _run(
    'give',
    (key) => widget.api.post('/shifts/$_shiftId/personal-handover', {}, headers: {'Idempotency-Key': key}),
    'Đã gửi đơn, chờ Trưởng tầng duyệt và chỉ định người nhận.',
  );

  Future<void> _receive(Map<String, dynamic> bundle) => _run(
    'receive:${bundle['key']}',
    (key) => widget.api.post('/personal-handovers/${bundle['key']}/receive', {}, headers: {'Idempotency-Key': key}),
    'Đã nhận ${(bundle['items'] as List).length} việc từ ${bundle['fromName']}.',
  );

  bool _allowed(Map<String, dynamic> bundle, String command) =>
      (bundle['allowedCommands'] as List<dynamic>? ?? []).contains(command);

  Future<void> _approve(Map<String, dynamic> bundle) => _run(
    'approve:${bundle['key']}:${_recipients[bundle['key']]}',
    (key) => widget.api.post(
      '/personal-handovers/${bundle['key']}/approve',
      {'staffId': _recipients[bundle['key']]},
      headers: {'Idempotency-Key': key},
    ),
    'Đã duyệt, chờ người được chỉ định nhận.',
  );

  Widget _actions(Map<String, dynamic> bundle) {
    final recipients = (bundle['recipients'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_allowed(bundle, 'approve')) ...[
          DropdownButtonFormField<int>(
            key: ValueKey('recipient:${bundle['key']}:${_recipients[bundle['key']]}'),
            decoration: const InputDecoration(labelText: 'Người nhận bàn giao'),
            icon: const ExcludeSemantics(child: Icon(LucideIcons.chevronDown, size: 20)),
            isExpanded: true,
            initialValue: _recipients[bundle['key']],
            items: [
              for (final person in recipients)
                DropdownMenuItem<int>(
                  value: person['staffId'] as int,
                  child: Text(
                    "${person['fullName']} · ${person['role'] == 'NURSING_STAFF' ? 'Điều dưỡng' : 'Nhân viên chăm sóc'}",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    if (value != null) _recipients[bundle['key'] as String] = value;
                  }),
          ),
          const SizedBox(height: 12),
          if (recipients.isEmpty)
            const Text('Chưa có người đủ điều kiện nhận. Kiểm tra lịch ca và chứng chỉ rồi tải lại.'),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy || !_recipients.containsKey(bundle['key']) ? null : () => _approve(bundle),
            child: const Text('Duyệt và chỉ định'),
          ),
        ],
        if (_allowed(bundle, 'receive'))
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy ? null : () => _receive(bundle),
            child: Text("Nhận ${(bundle['items'] as List).length} việc"),
          ),
        if (_allowed(bundle, 'cancel'))
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _busy
                ? null
                : () => _run(
                    'cancel:${bundle['key']}',
                    (_) => widget.api.requestResponse('DELETE', "/shifts/${bundle['shiftId']}/personal-handover"),
                    'Đã hủy bàn giao.',
                  ),
            child: const Text('Hủy bàn giao'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_loading) {
      return Center(
        child: Semantics(label: 'Đang tải bàn giao', child: const CircularProgressIndicator()),
      );
    }
    final mine = _bundles.where((b) => b['mine'] == true).firstOrNull;
    final pending = _bundles.where((b) => b['mine'] != true && _allowed(b, 'approve')).toList();
    final assigned = _bundles.where((b) => b['mine'] != true && _allowed(b, 'receive')).toList();
    return RefreshIndicator(
      onRefresh: () async {
        if (!_busy) await _load();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          PageBody(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_hasLoaded) ...[
                  const _EmptyState(
                    title: 'Chưa tải được đơn bàn giao',
                    description: 'Thử lại hoặc kéo xuống để tải lại danh sách.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    onPressed: _busy ? null : _load,
                    child: const Text('Thử lại'),
                  ),
                ] else ...[
                  Text('Việc của bạn', style: text.titleMedium),
                  const SizedBox(height: 8),
                  if (mine != null)
                    _Bundle(title: 'Đơn bàn giao của bạn', bundle: mine, action: _actions(mine))
                  else if (_shiftId == null)
                    const _EmptyState(
                      title: 'Bạn không có ca đang diễn ra',
                      description: 'Khi ca bắt đầu, bạn có thể lập đơn bàn giao việc còn lại tại đây.',
                    )
                  else
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Bàn giao trước khi rời ca', style: text.titleMedium),
                            const SizedBox(height: 8),
                            Text(
                              'Trưởng tầng duyệt và chỉ định người nhận. Trách nhiệm chỉ chuyển khi người đó bấm Nhận.',
                              style: text.bodyMedium,
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                              onPressed: _busy ? null : _give,
                              child: const Text('Bàn giao việc còn lại', textAlign: TextAlign.center),
                            ),
                          ],
                        ),
                      ),
                    ),
                  for (final group in [('Chờ bạn duyệt', pending), ('Việc được giao cho bạn', assigned)])
                    if (group.$2.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(group.$1, style: text.titleMedium),
                      const SizedBox(height: 8),
                      for (final bundle in group.$2) ...[
                        _Bundle(
                          key: ValueKey(bundle['key']),
                          title: '${bundle['fromName']} bàn giao ${(bundle['items'] as List).length} việc',
                          bundle: bundle,
                          action: _actions(bundle),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                ],
                if (_busy) ...[
                  const SizedBox(height: 12),
                  Semantics(liveRegion: true, label: 'Đang xử lý bàn giao', child: const LinearProgressIndicator()),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bundle extends StatelessWidget {
  const _Bundle({super.key, required this.title, required this.bundle, required this.action});

  final String title;
  final Map<String, dynamic> bundle;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final items = (bundle['items'] as List).cast<Map<String, dynamic>>();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleSmall),
            const SizedBox(height: 8),
            StatusPill(
              label: bundle['status'] == 'APPROVED' ? 'Đã duyệt, chờ nhận' : 'Chờ Trưởng tầng duyệt',
              tone: StatusTone.attention,
            ),
            const SizedBox(height: 8),
            Text('Người giao: ${bundle['fromName']}', style: text.bodyMedium),
            Text(
              'Lập lúc ${formatDateTime(DateTime.parse(bundle['givenAt'] as String))}',
              style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            _Progress(approved: bundle['status'] == 'APPROVED'),
            const SizedBox(height: 16),
            Text('Người được chỉ định: ${bundle['assignedName'] ?? 'Chưa chỉ định'}', style: text.bodyMedium),
            const SizedBox(height: 16),
            Text('Việc trong đơn (${items.length})', style: text.titleSmall),
            const SizedBox(height: 8),
            for (final item in items) ...[
              Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
              _HandoverItem(item: item),
            ],
            const SizedBox(height: 16),
            action,
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.title, required this.description});

  final String title, description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            ExcludeSemantics(child: Icon(LucideIcons.calendar, color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.approved});

  final bool approved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = [
      ('Lập đơn', 'Đã lập', true),
      ('Duyệt', approved ? 'Đã duyệt' : 'Chờ duyệt', approved),
      ('Nhận', approved ? 'Chờ nhận' : 'Chưa đến bước', false),
    ];
    Widget step(int index) {
      final (title, status, completed) = steps[index];
      final ink = completed ? theme.extension<Tones>()!.settledInk : theme.colorScheme.onSurfaceVariant;
      return Semantics(
        label: 'Bước ${index + 1}: $title, $status',
        child: ExcludeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(completed ? LucideIcons.circleCheck : LucideIcons.circle, size: 20, color: ink),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.labelLarge),
                    Text(status, style: theme.textTheme.labelSmall?.copyWith(color: ink)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(1) > 1.3) {
          return Column(
            children: [
              for (var i = 0; i < steps.length; i++) ...[if (i > 0) const SizedBox(height: 12), step(i)],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ExcludeSemantics(
                    child: Icon(LucideIcons.chevronRight, size: 16, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              Expanded(child: step(i)),
            ],
          ],
        );
      },
    );
  }
}

class _HandoverItem extends StatelessWidget {
  const _HandoverItem({required this.item});

  final Map<String, dynamic> item;

  static const _types = {
    'MEDICATION_DOSE': 'Liều thuốc',
    'CARE_TASK': 'Chăm sóc',
    'INCIDENT': 'Sự cố',
    'ALERT': 'Cảnh báo',
  };
  static const _statuses = {
    'SCHEDULED': 'Chưa đến giờ',
    'LATE': 'Trễ',
    'MISSED': 'Bỏ lỡ',
    'ADMINISTERED': 'Đã dùng',
    'REFUSED': 'Từ chối',
    'NOT_ADMINISTERED': 'Không thực hiện',
    'SUSPENDED': 'Tạm dừng',
    'DISPENSED_FOR_TRIP': 'Mang theo',
    'UNAVAILABLE': 'Không còn trong lịch',
    'NOT_YET_DUE': 'Chưa đến hạn',
    'DUE': 'Đến hạn',
    'OVERDUE': 'Quá hạn',
    'COMPLETED': 'Hoàn thành',
    'COMPLETED_LATE': 'Hoàn thành trễ',
    'NOT_PERFORMED': 'Không thực hiện',
    'CANCELLED': 'Đã hủy',
    'NEW': 'Mới',
    'ESCALATED': 'Leo thang',
    'RECEIVED': 'Đã tiếp nhận',
    'IN_PROGRESS': 'Đang xử lý',
    'MONITORING': 'Đang theo dõi',
    'CLOSED': 'Đã đóng',
    'VOIDED': 'Đã hủy',
    'CONVERTED_TO_INCIDENT': 'Đã chuyển sự cố',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = item['status'] as String;
    final tone = switch (status) {
      'OVERDUE' => StatusTone.urgent,
      'NEW' || 'ESCALATED' || 'DUE' => StatusTone.attention,
      'COMPLETED' || 'COMPLETED_LATE' || 'CLOSED' => StatusTone.settled,
      _ => StatusTone.neutral,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item['title'] as String, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _types[item['type']] ?? 'Công việc',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                StatusPill(label: _statuses[status] ?? 'Chưa rõ trạng thái', tone: tone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
