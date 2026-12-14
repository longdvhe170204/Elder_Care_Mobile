import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/widgets/header_app_bar.dart';

const _textures = {'REGULAR': 'Thường', 'SOFT': 'Mềm', 'PUREED': 'Xay nhuyễn'};

/// Chế độ ăn đang áp dụng của một người cao tuổi (Q-523, BR-M08-14): nhân viên đối chiếu khi phục vụ. Chỉ xem, cùng chữ
/// với web; chỉ trực tuyến. Máy chủ chỉ trả cho người được xem (Nhân viên chăm sóc: người được phân công).
class ResidentDietScreen extends StatefulWidget {
  const ResidentDietScreen({super.key, required this.api, required this.residentId});

  final ApiClient api;
  final int residentId;

  @override
  State<ResidentDietScreen> createState() => _ResidentDietScreenState();
}

/// Bản đang áp dụng kèm tên chế độ và tên thực phẩm cần tránh.
class _Diet {
  const _Diet(this.name, this.texture, this.restrictions, this.instruction, this.isDefault);

  final String name;
  final String texture;
  final List<String> restrictions;
  final String? instruction;
  final bool isDefault;
}

class _ResidentDietScreenState extends State<ResidentDietScreen> {
  _Diet? _diet;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final assignments = (await widget.api.getList(
        '/residents/${widget.residentId}/diet-assignments',
      )).cast<Map<String, dynamic>>();
      final current = assignments.where((a) => a['status'] == 'ACTIVE' || a['isDefault'] == true).firstOrNull;
      _Diet? diet;
      if (current != null) {
        final diets = (await widget.api.getList('/nutrition/diets')).cast<Map<String, dynamic>>();
        final allergens = {
          for (final a in (await widget.api.getList('/catalogs/allergens')).cast<Map<String, dynamic>>())
            a['id']: a['name'] as String,
        };
        final chosen = diets.where((d) => d['id'] == current['dietId']).firstOrNull;
        final restricted = {
          ...?(chosen?['restrictions'] as List<dynamic>?),
          ...?(current['personalRestrictions'] as List<dynamic>?),
        };
        diet = _Diet(
          chosen?['name'] as String? ?? 'Chế độ ăn #${current['dietId']}',
          _textures[current['texture']] ?? '${current['texture']}',
          [for (final id in restricted) allergens[id] ?? '#$id'],
          current['personalInstruction'] as String?,
          current['isDefault'] == true,
        );
      }
      if (mounted) {
        setState(() {
          _diet = diet;
          _loading = false;
        });
      }
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final diet = _diet;
    return Scaffold(
      appBar: headerAppBar(context, title: 'Chế độ ăn'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ...[
                  Text(backendMessage(_error!), style: text.bodyLarge),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Thử lại')),
                ] else if (diet == null)
                  Text('Chưa có chế độ ăn đang áp dụng.', style: text.bodyLarge)
                else ...[
                  Semantics(header: true, child: Text(diet.name, style: text.titleLarge)),
                  if (diet.isDefault) Text('Chế độ mặc định của viện', style: text.bodyMedium),
                  const SizedBox(height: 12),
                  Text('Kết cấu: ${diet.texture}', style: text.bodyLarge),
                  Text(
                    'Hạn chế: ${diet.restrictions.isEmpty ? 'Không có' : diet.restrictions.join(', ')}',
                    style: text.bodyLarge,
                  ),
                  if (diet.instruction != null && diet.instruction!.isNotEmpty)
                    Text('Hướng dẫn: ${diet.instruction}', style: text.bodyLarge),
                ],
              ],
            ),
    );
  }
}
