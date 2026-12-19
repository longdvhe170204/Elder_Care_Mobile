import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/format/date_time.dart';
import '../../common/widgets/status_pill.dart';
import '../balance/family_documents_screen.dart' show FileSharer, shareFile;

const _contractStatus = {
  'DRAFT': ('Nháp', StatusTone.neutral),
  'PENDING_SIGNATURE': ('Chờ ký', StatusTone.attention),
  'ACTIVE': ('Hiệu lực', StatusTone.settled),
  'ENDED': ('Kết thúc', StatusTone.neutral),
  'TERMINATED': ('Chấm dứt', StatusTone.neutral),
  'CANCELLED': ('Đã hủy', StatusTone.neutral),
};

const _residenceTypes = {
  'LONG_TERM_RESIDENTIAL': 'Nội trú dài hạn',
  'SHORT_TERM_RESIDENTIAL': 'Nội trú ngắn ngày',
  'DAY_CARE': 'Bán trú',
};

/// Hợp đồng của những người cao tuổi mà người đại diện đại diện (004 T038; FR-028). Lấy từ cổng người thân
/// (`GET /family-portal/residents`, rồi `GET /family-portal/residents/{id}/contract`) vì endpoint `/contracts` là của
/// nhân viên và trả 403 với người thân. Chỉ xem. Phụ lục và đặt cọc của người thân chưa có endpoint trên cổng người
/// thân (xem danh sách việc còn lại, mục B), nên màn chưa hiện phần đó.
///
/// Q-558 (D chốt 2026-12-18): hợp đồng đã ký có nút "Xem bản hợp đồng (PDF)", tải cùng bản PDF Hành chính in
/// (`GET /contracts/{id}/document`, chỉ người đại diện) rồi mở bằng bảng chia sẻ như chứng từ 017.
class ContractScreen extends StatefulWidget {
  const ContractScreen({super.key, required this.api, this.share = shareFile});

  final ApiClient api;
  final FileSharer share;

  @override
  State<ContractScreen> createState() => _ContractScreenState();
}

class _ContractScreenState extends State<ContractScreen> {
  List<Map<String, dynamic>>? _contracts;
  Object? _error;
  int? _opening;

  Future<void> _openPdf(Map<String, dynamic> contract) async {
    final id = contract['id'] as int;
    setState(() => _opening = id);
    try {
      final bytes = await widget.api.getBytes('/contracts/$id/document');
      await widget.share(bytes, 'hop-dong-${contract['contractNumber'] ?? id}.pdf', 'application/pdf');
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(backendMessage(e))));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final residents = (await widget.api.getList('/family-portal/residents')).cast<Map<String, dynamic>>();
      final all = <Map<String, dynamic>>[];
      // Cổng chỉ trả hợp đồng của người cao tuổi mà người thân là người đại diện; cụ khác trả 403.
      for (final resident in residents.where((r) => r['representative'] == true)) {
        final body = await widget.api.get('/family-portal/residents/${resident['residentId']}/contract') ?? {};
        all.addAll((body['contracts'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>());
      }
      if (!mounted) return;
      setState(() {
        _contracts = all;
        _error = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(backendMessage(_error!), style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ],
        ),
      );
    }
    final contracts = _contracts;
    if (contracts == null) return const Center(child: CircularProgressIndicator());
    if (contracts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Chưa có hợp đồng nào.', style: text.bodyMedium),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: contracts.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) => i < contracts.length
          ? _ContractCard(
              contract: contracts[i],
              opening: _opening == contracts[i]['id'],
              onOpenPdf: _opening == null ? () => _openPdf(contracts[i]) : null,
            )
          : const _CareIncludesCard(),
    );
  }
}

/// Q-464 (nghiệp vụ 6.4): những việc đã gồm trong phí chăm sóc theo mức; cùng danh sách với cổng web
/// (`src/common/careIncludes.js` của kho web). Chăm sóc người yếu (sonde, thay băng, mở khí quản, oxy) là phụ phí riêng.
const careIncludes = [
  'Hỗ trợ vệ sinh cá nhân, tắm rửa',
  'Hỗ trợ ăn, đút ăn',
  'Ăn 4 bữa mỗi ngày theo chế độ ăn',
  'Giặt quần áo, ga gối',
  'Đo chỉ số hằng ngày theo lịch',
  'Xoa bóp, tập nhẹ và sinh hoạt chung theo lịch của viện',
];

class _CareIncludesCard extends StatelessWidget {
  const _CareIncludesCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Phí chăm sóc đã gồm', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final item in careIncludes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: theme.textTheme.bodyMedium),
                    Expanded(child: Text(item, style: theme.textTheme.bodyMedium)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Hợp đồng chưa ký (Nháp) hoặc Đã hủy thì không có bản để xem (backend 404, 409)
const _signedStatuses = {'ACTIVE', 'ENDED', 'TERMINATED'};

class _ContractCard extends StatelessWidget {
  const _ContractCard({required this.contract, required this.opening, required this.onOpenPdf});

  final Map<String, dynamic> contract;
  final bool opening;
  final VoidCallback? onOpenPdf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (statusLabel, tone) = _contractStatus[contract['status']] ?? ('${contract['status']}', StatusTone.neutral);
    // Ngày kết thúc sau gia hạn bằng phụ lục (currentEndDate); endDate là ngày gốc của hợp đồng
    final end = (contract['currentEndDate'] ?? contract['endDate']) as String?;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text('Hợp đồng ${contract['contractNumber'] ?? ''}', style: theme.textTheme.titleSmall),
                ),
                StatusPill(label: statusLabel, tone: tone),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${_residenceTypes[contract['residenceType']] ?? contract['residenceType']}, '
              'từ ${formatDate(contract['startDate'] as String)}${end == null ? '' : ' đến ${formatDate(end)}'}',
              style: theme.textTheme.bodyMedium,
            ),
            if (_signedStatuses.contains(contract['status'])) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onOpenPdf,
                icon: opening
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(LucideIcons.fileText),
                label: Text(opening ? 'Đang tải bản hợp đồng…' : 'Xem bản hợp đồng (PDF)'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
