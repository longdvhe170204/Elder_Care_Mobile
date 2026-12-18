import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/care/daily_care_schedule_screen.dart';
import '../../common/format/date_time.dart';
import '../../common/theme/app_theme.dart' show Tones;
import '../../common/widgets/status_pill.dart';
import '../balance/family_balance_screen.dart';
import '../charges/family_costs_screen.dart';
import '../charges/purchase_consent_screen.dart';
import '../visits/visit_registration_screen.dart';
import 'family_activities_screen.dart';
import 'family_selection.dart';
import 'portal_screen.dart' show HealthScreen, familyHealthLock, familyStatusLabels;

/// Câu thiếu quyền của tab cố định (spec 2026-11-20 mục 6): nói rõ quyền nào và cách được cấp.
Widget noRightNotice(BuildContext context, String what, String residentName) => Padding(
  padding: const EdgeInsets.all(16),
  child: Text(
    'Bạn chưa được cấp quyền $what của $residentName. Liên hệ người đại diện hoặc viện để được cấp.',
    style: Theme.of(context).textTheme.bodyLarge,
  ),
);

void _push(BuildContext context, String title, Widget body, {bool scaffold = true}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => scaffold
          ? Scaffold(
              appBar: AppBar(title: Text(title)),
              body: body,
            )
          : body,
    ),
  );
}

/// Khối dòng trắng bo góc như Figma "Danh sách".
class _Group extends StatelessWidget {
  const _Group(this.rows);

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: ListTile.divideTiles(context: context, tiles: rows).toList(),
    ),
  );
}

ListTile _row(IconData icon, String title, VoidCallback onTap, {String? subtitle}) => ListTile(
  minTileHeight: 64,
  leading: Icon(icon),
  title: Text(title),
  subtitle: subtitle == null ? null : Text(subtitle),
  trailing: const Icon(LucideIcons.chevronRight),
  onTap: onTap,
);

/// Tải thông tin chung của người cao tuổi (`GET /family-portal/residents/{id}/general`, 012 FR-046 (1)).
class _General extends StatefulWidget {
  const _General({required this.api, required this.resident, required this.builder});

  final ApiClient api;
  final FamilyResident resident;
  final Widget Function(BuildContext, Map<String, dynamic>) builder;

  @override
  State<_General> createState() => _GeneralState();
}

class _GeneralState extends State<_General> {
  Map<String, dynamic>? _general;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final general = await widget.api.get('/family-portal/residents/${widget.resident.id}/general');
      if (mounted) setState(() => _general = general);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Padding(padding: const EdgeInsets.all(16), child: Text(_error!));
    final general = _general;
    if (general == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(onRefresh: _load, child: widget.builder(context, general));
  }
}

/// Màn "Hôm nay": tình trạng, lịch sinh hoạt, bữa ăn (thực đơn chung 7 ngày, 012 FR-046), sự cố phần chung, sức khỏe
/// theo quyền có tác dụng (BR-M01-08).
class FamilyTodayTab extends StatelessWidget {
  const FamilyTodayTab({super.key, required this.api, required this.resident});

  final ApiClient api;
  final FamilyResident resident;

