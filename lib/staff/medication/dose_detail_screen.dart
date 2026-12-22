import 'package:flutter/material.dart';

import '../../common/format/date_time.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/header_app_bar.dart';
import '../../common/widgets/page_body.dart';
import '../../common/widgets/status_pill.dart';
import 'medication_labels.dart';

/// Xem lại một liều không ghi được nữa hoặc chưa tới lúc ghi: trạng thái, kết quả đã ghi, người ghi. Chỉ đọc.
class DoseDetailScreen extends StatelessWidget {
  const DoseDetailScreen({super.key, required this.item, required this.accountId, this.queuedType});

  /// Liều đã ghép (xem `MedicationRoundRepository`).
  final Map<String, dynamic> item;
  final int accountId;

  /// Kết quả đã ghi trên máy, chưa đồng bộ.
  final String? queuedType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dose = item['dose'] as Map;
    final result = dose['result'] as Map? ?? const {};
    final status = dose['status'] as String?;
    final (label, tone) = doseStatusLabel(status);
    final instruction = (item['prescription'] as Map)['instructionNote'] as String?;
    final administeredAt = result['administeredAt'] as String?;
    final receipt = receiptLabel(dose, accountId);
    final open = queuedType == null && (doseRecordable(status) || status == 'UPCOMING' || status == 'SCHEDULED');
    String time(Object? value) => formatTime(DateTime.parse(value as String));

    final rows = <(String, String?)>[
      ('Giờ dự kiến', formatDateTime(DateTime.parse(dose['scheduledTime'] as String))),
      ('Cửa sổ dùng thuốc', '${time(dose['windowFrom'])}–${time(dose['windowTo'])}'),
      ('Nguồn thuốc', dose['medicationSource'] == 'FAMILY_SENT' ? 'Gia đình gửi' : 'Thuốc viện'),
      ('Hướng dẫn', instruction),
      (
        'Thời điểm dùng',
        administeredAt == null
            ? null
            : '${formatDateTime(DateTime.parse(administeredAt))}${result['late'] == true ? ' (dùng muộn)' : ''}',
      ),
      for (final m in (result['measurements'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
        (
          '${measurementLabels[m['code']]?.$1 ?? m['code']} trước khi dùng',
          '${m['value'].toString().replaceAll('.', ',')} ${measurementLabels[m['code']]?.$2 ?? ''}'.trim(),
        ),
      ('Lý do', result['reason'] as String?),
      ('Phản ứng', result['adverseReaction'] as String?),
      ('Ghi chú', result['note'] as String?),
      ('Người ghi', dose['closedBy'] as String?),
      ('Ghi sau mất kết nối', result['recordedAfterDisconnect'] == true ? 'Có' : null),
    ];

    return Scaffold(
      appBar: headerAppBar(context, title: 'Chi tiết liều thuốc'),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          children: [
            Text(
              (item['resident'] as Map)['fullName'] as String? ?? 'Người cao tuổi #${dose['residentId']}',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(doseLine(item), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: queuedType == null
                  ? StatusPill(label: label, tone: tone)
                  : StatusPill(label: 'Chưa đồng bộ: ${resultTypeLabel(queuedType!)}', tone: StatusTone.neutral),
            ),
            if (open) ...[
              const SizedBox(height: 8),
              Text('Liều này chưa ghi nhận được lúc này.', style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 16),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (name, value) in rows)
                      if (value != null && value.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                              ),
                              Text(value, style: theme.textTheme.bodyMedium),
                            ],
                          ),
                        ),
                    if (receipt != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(receipt, style: theme.textTheme.bodySmall),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
