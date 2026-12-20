import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/header_app_bar.dart';
import 'menu_planning_screen.dart';
import 'menu_widgets.dart';

/// Thực đơn chung đã công bố trên app nhân viên (011 FR-028, Q-445; thiết kế lại 2026-11-29 theo Figma "03 · App nhân
/// viên"): dải chọn ngày trong tuần ở đầu màn, mỗi bữa một thẻ có giờ, món kèm ảnh và mô tả; hôm nay ghi bữa đã qua, bữa
/// sắp tới. Thực đơn chung cả viện, không theo chế độ ăn; khi phục vụ, nhân viên đối chiếu dị ứng, chế độ ăn trong hồ sơ
/// người cao tuổi (BR-M08-14). Tài khoản lập được thực đơn (`DISH_MENU` CREATE, Nhân viên bếp) thấy thêm thẻ thực đơn
/// tuần sau dẫn vào phần lập (T062a).
class SharedMenuScreen extends StatefulWidget {
  const SharedMenuScreen({super.key, required this.api, this.now}) : residentId = null;

  const SharedMenuScreen.family({super.key, required this.api, required int this.residentId, this.now});

  final int? residentId;

  final ApiClient api;

  /// Giờ hiện tại theo giờ Việt Nam; test đặt sẵn.
  final DateTime? now;

  @override
  State<SharedMenuScreen> createState() => _SharedMenuScreenState();
}

class _SharedMenuScreenState extends State<SharedMenuScreen> {
  late final DateTime _now = widget.now ?? vietnamNow();
  bool get _family => widget.residentId != null;
  late DateTime _today = dateOnly(_now);
  late DateTime _day = _today;
  Map<String, List<Map<String, dynamic>>>? _meals;
  String? _error;

  bool _canPlan = false;
  bool _nextLoaded = false;
  Map<String, dynamic>? _next;

  DateTime get _monday => mondayOf(_day);