  @override
  Widget build(BuildContext context) => _General(
    api: api,
    resident: resident,
    builder: (context, g) {
      final theme = Theme.of(context);
      final status = g['status'];
      final (statusLabel, statusTone) = familyStatusLabels[status] ?? ('$status', StatusTone.neutral);
      final unavailable = (g['unavailable'] as List? ?? const []).cast<String>();
      final menu = (g['menu'] as List? ?? const []).cast<Map<String, dynamic>>();
      final days = <String, List<Map<String, dynamic>>>{};
      for (final m in menu) {
        (days[m['date'] as String] ??= []).add(m);
      }
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(resident.fullName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Row(
            children: [
              StatusPill(label: statusLabel, tone: statusTone),
              const SizedBox(width: 8),
              if (g['location'] != null) Expanded(child: Text('${g['location']}', style: theme.textTheme.bodyMedium)),
            ],
          ),
          const SizedBox(height: 16),
          _Group([
            // Q-416, 012 FR-076: mọi người thân có quan hệ Hiệu lực; giá trị đo chỉ khi có quyền xem sức khỏe
            _row(
              LucideIcons.calendarClock,
              'Lịch chăm sóc hằng ngày',
              () => _push(
                context,
                'Lịch chăm sóc hằng ngày',
                DailyCareScheduleScreen(
                  api: api,
                  path: '/family-portal/residents/${resident.id}/daily-care-schedule',
                  residentName: resident.fullName,
                ),
              ),
              subtitle: 'Mốc trong ngày, công việc chăm sóc và trạng thái',
            ),
            _row(
              LucideIcons.calendarDays,
              'Lịch sinh hoạt và hoạt động',
              () => _push(
                context,
                'Hoạt động',
                FamilyActivitiesScreen(api: api, residentId: resident.id, representative: resident.representative),
                scaffold: false,
              ),
            ),
          ]),
          Text('Bữa ăn', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (unavailable.contains('menu') || days.isEmpty)
            Text('Chưa có thực đơn.', style: theme.textTheme.bodyMedium)
          else
            _Group([
              for (final MapEntry(key: date, value: meals) in days.entries)
                ListTile(
                  title: Text(formatDate(date)),
                  subtitle: Text([for (final m in meals) '${m['mealName']}: ${m['dishName']}'].join('\n')),
                ),
            ]),
          const SizedBox(height: 16),
          Text('Sức khỏe', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (resident.can('VIEW_HEALTH'))
            OutlinedButton(
              onPressed: () => _push(
                context,
                'Sức khỏe',
                HealthScreen(api: api, residentId: resident.id, residentName: resident.fullName),
                scaffold: false,
              ),
              child: const Text('Xem sức khỏe'),
            )
          else
            Text(familyHealthLock, style: theme.textTheme.bodyMedium),
        ],
      );
    },
  );
}

/// Màn "Lịch thăm": lượt thăm sắp tới và đăng ký thăm khi có quyền đăng ký thăm (BR-M10-02).
class FamilyVisitsTab extends StatelessWidget {
  const FamilyVisitsTab({super.key, required this.api, required this.resident});

  final ApiClient api;
  final FamilyResident resident;

  @override
  Widget build(BuildContext context) {
    if (!resident.can('REGISTER_VISITS')) return noRightNotice(context, 'đăng ký thăm', resident.fullName);
    return _General(
      api: api,
      resident: resident,
      builder: (context, g) {
        final theme = Theme.of(context);
        final visits = (g['visits'] as List? ?? const []).cast<Map<String, dynamic>>();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton(
              onPressed: () => _push(
                context,
                'Đăng ký thăm',
                VisitRegistrationScreen(api: api, residentId: resident.id, residentName: resident.fullName),
              ),
              child: const Text('Đăng ký thăm'),
            ),
            const SizedBox(height: 16),
            Text('Lượt thăm của bạn', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (visits.isEmpty)
              Text('Chưa có lượt thăm sắp tới.', style: theme.textTheme.bodyMedium)
            else
              _Group([
                for (final v in visits)
                  ListTile(title: Text('${formatDate(v['date'] as String)}, ${v['startTime']}–${v['endTime']}')),
              ]),
          ],
        );
      },
    );
  }
}

/// Màn "Chi phí": số dư, bảng chi phí khi có quyền xem chi phí (BR-M10-10); đề nghị mua hộ cho người đại diện.
class FamilyCostsTab extends StatelessWidget {
  const FamilyCostsTab({super.key, required this.api, required this.resident});

  final ApiClient api;
  final FamilyResident resident;

  @override
  Widget build(BuildContext context) {
    final costs = resident.can('VIEW_COSTS');
    return ListView(
      padding: costs ? const EdgeInsets.all(16) : EdgeInsets.zero,
      children: [
        if (costs)
          _Group([
            _row(
              LucideIcons.wallet,
              'Số dư',
              () => _push(
                context,
                'Số dư',
                FamilyBalanceScreen(api: api, residentId: resident.id, residentName: resident.fullName),
              ),
              subtitle: 'Số dư, lịch sử giao dịch, chứng từ, thông tin nộp tiền',
            ),
            _row(
              LucideIcons.clipboardList,
              'Bảng chi phí',
              () =>
                  _push(context, 'Bảng chi phí', FamilyCostsScreen(api: api, residentId: resident.id), scaffold: false),
            ),
          ])
        else
          noRightNotice(context, 'xem chi phí', resident.fullName),
        if (resident.representative)
          Padding(
            padding: costs ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16),
            child: _Group([
              _row(
                LucideIcons.shoppingCart,
                'Đề nghị mua hộ',
                // Màn đã có thanh tiêu đề riêng (góp ý demo BF-10 2026-11-29: trước đây hiện hai thanh)
                () => _push(
                  context,
                  'Đề nghị mua hộ',
                  PurchaseConsentScreen(api: api, residentId: resident.id),
                  scaffold: false,
                ),
                subtitle: 'Đồng ý hoặc từ chối đề nghị vượt hạn mức',
              ),
            ]),
          ),
      ],
    );
  }
}

