import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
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
  String? _error, _done;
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
        _error = null;
        _loading = false;
      });
    } on Exception catch (e) {
      if (mounted && version == _loadVersion) {
        setState(() {
          _error = backendMessage(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(String key, Future<void> Function(String idempotency) command, String done) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
    });
    try {
      await command(_keys.putIfAbsent(key, newIdempotencyKey));
      _keys.remove(key);
      if (mounted) setState(() => _done = done);
      await _load();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
            decoration: const InputDecoration(labelText: 'Người nhận bàn giao'),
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
            onPressed: _busy || !_recipients.containsKey(bundle['key']) ? null : () => _approve(bundle),
            child: const Text('Duyệt và chỉ định'),
          ),
        ],
        if (_allowed(bundle, 'receive'))
          FilledButton(
            onPressed: _busy ? null : () => _receive(bundle),
            child: Text("Nhận ${(bundle['items'] as List).length} việc"),
          ),
        if (_allowed(bundle, 'cancel'))
          OutlinedButton(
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    final mine = _bundles.where((b) => b['mine'] == true).firstOrNull;
    final others = _bundles.where((b) => b['mine'] != true).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Việc của bạn', style: text.titleMedium),
          const SizedBox(height: 8),
          if (mine != null)
            _Bundle(title: 'Đơn bàn giao của bạn', bundle: mine, action: _actions(mine))
          else ...[
            Text(
              'Lập đơn bàn giao việc còn lại. Trưởng tầng duyệt và chỉ định người nhận; người đó bấm Nhận mới chuyển trách nhiệm.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy || _shiftId == null ? null : _give,
              child: const Text('Bàn giao việc còn lại'),
            ),
            if (_shiftId == null) ...[
              const SizedBox(height: 8),
              Text('Bạn không có ca đang diễn ra.', style: text.bodySmall),
            ],
          ],
          const SizedBox(height: 24),
          Text('Đơn cần xử lý', style: text.titleMedium),
          const SizedBox(height: 8),
          if (others.isEmpty) Text('Không có đơn bàn giao cần xử lý.', style: text.bodyMedium),
          for (final bundle in others) ...[
            _Bundle(
              title: '${bundle['fromName']} bàn giao ${(bundle['items'] as List).length} việc',
              bundle: bundle,
              action: _actions(bundle),
            ),
            const SizedBox(height: 8),
          ],
          if (_done != null) ...[const SizedBox(height: 16), Text(_done!, style: text.bodyMedium)],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
            OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Thử lại')),
          ],
        ],
      ),
    );
  }
}

class _Bundle extends StatelessWidget {
  const _Bundle({required this.title, required this.bundle, required this.action});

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
            Text(
              bundle['status'] == 'APPROVED' ? 'Đã duyệt, chờ nhận' : 'Chờ Trưởng tầng duyệt',
              style: text.bodyMedium,
            ),
            if (bundle['assignedName'] != null)
              Text('Người được chỉ định: ${bundle['assignedName']}', style: text.bodyMedium),
            const SizedBox(height: 8),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• ${item['title']}', style: text.bodyMedium),
              ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerRight, child: action),
          ],
        ),
      ),
    );
  }
}
