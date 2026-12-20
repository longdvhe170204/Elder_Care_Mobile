import 'dart:async';

import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/format/date_time.dart';
import '../alerts/alerts_screen.dart';
import '../beds/bed_readiness_screen.dart';
import '../belongings/photo_picker.dart';
import '../incidents/bf06_shared.dart' show ResidentDirectory;
import '../incidents/incidents_screen.dart';
import '../notifications/call_reminder_api.dart';
import '../notifications/call_reminder_screen.dart';
import '../procurement/record_purchase_screen.dart';
import '../staff_dashboard_style.dart';

/// Việc của tôi trên Trang chủ app nhân viên (000 FR-073 → FR-076, T122; chủ dự án duyệt 2026-11-29): việc đang chờ
/// người dùng do backend tính (`GET /me/work-items`). Khối đầu Trang chủ, tối đa [limit] dòng và nút Xem tất cả. Yêu cầu
/// chờ duyệt mở màn duyệt của app; Ghi đã mua của yêu cầu mua sắm mở màn Ghi đã mua (BF-18, 2026-12-04: người mua chụp
/// hóa đơn ngay ở chợ); việc khác chỉ làm trên web nên ghi "Làm trên web". Không có việc hoặc lỗi tải thì không hiện khối.
const _stepLabels = {
  'CONTACTS': 'Ghi người thân',
  'ASSESSMENT': 'Đánh giá đầu vào',
  'BED': 'Chọn giường',
  'CONTRACT': 'Lập hoặc sửa hợp đồng',
  'DEPOSIT': 'Ghi thu tiền cọc',
  'COMPLETE_ADMISSION': 'Hoàn tất tiếp nhận',
  'APPROVE': 'Duyệt',
  'ACCEPT_SWAP': 'Đồng ý nhận ca',
  'CONFIRM_HANDOVER': 'Xác nhận bàn giao',
  'APPROVE_PURCHASE': 'Duyệt yêu cầu mua sắm',
  'RECORD_PURCHASE': 'Ghi đã mua',
  'RECONCILE_PURCHASE': 'Đối chiếu chứng từ',
  'RESOLVE_DISCREPANCY': 'Xử lý lệch',
  'ENDING_COSTS': 'Gửi chốt chi phí kỳ cuối',
  'ENDING_BELONGINGS': 'Trả đồ gửi',
  'ENDING_MEDICATION': 'Hoàn trả thuốc gia đình gửi',
  'ENDING_HANDOVER': 'Ghi nhận bàn giao người cao tuổi',
  'ENDING_SETTLEMENT': 'Quyết toán số dư, tiền cọc',
  'COMPLETE_ENDING': 'Kết thúc lưu trú',
  'CONFIRM_FAMILY_REQUEST': 'Duyệt yêu cầu đổi quyền',
  'CONFIRM_STAY': 'Xác nhận lượt ở lại',
  'HANDLE_FEEDBACK': 'Xử lý phản hồi',
  'COUNT_INVENTORY': 'Kiểm kê',
  'CONFIRM_RECONCILIATION': 'Xác nhận phiếu đối chiếu',
  'REVISE_RECONCILIATION': 'Sửa và gửi lại phiếu',
  'REVIEW_CARE_PLAN': 'Lập hoặc sửa kế hoạch chăm sóc',
  'ASSIGN_CARE': 'Phân người chăm sóc',
  'PUBLISH_MENU': 'Công bố hoặc trả lại',
  'COMPLETE_CHANGE_REQUEST': 'Hoàn thiện, xác nhận và gửi duyệt',
  'REVISE_CHANGE_REQUEST': 'Người đại diện không đồng ý: sửa, gửi lại hoặc hủy',
  'SIGN_ADDENDUM': 'Ghi nhận phụ lục đã ký',
  'CREATE_CARE_LEVEL_CHANGE_REQUEST': 'Lập yêu cầu đổi mức chăm sóc',
  'FINALIZE_STATEMENTS': 'Chốt hoặc trả lại',
  'DECIDE_PURCHASE_ASSISTANCE': 'Đồng ý hoặc từ chối',
  'DECIDE_PICKUP_EXCEPTION': 'Duyệt hoặc từ chối',
  'CONFIRM_BED_READY': 'Xác nhận sẵn sàng',
  'RECEIVE_ALERT': 'Tiếp nhận cảnh báo',
  'ASSIGN_ALERT': 'Giao người xử lý cảnh báo',
  'RECEIVE_INCIDENT': 'Tiếp nhận sự cố',
  'ASSIGN_INCIDENT': 'Giao người xử lý sự cố',
  'RECORD_CALL': 'Gọi và ghi kết quả',
};

typedef OpenApproval = Future<void> Function(int id, String displayCode);