/// Màn "Sự cố" riêng của người thân (tách khỏi Hôm nay): sự cố đang diễn ra, thống kê 30 ngày, sự cố đã xử lý.
class FamilyIncidentsTab extends StatelessWidget {
  const FamilyIncidentsTab({super.key, required this.api, required this.resident});

  final ApiClient api;
  final FamilyResident resident;

  @override
  Widget build(BuildContext context) => _General(
    api: api,
    resident: resident,
    builder: (context, g) {
      final theme = Theme.of(context);
      final unavailable = (g['unavailable'] as List? ?? const []).cast<String>();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(resident.fullName, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          if (unavailable.contains('incidents'))
            Text('Chưa có dữ liệu sự cố.', style: theme.textTheme.bodyMedium)
          else
            _IncidentSummary(
              incidents: (g['incidents'] as List? ?? const []).cast<Map<String, dynamic>>(),
              hospitalized: g['status'] == 'HOSPITALIZED',
              facilityPhone: g['facilityPhone'] as String?,
            ),
        ],
      );
    },
  );
}

/// Nội dung màn Sự cố cho người thân: một dòng kết luận ("có hay không sự cố chưa xong"), rồi hai nhóm Chưa xong và
/// Đã xử lý theo đúng kiểu danh sách của các màn khác. Không dùng bốn con số tổng hợp vì người thân cần biết "cụ có ổn
/// không" hơn là số lượng.
class _IncidentSummary extends StatelessWidget {
  const _IncidentSummary({required this.incidents, this.hospitalized = false, this.facilityPhone});

  final List<Map<String, dynamic>> incidents;

  /// Cụ đang điều trị tại bệnh viện: chữ "viện đang chăm sóc" sẽ gây hiểu lầm nên đổi câu cho đúng.
  final bool hospitalized;

  /// Số điện thoại viện (backend trả trong phần thông tin chung); null thì không hiện nút Gọi viện.
  final String? facilityPhone;

  static (String, StatusTone) _status(Object? v) => switch (v) {
    'RESOLVED' => ('Viện đã chăm sóc xong', StatusTone.settled),
    'MONITORING' => ('Viện đang theo dõi thêm', StatusTone.attention),
    _ => ('Viện đang chăm sóc', StatusTone.urgent),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = theme.extension<Tones>()!;
    int byTime(Map<String, dynamic> a, Map<String, dynamic> b) => '${b['occurredAt']}'.compareTo('${a['occurredAt']}');
    final active = [...incidents.where((i) => i['processingStatus'] != 'RESOLVED')]..sort(byTime);
    final done = [...incidents.where((i) => i['processingStatus'] == 'RESOLVED')]..sort(byTime);
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    bool isRecent(Map<String, dynamic> i) {
      final at = DateTime.tryParse('${i['occurredAt']}');
      return at == null || at.isAfter(weekAgo);
    }

    final recent = done.where(isRecent).toList();
    final older = done.where((i) => !isRecent(i)).toList();
    final latest = ([...incidents]..sort(byTime)).firstOrNull;
    final latestAt = latest == null ? null : DateTime.tryParse('${latest['occurredAt']}');
    final daysSince = latestAt == null ? null : DateTime.now().difference(latestAt).inDays;

    final String headline;
    final String detail;
    if (hospitalized) {
      headline = 'Cụ đang điều trị tại bệnh viện';
      detail = 'Viện đang phối hợp theo dõi. Liên hệ viện để biết thêm.';
    } else if (incidents.isEmpty) {
      headline = 'Không có sự cố';
      detail = '30 ngày qua không có sự cố.';
    } else if (active.isEmpty) {
      headline = 'Hiện không có sự cố cần theo dõi';
      detail = daysSince == null || daysSince < 1
          ? 'Sự cố gần nhất đã được xử lý xong.'
          : 'Sự cố gần nhất cách đây $daysSince ngày.';
    } else {
      headline = 'Viện đang chăm sóc ${active.length} sự cố';
      detail = 'Nhân viên đang theo sát. Bấm vào từng mục để xem.';
    }
    final calm = active.isEmpty && !hospitalized;

    Widget row(Map<String, dynamic> i) {
      var (label, tone) = _status(i['processingStatus']);
      // Cụ đang ở bệnh viện: "viện đang chăm sóc" sẽ gây hiểu lầm, đổi sang "đang phối hợp"
      if (hospitalized && i['processingStatus'] != 'RESOLVED') label = 'Viện đang phối hợp';
      final at = DateTime.tryParse('${i['occurredAt']}');
      return ListTile(
        onTap: () => _showIncidentDetail(context, i, facilityPhone),
        title: Text('${i['type'] ?? 'Sự cố khác'}'),
        subtitle: Text(at == null ? '' : formatDateTime(at)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusPill(label: label, tone: tone),
            const SizedBox(width: 4),
            const Icon(LucideIcons.chevronRight, size: 18),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Icon(
                  calm ? LucideIcons.circleCheck : LucideIcons.triangleAlert,
                  color: calm ? tones.settledInk : tones.attentionInk,
                  size: 28,
                ),
                title: Text(headline, style: theme.textTheme.titleSmall),
                subtitle: Text(detail),
              ),
              if (facilityPhone != null && (active.isNotEmpty || hospitalized))
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 4),
                    child: TextButton.icon(
                      onPressed: () => launchUrl(Uri(scheme: 'tel', path: facilityPhone)),
                      icon: const Icon(LucideIcons.phone, size: 18),
                      label: const Text('Gọi viện'),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (active.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Đang chăm sóc', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _Group([for (final i in active) row(i)]),
        ],
        if (done.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Đã xong', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (recent.isNotEmpty)
            _Group([for (final i in recent) row(i)])
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('7 ngày qua chưa có sự việc nào đã xong.', style: theme.textTheme.bodyMedium),
            ),
          if (older.isNotEmpty) _OlderIncidents(count: older.length, rows: [for (final i in older) row(i)]),
        ],
      ],
    );
  }
}

