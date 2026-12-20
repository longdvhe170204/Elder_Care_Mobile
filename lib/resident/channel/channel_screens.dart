import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/care/daily_care_schedule_screen.dart' show dailyCareStatusLabels, dailyCareStatusTone;
import '../../common/format/date_time.dart';
import '../../common/widgets/status_pill.dart';

/// Nút "Quay lại" có chữ ở góc trái thanh tiêu đề (DESIGN.md 15.6); bề rộng theo cỡ chữ của máy.
AppBar residentBackBar(BuildContext context) => AppBar(
  automaticallyImplyLeading: false,
  leadingWidth: MediaQuery.textScalerOf(context).scale(120),
  leading: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Quay lại')),
);

/// Lượt thăm Đã duyệt trên kênh (012 FR-083 (d)).
class ChannelVisit {
  ChannelVisit(Map<String, dynamic> json)
    : date = json['date'] as String,
      startTime = json['startTime'] as String,
      endTime = json['endTime'] as String,
      visitors = (json['visitors'] as List<dynamic>).cast<String>();

  final String date;
  final String startTime;
  final String endTime;
  final List<String> visitors;

  String get who => visitors.join(', ');
}

/// Buổi hoạt động của tầng mình hoặc toàn viện (012 FR-083 (c)).
class ChannelActivity {
  ChannelActivity(Map<String, dynamic> json)
    : name = json['name'] as String,
      startAt = DateTime.parse(json['startAt'] as String),
      endAt = DateTime.parse(json['endAt'] as String),
      registered = json['registered'] as bool;

  final String name;
  final DateTime startAt;
  final DateTime endAt;
  final bool registered;
}

const _belongingStatus = {'HELD': 'Đang giữ', 'IN_USE': 'Đang được sử dụng'};

/// Một phần của kênh: `available = false` khi nguồn chưa có (012 research F-18).
class ChannelSection {
  ChannelSection(Map<String, dynamic> json)
    : available = json['available'] as bool,
      items = (json['items'] as List<dynamic>).cast<Map<String, dynamic>>();

  final bool available;
  final List<Map<String, dynamic>> items;
}

/// Màn xem một phần của kênh người cao tuổi (DESIGN.md 15.6): tiêu đề lớn trong thân màn, chữ lớn, không thao tác ẩn;
/// mất mạng thì nói rõ bằng câu ngắn.
class _ChannelPage extends StatelessWidget {
  const _ChannelPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: residentBackBar(context),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleLarge),
            if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle!, style: text.bodyLarge)],
            if (trailing != null) ...[const SizedBox(height: 8), trailing!],
          ],
        ),
      ),
    );
  }
}

/// Tải một phần rồi dựng; lỗi kết nối thì câu ngắn.
class _Loaded extends StatefulWidget {
  const _Loaded({super.key, required this.load, required this.title, required this.build});