/// Việc mở được trên app: duyệt yêu cầu, cảnh báo, sự cố, giường chờ sẵn sàng, nhắc gọi điện (kiểm thử 2026-12-15), hoặc
/// ghi đã mua của yêu cầu mua sắm.
bool opensInApp(Map<String, dynamic> item) {
  final type = (item['subject'] as Map<String, dynamic>)['type'];
  if (const {'APPROVAL_REQUEST', 'ALERT', 'INCIDENT', 'BED', 'CALL_REMINDER'}.contains(type)) return true;
  return type == 'PROCUREMENT_REQUEST' && ((item['steps'] as List?) ?? const []).contains('RECORD_PURCHASE');
}

class MyWorkSection extends StatefulWidget {
  const MyWorkSection({
    super.key,
    required this.api,
    required this.onOpenApproval,
    this.limit = 5,
    this.pickPhoto = cameraPhoto,
    this.pickFromGallery = galleryPhoto,
  });

  final ApiClient api;
  final OpenApproval onOpenApproval;
  final int limit;

  /// Chụp, chọn ảnh hóa đơn cho màn Ghi đã mua; test truyền bản giả.
  final PhotoPicker pickPhoto;
  final PhotoPicker? pickFromGallery;

  @override
  State<MyWorkSection> createState() => MyWorkSectionState();
}

class MyWorkSectionState extends State<MyWorkSection> {
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  /// Tải lại (kéo xuống ở Trang chủ, quay lại sau khi mở một việc).
  Future<void> reload() async {
    List<Map<String, dynamic>> items;
    try {
      final body = await widget.api.get('/me/work-items');
      items = ((body?['items'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    } on Exception {
      items = const [];
    }
    if (mounted) setState(() => _items = items);
  }

  Future<void> _open(Map<String, dynamic> item) async {
    final subject = item['subject'] as Map<String, dynamic>;
    if (subject['type'] == 'PROCUREMENT_REQUEST') {
      await Navigator.of(context).push(
        MaterialPageRoute<bool>(
          builder: (_) => RecordPurchaseScreen(
            api: widget.api,
            requestId: subject['id'] as int,
            pickPhoto: widget.pickPhoto,
            pickFromGallery: widget.pickFromGallery,
          ),
        ),
      );
    } else if (const {'ALERT', 'INCIDENT', 'BED', 'CALL_REMINDER'}.contains(subject['type'])) {
      final id = subject['id'] as int;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => switch (subject['type']) {
            'ALERT' => AlertDetailPage(api: widget.api, alertId: id, residents: ResidentDirectory(widget.api)),
            'INCIDENT' => IncidentDetailPage(api: widget.api, incidentId: id),
            'CALL_REMINDER' => CallReminderScreen(reminders: CallReminderApi(widget.api), id: id),
            _ => BedReadinessScreen(api: widget.api, bedId: id),
          },
        ),
      );
    } else {
      await widget.onOpenApproval(subject['id'] as int, item['title'] as String);
    }
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final shown = _items.take(widget.limit).toList();
    return staffDashboardCard(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('Việc của tôi (${_items.length})', style: text.titleMedium)),
            const SizedBox(height: 4),
            for (final item in shown) MyWorkRow(item: item, onOpen: _open),
            if (_items.length > widget.limit)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _MyWorkScreen(items: _items, onOpen: _open),
                    ),
                  ),
                  child: Text('Xem tất cả (${_items.length})'),
                ),
              ),
          ],
        ),
      ),
      radius: 14,
    );
  }
}

/// Một việc: tên đối tượng, các bước và lúc bắt đầu chờ; việc mở được trên app ([opensInApp]) bấm được.
class MyWorkRow extends StatelessWidget {
  const MyWorkRow({super.key, required this.item, required this.onOpen});

  final Map<String, dynamic> item;
  final Future<void> Function(Map<String, dynamic> item) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inApp = opensInApp(item);
    final steps = ((item['steps'] as List?) ?? const []).map((s) => _stepLabels[s] ?? '$s').join(', ');
    final since = DateTime.tryParse('${item['since']}');
    final caption = [
      steps,
      if (since != null) 'chờ từ ${formatDateTime(since).substring(0, 10)}',
      if (!inApp) 'Làm trên web',
    ].join(' · ');
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${item['title']}', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
                Text(caption, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (inApp) Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
    return inApp ? InkWell(onTap: () => onOpen(item), child: content) : content;
  }
}

class _MyWorkScreen extends StatelessWidget {
  const _MyWorkScreen({required this.items, required this.onOpen});

  final List<Map<String, dynamic>> items;
  final Future<void> Function(Map<String, dynamic> item) onOpen;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Việc của tôi')),
    body: ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [for (final item in items) MyWorkRow(item: item, onOpen: onOpen)],
    ),
  );
}
