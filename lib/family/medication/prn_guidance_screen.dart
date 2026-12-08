import 'dart:math';
import 'package:flutter/material.dart';
import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';

/// 006 Q-504: hướng dẫn dùng thuốc khi cần viện đã ghi theo lời gia đình. Người đại diện xác nhận đúng hoặc báo chỗ chưa
/// đúng (bắt buộc ghi), mỗi hướng dẫn một lần. Không chặn việc dùng thuốc; báo sai thì viện xem lại đơn.
class PrnGuidanceScreen extends StatefulWidget {
  const PrnGuidanceScreen({super.key, required this.api, required this.residentId});
  final ApiClient api;
  final int residentId;
  @override
  State<PrnGuidanceScreen> createState() => _PrnGuidanceScreenState();
}

class _PrnGuidanceScreenState extends State<PrnGuidanceScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  String? _message;
  bool _denied = false;
  bool _busy = false;
  final Map<String, String> _keys = {};

  String get _base => '/family-portal/residents/${widget.residentId}/prn-guidance';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.getList(_base);
      if (mounted) {
        setState(() {
          _rows = rows.cast<Map<String, dynamic>>();
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = backendMessage(error);
          if (error is ApiProblem && error.status == 403) {
            _denied = true;
            _rows = null;
          }
        });
      }
    }
  }

  Future<void> _decide(Map<String, dynamic> row, bool agree) async {
    if (_busy) return;
    var note = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: Text(agree ? 'Xác nhận hướng dẫn đúng' : 'Báo hướng dẫn chưa đúng'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_summary(row)),
                if (!agree)
                  TextField(
                    maxLength: 2000,
                    decoration: const InputDecoration(labelText: 'Điểm chưa đúng (bắt buộc)'),
                    onChanged: (value) => refresh(() {
                      note = value;
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Quay lại')),
            FilledButton(
              onPressed: !agree && note.trim().isEmpty ? null : () => Navigator.pop(context, true),
              child: Text(agree ? 'Xác nhận' : 'Gửi báo sai'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final key = _keys.putIfAbsent('${row['prescriptionId']}:$agree:${note.trim()}', _uuid);
      await widget.api.post(
        '$_base/${row['prescriptionId']}/decision',
        {'agree': agree, if (!agree) 'note': note.trim()},
        headers: {'Idempotency-Key': key},
      );
      if (mounted) {
        setState(() {
          _message = agree ? 'Đã xác nhận hướng dẫn.' : 'Đã gửi báo sai. Viện sẽ xem lại đơn.';
        });
      }
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = backendMessage(error);
        });
      }
      if (error is ApiProblem && error.status == 409) await _load();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (_denied)
        const Text('Chỉ người đại diện xem và xác nhận hướng dẫn dùng thuốc.')
      else ...[
        if (_error != null) Semantics(liveRegion: true, child: Text(_error!)),
        if (_message != null) Semantics(liveRegion: true, child: Text(_message!)),
        if (_rows == null)
          const Center(child: CircularProgressIndicator())
        else if (_rows!.isEmpty)
          const Text('Chưa có hướng dẫn dùng thuốc khi cần nào.')
        else
          for (final row in _rows!)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row['medicationName'] as String? ?? 'Thuốc', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(_summary(row)),
                    const SizedBox(height: 8),
                    if (row['decision'] == 'AGREE')
                      const Text('Bạn đã xác nhận hướng dẫn này.')
                    else if (row['decision'] == 'DISPUTE')
                      Text('Bạn đã báo chưa đúng: ${row['decisionNote'] ?? ''}')
                    else
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(onPressed: _busy ? null : () => _decide(row, true), child: const Text('Đúng')),
                          OutlinedButton(
                            onPressed: _busy ? null : () => _decide(row, false),
                            child: const Text('Chưa đúng'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
      ],
    ],
  );
}

String _summary(Map<String, dynamic> row) {
  final dose = '${row['dosage'] ?? ''} ${row['dosageUnit'] ?? ''}'.trim();
  final gap = row['minIntervalMinutes'] is num ? ((row['minIntervalMinutes'] as num) / 60).toStringAsFixed(0) : '?';
  final by = row['guidedBy'] as String?;
  return [
    'Dùng khi: ${row['indication'] ?? ''}',
    'Mỗi lần $dose, cách ít nhất $gap giờ, tối đa ${row['maxDosesPer24h'] ?? '?'} lần trong 24 giờ',
    if (by != null && by.isNotEmpty) 'Người hướng dẫn: $by',
  ].join('\n');
}

String _uuid() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
