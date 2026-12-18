import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import 'change_request_history_screen.dart';
import 'change_request_screen.dart';

/// Lối vào "Điều chỉnh hợp đồng" của người đại diện (BF-08): gửi đề nghị mới và theo dõi từng bước các đề nghị đã gửi
/// (gửi → Hành chính hoàn thiện → Quản lý viện duyệt → ký phụ lục → có hiệu lực). Gửi xong quay lại thì tải lại danh sách.
/// Không còn mục "Chờ bạn xác nhận": gia đình đồng ý bằng việc ký phụ lục (Q-555).
class ChangeRequestsHome extends StatefulWidget {
  const ChangeRequestsHome({super.key, required this.api, required this.residentId});

  final ApiClient api;
  final int residentId;

  @override
  State<ChangeRequestsHome> createState() => _ChangeRequestsHomeState();
}

class _ChangeRequestsHomeState extends State<ChangeRequestsHome> {
  var _reload = 0;

  Future<void> _new() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Đề nghị mới')),
          body: ChangeRequestScreen(api: widget.api, residentId: widget.residentId),
        ),
      ),
    );
    if (mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: FilledButton.icon(onPressed: _new, icon: const Icon(Icons.add), label: const Text('Gửi đề nghị mới')),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text('Đề nghị đã gửi', style: text.titleMedium),
        ),
        Expanded(
          child: ChangeRequestHistory(key: ValueKey(_reload), api: widget.api, residentId: widget.residentId),
        ),
      ],
    );
  }
}
