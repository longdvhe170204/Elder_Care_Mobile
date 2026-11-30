import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../incidents/bf06_shared.dart' show newIdempotencyKey;

// Bàn giao việc còn lại giữa ca (Q-467): người giao bấm một nút, không chọn người nhận; người cùng vai trò, cùng tầng,
// ca này hoặc ca sau thấy gói ở "Chờ bạn nhận" và bấm Nhận một lần lấy cả gói. Mọi điều kiện kiểm ở backend.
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final shifts = (await widget.api.getList('/me/shifts')).cast<Map<String, dynamic>>();
      final bundles = (await widget.api.getList('/personal-handovers')).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _shiftId = shifts.where((s) => s['status'] == 'IN_PROGRESS').map((s) => s['id'] as int).firstOrNull;
        _bundles = bundles;
        _loading = false;
      });
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = backendMessage(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _run(String key, Future<void> Function(String idempotency) command, String done) async {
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
    'Đã bàn giao, chờ đồng nghiệp bấm Nhận.',
  );

  Future<void> _cancel() =>
      _run('cancel', (_) => widget.api.requestResponse('DELETE', '/shifts/$_shiftId/personal-handover'), 'Đã hủy bàn giao.');

  Future<void> _receive(Map<String, dynamic> bundle) => _run(
    'receive:${bundle['key']}',
    (key) => widget.api.post('/personal-handovers/${bundle['key']}/receive', {}, headers: {'Idempotency-Key': key}),
    'Đã nhận ${(bundle['items'] as List).length} việc từ ${bundle['fromName']}.',
  );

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
            _Bundle(
              title: 'Đang chờ người nhận',
              bundle: mine,
              action: OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Hủy bàn giao')),
            )
          else ...[
            Text(
              'Phải rời ca giữa chừng? Bấm bàn giao, đồng nghiệp cùng tầng đã nhận lời sẽ bấm Nhận để làm tiếp.',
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
          Text('Chờ bạn nhận', style: text.titleMedium),
          const SizedBox(height: 8),
          if (others.isEmpty) Text('Không có việc nào đang chờ bạn nhận.', style: text.bodyMedium),
          for (final bundle in others) ...[
            _Bundle(
              title: '${bundle['fromName']} bàn giao ${(bundle['items'] as List).length} việc',
              bundle: bundle,
              action: FilledButton(
                onPressed: _busy ? null : () => _receive(bundle),
                child: Text('Nhận ${(bundle['items'] as List).length} việc'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (_done != null) ...[const SizedBox(height: 16), Text(_done!, style: text.bodyMedium)],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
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