  DateTime get _nextMonday => mondayOf(_today).add(const Duration(days: 7));

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    if (!_family) unawaited(_checkPlanning());
  }

  Future<void> _load() async {
    setState(() {
      _meals = null;
      _error = null;
    });
    final from = _monday;
    try {
      if (_family) {
        final today = dateOnly(widget.now ?? vietnamNow());
        final data = await widget.api.get('/family-portal/residents/${widget.residentId}/general');
        if (!mounted) return;
        // Cổng người thân trả từng món trong 7 ngày kể từ hôm nay, không có giờ phục vụ.
        final days = <String, Map<String, List<Map<String, dynamic>>>>{};
        for (final item in (data?['menu'] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final meals = days.putIfAbsent(item['date'] as String, () => {});
          final dishes = meals.putIfAbsent(item['mealName'] as String, () => []);
          dishes.add({...item, 'name': item['dishName']});
        }
        setState(() {
          _today = today;
          if (!weekOf(today).contains(_day)) _day = today;
          _meals = {
            for (final day in days.entries)
              day.key: [
                for (final meal in day.value.entries) {'name': meal.key, 'dishes': meal.value},
              ],
          };
        });
        return;
      }
      final rows = await widget.api.getList(
        '/menus/shared?from=${isoDate(from)}&to=${isoDate(from.add(const Duration(days: 6)))}',
      );
      if (!mounted) return;
      setState(
        () => _meals = {
          for (final d in rows.cast<Map<String, dynamic>>())
            d['date'] as String: ((d['meals'] as List?) ?? const []).cast<Map<String, dynamic>>(),
        },
      );
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  Future<void> _checkPlanning() async {
    try {
      final permissions = await widget.api.getList('/me/permissions');
      final can = permissions.any((p) => p is Map && p['function'] == 'DISH_MENU' && p['operation'] == 'CREATE');
      if (!mounted || !can) return;
      setState(() => _canPlan = true);
      await _loadNext();
    } on Exception {
      // Không đọc được quyền thì chỉ xem thực đơn.
    }
  }

  Future<void> _loadNext() async {
    try {
      final rows = await widget.api.getList('/menus?week=${isoDate(_nextMonday)}');
      final menus = rows.cast<Map<String, dynamic>>().where(
        (m) => m['status'] != 'CANCELLED' && m['weekStart'] == isoDate(_nextMonday),
      );
      if (mounted) {
        setState(() {
          _next = menus.isEmpty ? null : menus.first;
          _nextLoaded = true;
        });
      }
    } on Exception {
      if (mounted) setState(() => _nextLoaded = false);
    }
  }

  Future<void> _openNext() async {
    final next = _next;
    final id = next == null ? await showCreateMenuSheet(context, widget.api, _nextMonday) : next['id'] as int;
    if (id == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MenuWeekScreen(api: widget.api, id: id),
      ),
    );
    if (!mounted) return;
    unawaited(_loadNext());
    unawaited(_load());
  }

  Future<void> _openAll() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MenuPlanningScreen(api: widget.api, today: _today),
      ),
    );
    if (!mounted) return;
    unawaited(_loadNext());
    unawaited(_load());
  }

  void _select(DateTime day) {
    final sameWeek = mondayOf(day) == _monday;
    setState(() => _day = day);
    if (!_family && !sameWeek) unawaited(_load());
  }

  bool _hasDishes(DateTime day) =>
      (_meals?[isoDate(day)] ?? const []).any((m) => ((m['dishes'] as List?) ?? const []).isNotEmpty);

  /// Phút trong ngày của "HH:mm", `null` khi không đọc được.
  static int? _minutes(Object? time) {
    final parts = '$time'.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    return h == null || m == null ? null : h * 60 + m;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final meals = _meals?[isoDate(_day)];
    final week = weekOf(_family ? _today : _monday);
    final nowMinutes = _now.hour * 60 + _now.minute;
    final isToday = !_family && _day == _today;
    int? upcoming;
    if (isToday && meals != null) {
      for (var i = 0; i < meals.length; i++) {
        final m = _minutes(meals[i]['expectedTime']);
        if (m != null && m >= nowMinutes) {
          upcoming = i;
          break;
        }
      }
    }
    return Scaffold(
      appBar: headerAppBar(
        context,
        title: 'Thực đơn',
        bottom: DayStrip(
          days: week,
          selected: _day,
          onSelect: _select,
          hasDishes: _meals == null ? null : _hasDishes,
          subtitle: _family
              ? 'Cả viện · ${dm(week.first)} → ${dm(week.last)}'
              : 'Cả viện · Tuần ${dm(week.first)} → ${dm(week.last)}',
          // Xem thực đơn đã công bố của tuần trước, tuần sau; đang ở tuần khác thì có nút về tuần này.
          onPreviousWeek: _family ? null : () => _select(_day.subtract(const Duration(days: 7))),
          onNextWeek: _family ? null : () => _select(_day.add(const Duration(days: 7))),
          onThisWeek: _family || _monday == mondayOf(_today) ? null : () => _select(_today),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (_canPlan && _nextLoaded) ...[
              _KitchenCard(weekStart: _nextMonday, menu: _next, onTap: _openNext),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: _openAll, child: const Text('Tất cả thực đơn tuần')),
              ),
            ],
            NoticeBlock(
              icon: LucideIcons.info,
              children: [
                Text(
                  _family
                      ? 'Đây là thực đơn chung của viện. Món ăn có thể thay đổi theo chế độ ăn của từng người.'
                      : 'Khi phục vụ, đối chiếu dị ứng và chế độ ăn trong hồ sơ từng người.',
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_error != null) ...[
              Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
              OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
            ] else if (meals == null && _meals == null)
              const Center(child: CircularProgressIndicator())
            else if (meals == null || meals.isEmpty)
              Text('Chưa có thực đơn công bố cho ngày này.', style: text.bodyMedium)
            else
              for (var i = 0; i < meals.length; i++) ...[
                _mealCard(
                  context,
                  meals[i],
                  past: isToday && (upcoming == null ? true : i < upcoming),
                  next: i == upcoming,
                ),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }

  Widget _mealCard(BuildContext context, Map<String, dynamic> meal, {required bool past, required bool next}) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dishes = ((meal['dishes'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return Opacity(
      opacity: past ? 0.7 : 1,
      child: MenuCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('${meal['name']}', style: text.titleMedium),
                if (meal['expectedTime'] != null) ...[
                  const SizedBox(width: 8),
                  Text('${meal['expectedTime']}', style: text.bodySmall),
                ],
                const Spacer(),
                if (past) Text('Đã qua', style: text.labelMedium),
                if (next) Text('Sắp tới', style: text.labelMedium?.copyWith(color: scheme.secondary)),
              ],
            ),
            if (dishes.isEmpty) Text('Chưa có món.', style: text.bodySmall),
            for (final dish in dishes) DishTile(api: widget.api, dish: dish),
          ],
        ),
      ),
    );
  }
}

/// Thẻ thực đơn tuần sau của bếp: tình trạng và một chạm để làm bước tiếp theo.
class _KitchenCard extends StatelessWidget {
  const _KitchenCard({required this.weekStart, required this.menu, required this.onTap});

  final DateTime weekStart;
  final Map<String, dynamic>? menu;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final m = menu;
    final (String status, Color? color) = switch (m?['status']) {
      null => ('Chưa lập · bấm để tạo', null),
      'DRAFT' when m!['returnReason'] != null => ('Bị trả lại · sửa và gửi lại', tones.attentionInk),
      'DRAFT' => ('Nháp · đang xếp món', null),
      'PENDING_PUBLICATION' => (
        'Chờ Quản lý viện duyệt${m!['submittedAt'] == null ? '' : ' · gửi ${vnDateTime(m['submittedAt'] as String).substring(0, 11)}'}',
        tones.attentionInk,
      ),
      final s => (menuStatusName(s), tones.settledInk),
    };
    final title = 'Thực đơn tuần ${dm(weekStart)} → ${dm(weekStart.add(const Duration(days: 6)))}';
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(LucideIcons.utensils, size: 20, color: scheme.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleSmall),
                    Text(status, style: text.bodySmall?.copyWith(color: color)),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 20, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