/// Lịch sử cũ hơn 7 ngày: thu gọn sẵn để màn chính không bị ngập, bấm để xem hết 30 ngày.
class _OlderIncidents extends StatefulWidget {
  const _OlderIncidents({required this.count, required this.rows});

  final int count;
  final List<Widget> rows;

  @override
  State<_OlderIncidents> createState() => _OlderIncidentsState();
}

class _OlderIncidentsState extends State<_OlderIncidents> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_open) _Group(widget.rows),
      TextButton.icon(
        onPressed: () => setState(() => _open = !_open),
        icon: Icon(_open ? LucideIcons.chevronUp : LucideIcons.chevronDown, size: 18),
        label: Text(_open ? 'Thu gọn' : 'Xem lịch sử 30 ngày (${widget.count})'),
      ),
    ],
  );
}

const _incidentLevelLabels = {'CRITICAL': 'Khẩn cấp', 'MEDIUM': 'Trung bình', 'LOW': 'Nhẹ'};

/// Chi tiết sự cố phần chung cho người thân: chỉ loại, giờ, mức, trạng thái (không có thông tin sức khỏe), kèm một câu
/// giải thích trạng thái và giờ viện đã liên hệ người thân nếu backend có trả.
void _showIncidentDetail(BuildContext context, Map<String, dynamic> i, [String? facilityPhone]) {
  final (label, _) = _IncidentSummary._status(i['processingStatus']);
  final at = DateTime.tryParse('${i['occurredAt']}');
  final level = _incidentLevelLabels[i['level']];
  final informedAt = DateTime.tryParse('${i['familyInformedAt']}');
  final meaning = switch (i['processingStatus']) {
    'RESOLVED' => 'Viện đã xử lý xong và đóng hồ sơ sự cố này.',
    'MONITORING' => 'Tình huống đã được xử lý ban đầu, viện vẫn theo dõi thêm.',
    _ => 'Nhân viên đang trực tiếp chăm sóc.',
  };
  final theme = Theme.of(context);
  Widget line(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 110, child: Text(k, style: theme.textTheme.bodySmall)),
        Expanded(child: Text(v, style: theme.textTheme.bodyMedium)),
      ],
    ),
  );
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${i['type'] ?? 'Sự cố khác'}', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (at != null) line('Thời điểm', formatDateTime(at)),
            if (level != null) line('Mức', level),
            line('Trạng thái', label),
            if (informedAt != null) line('Viện đã liên hệ', 'Lúc ${formatDateTime(informedAt.toLocal())}'),
            const SizedBox(height: 8),
            Text(meaning, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text('Để biết thêm thông tin, vui lòng liên hệ viện.', style: theme.textTheme.bodySmall),
            if (facilityPhone != null) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: facilityPhone)),
                icon: const Icon(LucideIcons.phone, size: 18),
                label: const Text('Gọi viện'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

