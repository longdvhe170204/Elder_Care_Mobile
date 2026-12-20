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

const _careLevels = {'BASIC': 'Cơ bản', 'REGULAR': 'Thường xuyên', 'SPECIAL': 'Đặc biệt'};

const _changeTypes = {
  'RESIDENCE_TYPE': 'Loại lưu trú',
  'CARE_LEVEL': 'Mức chăm sóc',
  'SERVICE': 'Dịch vụ',
  'DURATION': 'Ngày kết thúc',
  'BED': 'Loại phòng',
  'ARRIVAL_SCHEDULE': 'Lịch đến',
};

const _addendumStatus = {
  'PENDING_SIGNATURE': ('Chờ ký', StatusTone.attention),
  'SIGNED': ('Đã ký', StatusTone.attention),
  'APPLIED': ('Đã áp dụng', StatusTone.settled),
  'APPLY_FAILED': ('Áp dụng không thành', StatusTone.neutral),
};

const _residenceTypes = {
  'LONG_TERM_RESIDENTIAL': 'Nội trú dài hạn',
  'SHORT_TERM_RESIDENTIAL': 'Nội trú ngắn ngày',
  'DAY_CARE': 'Bán trú',
};

/// Hợp đồng của những người cao tuổi mà người đại diện đại diện (004 T038; FR-028). Lấy từ cổng người thân
/// (`GET /family-portal/residents`, rồi `GET /family-portal/residents/{id}/contract`) vì endpoint `/contracts` là của
/// nhân viên và trả 403 với người thân. Chỉ xem. Phụ lục lấy từ các yêu cầu điều chỉnh có phụ lục
/// (`GET /residency-change-requests?contractId=`, D yêu cầu 2026-12-20); đặt cọc chưa hiện.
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
  // Dòng chi phí đang áp dụng theo hợp đồng (cổng trả `details[].services`), khóa là mã hợp đồng
  final Map<int, List<Map<String, dynamic>>> _services = {};
  // Phụ lục của hợp đồng (D yêu cầu 2026-12-20): lấy từ yêu cầu điều chỉnh có phụ lục, bỏ phụ lục đã hủy
  final Map<int, List<Map<String, dynamic>>> _addenda = {};
  int? _openingFile;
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
        for (final d in (body['details'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>()) {
          _services[d['contractId'] as int] = (d['services'] as List<dynamic>? ?? []).cast<Map<String, dynamic>>();
        }
      }
      for (final c in all) {
        try {
          final rows = (await widget.api.getList('/residency-change-requests?contractId=${c['id']}'))
              .cast<Map<String, dynamic>>()
              .where((r) => r['addendum'] is Map && (r['addendum'] as Map)['status'] != 'CANCELLED')
              .toList()
            ..sort(
              (a, b) => ((a['addendum'] as Map)['addendumNo'] as int? ?? 0).compareTo(
                (b['addendum'] as Map)['addendumNo'] as int? ?? 0,
              ),
            );
          _addenda[c['id'] as int] = rows;
        } on Exception {
          // không tải được phụ lục thì vẫn hiện hợp đồng
        }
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

  Future<void> _openAddendum(Map<String, dynamic> addendum) async {
    final fileId = addendum['signedFileId'] as int;
    setState(() => _openingFile = fileId);
    try {
      final bytes = await widget.api.getBytes('/files/$fileId');
      final (ext, mime) = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
          ? ('png', 'image/png')
          : bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8
          ? ('jpg', 'image/jpeg')
          : ('pdf', 'application/pdf');
      await widget.share(bytes, 'phu-luc-${addendum['addendumNo'] ?? fileId}.$ext', mime);
    } on Exception catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(backendMessage(e))));
    } finally {
      if (mounted) setState(() => _openingFile = null);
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
              services: _services[contracts[i]['id']] ?? const [],
              addenda: _addenda[contracts[i]['id']] ?? const [],
              openingFile: _openingFile,
              onOpenAddendum: _openAddendum,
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

Widget _addendumRowOf(
  ThemeData theme,
  Map<String, dynamic> r,
  int? openingFile,
  void Function(Map<String, dynamic>) onOpen,
) {
  final a = r['addendum'] as Map<String, dynamic>;
  final no = a['addendumNo'] as int?;
  final (label, tone) = _addendumStatus[a['status']] ?? ('${a['status']}', StatusTone.neutral);
  final types = ((r['changeTypes'] as List<dynamic>?) ?? []).map((t) => _changeTypes[t] ?? '$t').join(', ');
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Phụ lục ${no == null ? '' : no.toString().padLeft(2, '0')}'
                '${a['effectiveDate'] is String ? ' · hiệu lực ${formatDate(a['effectiveDate'] as String)}' : ''}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            StatusPill(label: label, tone: tone),
          ],
        ),
        if (types.isNotEmpty) Text(types, style: theme.textTheme.bodySmall),
        // Q-562: chỉ khi đã ký mới xem được phụ lục
        if (a['signedFileId'] is int)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: openingFile != null ? null : () => onOpen(a),
              icon: const Icon(LucideIcons.fileText),
              label: Text(openingFile == a['signedFileId'] ? 'Đang tải…' : 'Xem phụ lục đã ký'),
            ),
          ),
      ],
    ),
  );
}

// Số tiền có dấu chấm ngăn hàng nghìn, ví dụ 5.000.000
String _money(num v) => v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

// Hợp đồng chưa ký (Nháp) hoặc Đã hủy thì không có bản để xem (backend 404, 409)
const _signedStatuses = {'ACTIVE', 'ENDED', 'TERMINATED'};

class _ContractCard extends StatelessWidget {
  const _ContractCard({
    required this.contract,
    required this.services,
    required this.addenda,
    required this.openingFile,
    required this.onOpenAddendum,
    required this.opening,
    required this.onOpenPdf,
  });

  final Map<String, dynamic> contract;
  final List<Map<String, dynamic>> services;
  final List<Map<String, dynamic>> addenda;
  final int? openingFile;
  final void Function(Map<String, dynamic> addendum) onOpenAddendum;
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
            if (contract['careLevel'] != null)
              Text(
                'Mức chăm sóc: ${_careLevels[contract['careLevel']] ?? contract['careLevel']}',
                style: theme.textTheme.bodyMedium,
              ),
            // Kiểm thử BF-08 2026-12-20: người đại diện thấy chi phí đang áp dụng trước và sau khi điều chỉnh
            if (services.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final s in services)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text('${s['name']}', style: theme.textTheme.bodySmall)),
                      Text(
                        '${_money(s['unitPrice'] as num)} đ/${s['unit']}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
            ],
            if (addenda.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Phụ lục', style: theme.textTheme.titleSmall),
              for (final r in addenda) _addendumRowOf(theme, r, openingFile, onOpenAddendum),
            ],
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