  final Future<Object?> Function() load;
  final String title;
  final List<Widget> Function(BuildContext context, Object? data) build;

  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  Object? _data;
  bool _loaded = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget
        .load()
        .then((data) {
          if (mounted) {
            setState(() {
              _data = data;
              _loaded = true;
            });
          }
        })
        .catchError((Object _) {
          if (mounted) setState(() => _failed = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _ChannelPage(
      title: widget.title,
      children: _failed
          ? [Text('Máy chưa kết nối mạng.', style: text.bodyLarge)]
          : !_loaded
          ? [const Center(child: CircularProgressIndicator())]
          : widget.build(context, _data),
    );
  }
}

/// "Lịch hôm nay" (012 FR-083 (a), Q-416): gộp lượt thăm, giờ đến, về của người bán trú (`/resident-channel/today`) với
/// mốc chung, bữa, hoạt động và công việc chăm sóc của chính mình kèm trạng thái (`/resident-channel/daily-care-schedule`);
/// không có kết quả đo, giờ thuốc. Lịch chăm sóc không tải được thì vẫn hiện phần còn lại, hoạt động lấy từ `today`.
class ScheduleScreen extends StatelessWidget {
  const ScheduleScreen({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) => _Loaded(
    title: 'Lịch hôm nay',
    load: () async {
      final care = api
          .get('/resident-channel/daily-care-schedule')
          .then<Object?>((v) => v, onError: (Object _) => null);
      final today = await api.get('/resident-channel/today') as Map<String, dynamic>;
      return todayEntries(today, await care as Map<String, dynamic>?);
    },
    build: (context, data) {
      final entries = data! as List<TodayEntry>;
      if (entries.isEmpty) return [Text('Hôm nay chưa có lịch.', style: Theme.of(context).textTheme.bodyLarge)];
      return [
        for (final e in entries)
          _Line(
            title: e.line,
            trailing: e.status == null
                ? null
                : StatusPill(label: dailyCareStatusLabels[e.status] ?? e.status!, tone: dailyCareStatusTone(e.status!)),
          ),
      ];
    },
  );
}

/// Một dòng của lịch hôm nay: giờ "HH:mm", dòng hiện ("10:00 Tập dưỡng sinh"), trạng thái của công việc chăm sóc.
typedef TodayEntry = ({String at, String line, String? status});

/// Lịch hôm nay theo giờ, gộp [today] với lịch chăm sóc [care] (`null` khi không tải được). Hoạt động có ở cả hai nguồn
/// nên chỉ lấy từ [care] khi có, tránh hiện hai lần.
List<TodayEntry> todayEntries(Map<String, dynamic> today, Map<String, dynamic>? care) {
  final entries = <TodayEntry>[];
  void add(String at, String name, [String? status]) => entries.add((at: at, line: '$at $name', status: status));
  for (final v in (today['visits'] as List<dynamic>).cast<Map<String, dynamic>>().map(ChannelVisit.new)) {
    add(v.startTime, '${v.who} đến thăm');
  }
  for (final d in (today['dayCareSchedule'] as List<dynamic>).cast<Map<String, dynamic>>()) {
    add(d['arrivalTime'] as String, 'Đến viện');
    add(d['departureTime'] as String, 'Về nhà');
  }
  if (care != null && care['available'] == true) {
    for (final item in (care['items'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      add(formatTime(DateTime.parse(item['at'] as String)), '${item['name'] ?? ''}', item['status'] as String?);
    }
  } else {
    for (final a in (today['activities'] as List<dynamic>).cast<Map<String, dynamic>>().map(ChannelActivity.new)) {
      add(formatTime(a.startAt), a.name);
    }
  }
  // sort ổn định giữ thứ tự nguồn khi trùng giờ
  final indexed = entries.indexed.toList()
    ..sort((a, b) {
      final c = a.$2.at.compareTo(b.$2.at);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// Việc đầu tiên của lịch hôm nay từ giờ [now] (giờ Việt Nam) trở đi, cho khối "Sắp tới" (spec 2026-11-20 mục 7);
/// `null` khi không còn việc.
String? nextTodayLine(List<TodayEntry> entries, DateTime now) {
  final at = formatTime(now);
  return entries.where((e) => e.at.compareTo(at) >= 0).firstOrNull?.line;
}

/// "Bữa ăn": thực đơn tuần và suất ăn dự kiến (012 FR-083 (b)); không có tên chế độ ăn. 011 chưa có nguồn thì báo chưa có.
class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  late final DateTime _today = DateTime.now().toUtc().add(const Duration(hours: 7));
  late final DateTime _current = DateTime.utc(_today.year, _today.month, _today.day - (_today.weekday - 1));
  late DateTime _week = _current;
  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
  @override
  Widget build(BuildContext context) => _Loaded(
    key: ValueKey(_week),
    title: 'Bữa ăn',
    load: () => widget.api.get('/resident-channel/menu?week=${_iso(_week)}'),
    build: (context, data) {
      final section = ChannelSection(data as Map<String, dynamic>);
      final text = Theme.of(context).textTheme;
      return [
        Text(
          '${formatDate(_iso(_week))} – ${formatDate(_iso(_week.add(const Duration(days: 6))))}',
          style: text.titleLarge,
        ),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              onPressed: () => setState(() => _week = _week.subtract(const Duration(days: 7))),
              child: const Text('Tuần trước'),
            ),
            OutlinedButton(
              onPressed: () => setState(() => _week = _week.add(const Duration(days: 7))),
              child: const Text('Tuần sau'),
            ),
            if (_week != _current)
              TextButton(onPressed: () => setState(() => _week = _current), child: const Text('Tuần này')),
          ],
        ),
        if (!section.available || section.items.isEmpty)
          Text('Chưa có thực đơn.', style: text.bodyLarge)
        else
          for (final item in section.items)
            _Line(
              title: "${item['name'] ?? ''}",
              subtitle: "${formatDate(item['date'] as String)} · ${item['mealName']}",
            ),
      ];
    },
  );
}

/// "Hoạt động": buổi sắp tới, giờ, đã có tên chưa (012 FR-083 (c)); không có nút đăng ký (FR-084).
class ActivitiesScreen extends StatelessWidget {
  const ActivitiesScreen({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) => _Loaded(
    title: 'Hoạt động',
    load: () => api.get('/resident-channel/activities'),
    build: (context, data) {
      final section = ChannelSection(data as Map<String, dynamic>);
      final text = Theme.of(context).textTheme;
      if (!section.available) return [Text('Chưa có lịch hoạt động.', style: text.bodyLarge)];
      if (section.items.isEmpty) return [Text('Chưa có buổi hoạt động sắp tới.', style: text.bodyLarge)];
      return [
        for (final a in section.items.map(ChannelActivity.new))
          _Line(
            title: a.name,
            subtitle: '${formatDateTime(a.startAt)}–${formatTime(a.endAt)}',
            trailing: StatusPill(
              label: a.registered ? 'Đã có tên' : 'Chưa có tên',
              tone: a.registered ? StatusTone.settled : StatusTone.neutral,
            ),
          ),
      ];
    },
  );
}

/// "Người đến thăm": ngày, giờ, họ tên người thăm (012 FR-083 (d)).
class VisitsScreen extends StatelessWidget {
  const VisitsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) => _Loaded(
    title: 'Người đến thăm',
    load: () => api.get('/resident-channel/visits'),
    build: (context, data) {
      final section = ChannelSection(data as Map<String, dynamic>);
      if (section.items.isEmpty) {
        return [Text('Chưa có lượt thăm sắp tới.', style: Theme.of(context).textTheme.bodyLarge)];
      }
      return [
        for (final v in section.items.map(ChannelVisit.new))
          _Line(title: v.who, subtitle: '${formatDate(v.date)}, ${v.startTime}–${v.endTime}'),
      ];
    },
  );
}

/// "Đồ của tôi": tên đồ, trạng thái (012 FR-083 (e)). Ảnh đồ gửi chưa hiện: chưa có đường tải tệp cho tài khoản người cao
/// tuổi.
class BelongingsScreen extends StatelessWidget {
  const BelongingsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  Widget build(BuildContext context) => _Loaded(
    title: 'Đồ của tôi',
    load: () => api.get('/resident-channel/belongings'),
    build: (context, data) {
      final section = ChannelSection(data as Map<String, dynamic>);
      final text = Theme.of(context).textTheme;
      if (!section.available) return [Text('Chưa có thông tin đồ gửi.', style: text.bodyLarge)];
      if (section.items.isEmpty) return [Text('Viện đang không giữ đồ nào của bạn.', style: text.bodyLarge)];
      return [
        for (final b in section.items)
          _Line(
            title: '${b['name']}',
            trailing: StatusPill(label: _belongingStatus[b['status']] ?? '${b['status']}', tone: StatusTone.neutral),
          ),
      ];
    },
  );
}
