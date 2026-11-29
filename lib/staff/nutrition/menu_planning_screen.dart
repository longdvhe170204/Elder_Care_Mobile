import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/notifications/notification_api.dart' show newIdempotencyKey;
import '../../common/theme/app_theme.dart';
import '../../common/widgets/header_app_bar.dart';
import '../../common/widgets/status_pill.dart';
import 'menu_widgets.dart';

/// Nhân viên bếp lập thực đơn tuần chung trên app (011 T062a; US3, FR-023 → FR-025a, FR-029; Q-454; thiết kế lại
/// 2026-11-29 theo Figma "03 · App nhân viên"): tạo Nháp (sao chép tuần trước hoặc bắt đầu trống), xếp món theo ngày, bữa,
/// xem số suất dự kiến và số người theo dị ứng, gửi duyệt, rút lại, hủy. Công bố, trả lại của Quản lý viện và đổi món sau
/// công bố vẫn ở web. Chỉ trực tuyến: sửa nội dung cần `If-Match` theo phiên bản nên không đưa vào hàng đợi ngoại tuyến.
/// Như web, không kiểm độ phủ, lặp món, dị ứng.

const menuStatusNames = {
  'DRAFT': 'Nháp',
  'PENDING_PUBLICATION': 'Chờ duyệt',
  'PUBLISHED': 'Đã công bố',
  'APPLIED': 'Đã áp dụng',
  'CANCELLED': 'Đã hủy',
};

const _statusTones = {
  'DRAFT': StatusTone.neutral,
  'PENDING_PUBLICATION': StatusTone.attention,
  'PUBLISHED': StatusTone.settled,
  'APPLIED': StatusTone.settled,
  'CANCELLED': StatusTone.neutralOutline,
};

String menuStatusName(Object? s) => menuStatusNames[s] ?? '$s';

/// Chụp (`camera` true) hoặc chọn một ảnh món, trả (nội dung, tên tệp); `null` khi người dùng bỏ. Test truyền bản giả.
typedef DishPhotoPicker = Future<(List<int>, String)?> Function(bool camera);

/// Máy ảnh, thư viện ảnh của thiết bị qua `image_picker` (gói đã duyệt); thu nhỏ để dưới giới hạn 5 MB của ảnh món.
Future<(List<int>, String)?> deviceDishPhoto(bool camera) async {
  final file = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    imageQuality: 85,
  );
  if (file == null) return null;
  return (await file.readAsBytes(), file.name);
}

StatusPill _pill(Object? s) => StatusPill(label: menuStatusName(s), tone: _statusTones[s] ?? StatusTone.neutral);

/// Danh mục bữa (đang dùng, theo thứ tự) và món (mọi trạng thái, để biết món nào không còn Hiệu lực).
class MenuCatalog {
  MenuCatalog(this.meals, this.dishes);

  final List<Map<String, dynamic>> meals;
  final List<Map<String, dynamic>> dishes;

  Map<String, dynamic> dish(Object? id) =>
      dishes.firstWhere((d) => d['id'] == id, orElse: () => {'id': id, 'name': 'Món mã $id'});

  Map<String, dynamic> meal(Object? id) =>
      meals.firstWhere((m) => m['id'] == id, orElse: () => {'id': id, 'name': 'Bữa mã $id'});

  bool active(Object? dishId) => dish(dishId)['status'] == 'ACTIVE';

  static Future<MenuCatalog> load(ApiClient api) async {
    final results = await Future.wait([api.getList('/nutrition/meals'), api.getList('/nutrition/dishes')]);
    final meals = results[0].cast<Map<String, dynamic>>().where((m) => (m['status'] ?? 'ACTIVE') == 'ACTIVE').toList()
      ..sort((a, b) => ((a['sortOrder'] as int?) ?? 0).compareTo((b['sortOrder'] as int?) ?? 0));
    return MenuCatalog(meals, results[1].cast<Map<String, dynamic>>());
  }
}

TextStyle? _errorStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error);

// ---------------------------------------------------------------------------------------------------------------------
// Danh sách thực đơn theo tuần

/// Mọi thực đơn tuần của bếp theo từng tuần; lối vào từ "Tất cả thực đơn tuần" ở màn Thực đơn.
class MenuPlanningScreen extends StatefulWidget {
  const MenuPlanningScreen({super.key, required this.api, this.today});

  final ApiClient api;

  /// Ngày hôm nay theo giờ Việt Nam; test đặt sẵn.
  final DateTime? today;

  @override
  State<MenuPlanningScreen> createState() => _MenuPlanningScreenState();
}

class _MenuPlanningScreenState extends State<MenuPlanningScreen> {
  late DateTime _week = mondayOf(widget.today ?? vietnamNow());
  List<Map<String, dynamic>>? _menus;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _menus = null;
      _error = null;
    });
    try {
      final rows = await widget.api.getList('/menus?week=${isoDate(_week)}');
      if (mounted) setState(() => _menus = rows.cast<Map<String, dynamic>>());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  void _moveWeek(int days) {
    setState(() => _week = _week.add(Duration(days: days)));
    unawaited(_load());
  }

  Future<void> _create() async {
    final id = await showCreateMenuSheet(context, widget.api, _week);
    if (id == null || !mounted) return;
    await _open(id);
  }

  Future<void> _open(int id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => MenuWeekScreen(api: widget.api, id: id),
      ),
    );
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final menus = _menus;
    return Scaffold(
      appBar: headerAppBar(context, title: 'Thực đơn các tuần'),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Tuần trước',
                  onPressed: () => _moveWeek(-7),
                  icon: const Icon(LucideIcons.chevronLeft),
                ),
                Expanded(
                  child: Text(
                    '${dm(_week)} → ${dmy(_week.add(const Duration(days: 6)))}',
                    textAlign: TextAlign.center,
                    style: text.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Tuần sau',
                  onPressed: () => _moveWeek(7),
                  icon: const Icon(LucideIcons.chevronRight),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _create, child: const Text('Tạo thực đơn tuần')),
            const SizedBox(height: 16),
            if (_error != null) ...[
              Text(_error!, style: _errorStyle(context)),
              OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
            ] else if (menus == null)
              const Center(child: CircularProgressIndicator())
            else if (menus.isEmpty)
              Text('Tuần này chưa có thực đơn. Tạo thực đơn tuần rồi gửi Quản lý viện duyệt.', style: text.bodyMedium)
            else
              MenuCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final m in menus)
                      ListTile(
                        minTileHeight: 64,
                        title: Text('Thực đơn tuần ${dmy(parseDate(m['weekStart'] as String))}'),
                        subtitle: m['submittedAt'] == null
                            ? null
                            : Text(
                                'Gửi duyệt ${vnDateTime(m['submittedAt'] as String)}'
                                '${m['submittedBy'] == null ? '' : ', ${m['submittedBy']}'}',
                              ),
                        trailing: _pill(m['status']),
                        onTap: () => _open(m['id'] as int),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Tạo thực đơn tuần

/// Mở sheet tạo thực đơn Nháp (FR-023), mặc định tuần [weekStart]. Trả id thực đơn vừa tạo, `null` khi đóng.
Future<int?> showCreateMenuSheet(BuildContext context, ApiClient api, DateTime weekStart) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _CreateMenuSheet(api: api, weekStart: weekStart),
);

class _CreateMenuSheet extends StatefulWidget {
  const _CreateMenuSheet({required this.api, required this.weekStart});

  final ApiClient api;
  final DateTime weekStart;

  @override
  State<_CreateMenuSheet> createState() => _CreateMenuSheetState();
}

/// Lựa chọn "Bắt đầu trống".
const _empty = -1;

class _CreateMenuSheetState extends State<_CreateMenuSheet> {
  late DateTime _week = widget.weekStart;
  List<Map<String, dynamic>>? _previous;
  bool _taken = false;
  int _choice = _empty;
  bool _busy = false;
  String? _error;
  final _key = newIdempotencyKey();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _previous = null;
      _error = null;
    });
    List<Map<String, dynamic>> active(List<dynamic> rows) =>
        rows.cast<Map<String, dynamic>>().where((m) => m['status'] != 'CANCELLED').toList();
    try {
      final results = await Future.wait([
        widget.api.getList('/menus?week=${isoDate(_week.subtract(const Duration(days: 7)))}'),
        widget.api.getList('/menus?week=${isoDate(_week)}'),
      ]);
      if (!mounted) return;
      final previous = active(results[0]);
      setState(() {
        _previous = previous;
        _taken = active(results[1]).isNotEmpty;
        _choice = previous.isEmpty ? _empty : previous.first['id'] as int;
      });
    } on Exception {
      if (mounted) setState(() => _previous = const []);
    }
  }

  void _moveWeek(int days) {
    setState(() => _week = _week.add(Duration(days: days)));
    unawaited(_load());
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await widget.api.requestResponse(
        'POST',
        '/menus',
        body: {'weekStart': isoDate(_week), if (_choice != _empty) 'copyFromId': _choice},
        headers: {'Idempotency-Key': _key},
      );
      final id = int.tryParse((response.headers['location'] ?? '').split('/').last);
      if (mounted) Navigator.of(context).pop(id);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = backendMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final previous = _previous;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Tạo thực đơn tuần', style: text.titleLarge),
              const SizedBox(height: 2),
              Text('Thực đơn mới ở Nháp, chỉ bếp thấy cho tới khi Quản lý viện công bố.', style: text.bodySmall),
              const SizedBox(height: 16),
              Text('Tuần', style: text.titleSmall),
              const SizedBox(height: 6),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: scheme.outline),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Tuần trước',
                      onPressed: () => _moveWeek(-7),
                      icon: const Icon(LucideIcons.chevronLeft),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text('${dm(_week)} → ${dmy(_week.add(const Duration(days: 6)))}', style: text.titleMedium),
                          if (previous != null)
                            Text(
                              _taken ? 'Tuần này đã có thực đơn' : 'Chưa có thực đơn',
                              style: text.labelMedium?.copyWith(color: _taken ? tones.attentionInk : tones.settledInk),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tuần sau',
                      onPressed: () => _moveWeek(7),
                      icon: const Icon(LucideIcons.chevronRight),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('Bắt đầu từ', style: text.titleSmall),
              const SizedBox(height: 6),
              if (previous == null)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                RadioGroup<int>(
                  groupValue: _choice,
                  onChanged: (v) => setState(() => _choice = v ?? _empty),
                  child: Column(
                    children: [
                      for (final m in previous)
                        _ChoiceCard(
                          value: m['id'] as int,
                          selected: _choice == m['id'],
                          title: 'Sao chép thực đơn tuần ${dm(parseDate(m['weekStart'] as String))}',
                          subtitle: '${menuStatusName(m['status'])} · Món Ngừng dùng sẽ được đánh dấu để thay.',
                          onTap: () => setState(() => _choice = m['id'] as int),
                        ),
                      _ChoiceCard(
                        value: _empty,
                        selected: _choice == _empty,
                        title: 'Bắt đầu trống',
                        subtitle: 'Tự thêm món cho từng ngày, từng bữa.',
                        onTap: () => setState(() => _choice = _empty),
                      ),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: _errorStyle(context)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy || _taken || previous == null ? null : _submit,
                child: const Text('Tạo thực đơn Nháp'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.value,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final int value;
  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? scheme.secondaryContainer : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
            child: Row(
              children: [
                Radio<int>(value: value),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleSmall),
                      Text(subtitle, style: text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Thực đơn tuần: xếp món, gửi duyệt

/// Một thực đơn tuần: tiến trình (Xếp món → Chờ duyệt → Công bố), món theo ngày đang chọn và từng bữa; Nháp thì thêm, bỏ
/// món, lưu, gửi duyệt, hủy; Chờ duyệt thì rút lại; trạng thái khác chỉ xem.
class MenuWeekScreen extends StatefulWidget {
  const MenuWeekScreen({super.key, required this.api, required this.id, DishPhotoPicker? pickPhoto})
    : pickPhoto = pickPhoto ?? deviceDishPhoto;

  final ApiClient api;
  final int id;

  /// Chụp hoặc chọn ảnh món; test truyền bản giả.
  final DishPhotoPicker pickPhoto;

  @override
  State<MenuWeekScreen> createState() => _MenuWeekScreenState();
}

class _MenuWeekScreenState extends State<MenuWeekScreen> {
  MenuCatalog? _catalog;
  Map<String, dynamic>? _menu;
  String? _etag;
  List<Map<String, dynamic>> _rows = [];
  bool _dirty = false, _busy = false;
  DateTime? _day;
  String? _loadError, _actionError, _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<Object>([
        if (_catalog == null) MenuCatalog.load(widget.api),
        widget.api.requestResponse('GET', '/menus/${widget.id}'),
      ]);
      if (!mounted) return;
      final response = results.last as ApiResponse;
      final menu = response.body as Map<String, dynamic>;
      setState(() {
        if (results.length == 2) _catalog = results.first as MenuCatalog;
        _menu = menu;
        _etag = response.headers['etag'];
        _rows = [
          for (final r in ((menu['content'] as Map?)?['dishes'] as List?) ?? const [])
            {'date': (r as Map)['date'], 'mealId': r['mealId'], 'dishId': r['dishId']},
        ];
        _dirty = false;
        _day ??= parseDate(menu['weekStart'] as String);
        _loadError = null;
      });
    } on Exception catch (e) {
      if (mounted) setState(() => _loadError = backendMessage(e));
    }
  }

  String get _status => '${_menu?['status']}';

  bool get _editable => _status == 'DRAFT';

  List<DateTime> get _days => weekOf(parseDate(_menu!['weekStart'] as String));

  List<Map<String, dynamic>> _cell(String date, Object? mealId) =>
      _rows.where((r) => r['date'] == date && r['mealId'] == mealId).toList();

  void _change(VoidCallback edit) => setState(() {
    edit();
    _dirty = true;
    _notice = null;
    _actionError = null;
  });

  Future<bool> _save() async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.api.requestJson(
        'PUT',
        '/menus/${widget.id}',
        body: {'dishes': _rows},
        headers: {'Idempotency-Key': newIdempotencyKey(), 'If-Match': ?_etag},
      );
      await _load();
      if (mounted) setState(() => _notice = 'Đã lưu nội dung.');
      return true;
    } on Exception catch (e) {
      if (mounted) setState(() => _actionError = backendMessage(e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _command(String command, String done, {String? reason}) async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.api.post(
        '/menus/${widget.id}/$command',
        reason == null ? const {} : {'reason': reason},
        headers: {'Idempotency-Key': newIdempotencyKey()},
      );
      await _load();
      if (mounted) setState(() => _notice = done);
    } on Exception catch (e) {
      if (mounted) setState(() => _actionError = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_dirty && !await _save()) return;
    await _command('submit', 'Đã gửi Quản lý viện duyệt.');
  }

  Future<void> _cancel() async {
    final reason = await showDialog<String>(context: context, builder: (_) => const _ReasonDialog());
    if (reason != null) await _command('cancel', 'Đã hủy thực đơn.', reason: reason);
  }

  Future<void> _addDishes(DateTime day, Map<String, dynamic> meal) async {
    final date = isoDate(day);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddDishSheet(
        api: widget.api,
        catalog: _catalog!,
        title: '${dayLabel(day)} · ${meal['name']}',
        existing: {for (final r in _cell(date, meal['id'])) r['dishId']},
        onAdd: (dishId) => _change(() => _rows.add({'date': date, 'mealId': meal['id'], 'dishId': dishId})),
        pickPhoto: widget.pickPhoto,
        onDishChanged: () => setState(() {}),
      ),
    );
  }

  Future<bool> _confirmDiscard() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bỏ thay đổi chưa lưu?'),
          content: const Text('Các món vừa thêm, bỏ chưa được lưu sẽ mất.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Ở lại')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Bỏ thay đổi')),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final menu = _menu;
    final catalog = _catalog;
    if (menu == null || catalog == null) {
      return Scaffold(
        appBar: headerAppBar(context, title: 'Thực đơn tuần'),
        body: Center(
          child: _loadError == null
              ? const CircularProgressIndicator()
              : Padding(padding: const EdgeInsets.all(16), child: Text(_loadError!)),
        ),
      );
    }
    final tones = Theme.of(context).extension<Tones>()!;
    final text = Theme.of(context).textTheme;
    final days = _days;
    final day = _day!;
    final start = days.first;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard()) navigator.pop();
      },
      child: Scaffold(
        appBar: headerAppBar(
          context,
          title: 'Thực đơn tuần',
          actions: [
            if (_editable)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: tones.headerInk),
                onPressed: _busy ? null : _cancel,
                child: const Text('Hủy thực đơn…'),
              ),
          ],
          bottom: DayStrip(
            days: days,
            selected: day,
            onSelect: (d) => setState(() => _day = d),
            hasDishes: (d) => _rows.any((r) => r['date'] == isoDate(d)),
            subtitle: '${dm(start)} → ${dmy(days.last)} · ${menuStatusName(_status)}',
          ),
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _progress(context, catalog),
              ..._notices(context, catalog),
              if (_notice != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_notice!, style: text.bodyMedium),
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Text(dayLabel(day).toUpperCase(), style: text.labelLarge)),
                  if (_status != 'CANCELLED')
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              _PlanningScreen(api: widget.api, menu: menu, catalog: catalog, initialDay: day),
                        ),
                      ),
                      child: const Text('Số suất và dị ứng'),
                    ),
                ],
              ),
              for (final meal in catalog.meals) ...[_mealCard(context, catalog, day, meal), const SizedBox(height: 12)],
            ],
          ),
        ),
        bottomNavigationBar: _actions(context),
      ),
    );
  }

  /// Thanh 3 bước và tóm tắt theo trạng thái.
  Widget _progress(BuildContext context, MenuCatalog catalog) {
    final text = Theme.of(context).textTheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final menu = _menu!;
    final step = switch (_status) {
      'DRAFT' => 1,
      'PENDING_PUBLICATION' => 2,
      'PUBLISHED' || 'APPLIED' => 4,
      _ => 0,
    };
    final children = <Widget>[];
    if (_status == 'DRAFT') {
      final total = 7 * catalog.meals.length;
      final filled = {for (final r in _rows) '${r['date']}|${r['mealId']}'}.length;
      final empty = [
        for (final d in _days)
          if (!_rows.any((r) => r['date'] == isoDate(d))) weekdayShort[d.weekday - 1],
      ];
      children.addAll([
        Row(
          children: [
            Text('Đã xếp $filled/$total bữa', style: text.labelLarge),
            const Spacer(),
            if (empty.isNotEmpty) Text('Còn trống ${empty.length} ngày', style: text.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : filled / total,
            minHeight: 6,
            color: tones.brandGraphic,
            semanticsLabel: 'Đã xếp $filled trên $total bữa',
          ),
        ),
      ]);
    } else if (_status == 'PENDING_PUBLICATION') {
      children.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Icon(LucideIcons.clock, size: 18, color: tones.attentionInk)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Đang chờ Quản lý viện duyệt', style: text.titleSmall?.copyWith(color: tones.attentionInk)),
                  if (menu['submittedAt'] != null)
                    Text(
                      'Gửi lúc ${vnDateTime(menu['submittedAt'] as String)}'
                      '${menu['submittedBy'] == null ? '' : ' · ${menu['submittedBy']}'}',
                      style: text.bodySmall,
                    ),
                  Text(
                    'Không sửa được khi đang chờ. Muốn sửa thì bấm Rút lại, thực đơn về Nháp.',
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (step == 4) {
      children.add(
        Text(
          '${menuStatusName(_status)}'
          '${menu['publishedAt'] == null ? '' : ' lúc ${vnDateTime(menu['publishedAt'] as String)}'}. '
          'Đổi món sau công bố làm trên web.',
          style: text.bodyMedium,
        ),
      );
    }
    return MenuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (step > 0) _Stepper(step: step),
          if (step > 0 && children.isNotEmpty) const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  /// Lý do trả lại, món không còn Hiệu lực, lý do hủy.
  List<Widget> _notices(BuildContext context, MenuCatalog catalog) {
    final text = Theme.of(context).textTheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final menu = _menu!;
    final out = <Widget>[];
    void add(Widget w) => out.addAll([const SizedBox(height: 12), w]);
    if (_editable && menu['returnReason'] != null) {
      add(
        NoticeBlock(
          icon: LucideIcons.messageCircle,
          attention: true,
          children: [
            Text('Quản lý viện trả lại', style: text.titleSmall?.copyWith(color: tones.attentionInk)),
            Text('${menu['returnReason']}', style: text.bodyMedium),
            Text('Sửa theo góp ý rồi gửi duyệt lại.', style: text.bodySmall),
          ],
        ),
      );
    }
    final flagged = _rows.where((r) => !catalog.active(r['dishId'])).toList();
    if (_editable && flagged.isNotEmpty) {
      add(
        NoticeBlock(
          icon: LucideIcons.triangleAlert,
          attention: true,
          children: [
            Text(
              '${flagged.length} món không còn Hiệu lực',
              style: text.titleSmall?.copyWith(color: tones.attentionInk),
            ),
            for (final r in flagged)
              Text(
                '${catalog.dish(r['dishId'])['name']} · ${dayLabel(parseDate(r['date'] as String))}, '
                '${catalog.meal(r['mealId'])['name']}',
                style: text.bodyMedium,
              ),
            Text('Thay các món này trước khi gửi duyệt.', style: text.bodySmall),
          ],
        ),
      );
    }
    if (_status == 'CANCELLED') {
      add(
        NoticeBlock(
          icon: LucideIcons.info,
          children: [
            Text('Thực đơn đã hủy', style: text.titleSmall),
            if (menu['cancelReason'] != null) Text('${menu['cancelReason']}', style: text.bodyMedium),
          ],
        ),
      );
    }
    return out;
  }

  Widget _mealCard(BuildContext context, MenuCatalog catalog, DateTime day, Map<String, dynamic> meal) {
    final text = Theme.of(context).textTheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final rows = _cell(isoDate(day), meal['id']);
    return MenuCard(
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
              Text(
                rows.isEmpty ? 'Chưa có món' : '${rows.length} món',
                style: text.labelMedium?.copyWith(color: rows.isEmpty ? tones.attentionInk : null),
              ),
            ],
          ),
          for (final row in rows)
            DishTile(
              api: widget.api,
              dish: catalog.dish(row['dishId']),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!catalog.active(row['dishId']))
                    Text('Cần thay', style: text.labelMedium?.copyWith(color: tones.attentionInk)),
                  if (_editable)
                    IconButton(
                      tooltip: 'Bỏ ${catalog.dish(row['dishId'])['name']}, ${dayLabel(day)}, ${meal['name']}',
                      onPressed: () => _change(() => _rows.remove(row)),
                      icon: const Icon(LucideIcons.x, size: 20),
                    ),
                ],
              ),
            ),
          if (_editable)
            Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                label: 'Thêm món ${dayLabel(day)}, ${meal['name']}',
                button: true,
                excludeSemantics: true,
                child: TextButton.icon(
                  onPressed: () => _addDishes(day, meal),
                  icon: const Icon(LucideIcons.plus, size: 18),
                  label: const Text('Thêm món'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _actions(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final scheme = Theme.of(context).colorScheme;
    final List<Widget> buttons;
    if (_editable) {
      buttons = [
        Expanded(
          child: OutlinedButton(onPressed: _busy || !_dirty ? null : _save, child: const Text('Lưu nháp')),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(onPressed: _busy ? null : _submit, child: const Text('Gửi duyệt')),
        ),
      ];
    } else if (_status == 'PENDING_PUBLICATION') {
      buttons = [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _busy ? null : () => _command('withdraw', 'Đã rút lại, thực đơn về Nháp.'),
            icon: const Icon(LucideIcons.undo2, size: 18),
            label: const Text('Rút lại để sửa'),
          ),
        ),
      ];
    } else {
      return null;
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_actionError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_actionError!, style: _errorStyle(context)),
                ),
              if (_dirty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Có thay đổi chưa lưu', style: text.labelMedium?.copyWith(color: tones.attentionInk)),
                ),
              Row(children: buttons),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ba bước của thực đơn: bước đã qua có dấu tích, bước hiện tại nổi bật.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final text = Theme.of(context).textTheme;
    const labels = ['Xếp món', 'Chờ duyệt', 'Công bố'];
    Widget item(int i) {
      final n = i + 1;
      final done = n < step;
      final current = n == step;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? tones.settledInk : (current ? scheme.primary : null),
              border: done || current ? null : Border.all(color: scheme.outline),
            ),
            child: done
                ? Icon(LucideIcons.check, size: 14, color: scheme.onPrimary)
                : Text(
                    '$n',
                    style: text.labelMedium?.copyWith(color: current ? scheme.onPrimary : scheme.onSurfaceVariant),
                  ),
          ),
          const SizedBox(width: 6),
          Text(
            labels[i],
            style: (current ? text.labelLarge : text.bodySmall)?.copyWith(
              color: current ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return Semantics(
      label: 'Bước ${step.clamp(1, 3)} trên 3: ${labels[step.clamp(1, 3) - 1]}',
      excludeSemantics: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < 3; i++) ...[
            item(i),
            if (i < 2) SizedBox(width: 14, child: Divider(color: scheme.outlineVariant, height: 1)),
          ],
        ],
      ),
    );
  }
}

/// Sheet thêm món cho một ngày, bữa: tìm món Hiệu lực, thêm nhiều món liền; món đã có thì mờ, ghi "Đã có". Mỗi món có nút
/// thêm, đổi ảnh (chụp hoặc chọn ảnh có sẵn; `PUT /nutrition/dishes/{id}/image`, JPEG, PNG tối đa 5 MB; FR-004): ảnh gắn
/// với món trong danh mục nên hiện ở mọi thực đơn có món đó.
class _AddDishSheet extends StatefulWidget {
  const _AddDishSheet({
    required this.api,
    required this.catalog,
    required this.title,
    required this.existing,
    required this.onAdd,
    required this.pickPhoto,
    required this.onDishChanged,
  });

  final ApiClient api;
  final MenuCatalog catalog;
  final String title;
  final Set<Object?> existing;
  final ValueChanged<int> onAdd;
  final DishPhotoPicker pickPhoto;
  final VoidCallback onDishChanged;

  @override
  State<_AddDishSheet> createState() => _AddDishSheetState();
}

/// Giới hạn ảnh món của backend (FR-004).
const _maxDishImage = 5 * 1024 * 1024;

class _AddDishSheetState extends State<_AddDishSheet> {
  late final Set<Object?> _existing = {...widget.existing};
  String _query = '';
  Object? _uploading;
  String? _photoError, _photoNotice;

  Future<void> _changePhoto(Map<String, dynamic> dish) async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 56,
              leading: const Icon(LucideIcons.camera),
              title: const Text('Chụp ảnh'),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(LucideIcons.image),
              title: const Text('Chọn ảnh có sẵn'),
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (camera == null || !mounted) return;
    final picked = await widget.pickPhoto(camera);
    if (picked == null || !mounted) return;
    final (bytes, name) = picked;
    setState(() {
      _photoError = null;
      _photoNotice = null;
    });
    if (bytes.length > _maxDishImage) {
      setState(() => _photoError = 'Ảnh tối đa 5 MB. Chọn ảnh nhỏ hơn.');
      return;
    }
    setState(() => _uploading = dish['id']);
    try {
      final updated = await widget.api.uploadFile(
        '/nutrition/dishes/${dish['id']}/image',
        'file',
        bytes,
        name,
        name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg',
        headers: {'Idempotency-Key': newIdempotencyKey()},
        method: 'PUT',
      );
      if (!mounted) return;
      final index = widget.catalog.dishes.indexWhere((d) => d['id'] == dish['id']);
      if (updated != null && index >= 0) widget.catalog.dishes[index] = {...dish, ...updated};
      widget.onDishChanged();
      setState(() => _photoNotice = 'Đã cập nhật ảnh ${dish['name']}.');
    } on Exception catch (e) {
      if (mounted) setState(() => _photoError = backendMessage(e));
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  Widget _photoButton(Map<String, dynamic> dish) {
    final text = Theme.of(context).textTheme;
    if (_uploading == dish['id']) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 8),
            Text('Đang tải ảnh…', style: text.bodySmall),
          ],
        ),
      );
    }
    final label = dish['imageUrl'] == null ? 'Thêm ảnh' : 'Đổi ảnh';
    return Semantics(
      label: '$label ${dish['name']}',
      button: true,
      excludeSemantics: true,
      child: TextButton.icon(
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
        onPressed: _uploading == null ? () => _changePhoto(dish) : null,
        icon: const Icon(LucideIcons.camera, size: 16),
        label: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final q = _query.trim().toLowerCase();
    final dishes = widget.catalog.dishes
        .where((d) => d['status'] == 'ACTIVE' && (q.isEmpty || '${d['name']}'.toLowerCase().contains(q)))
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Thêm món', style: text.titleLarge),
              Text('${widget.title} · đang có ${_existing.length} món', style: text.bodySmall),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  labelText: 'Tìm món Hiệu lực',
                  prefixIcon: Icon(LucideIcons.search, size: 18),
                ),
              ),
              if (_photoError != null || _photoNotice != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _photoError ?? _photoNotice!,
                      style: _photoError != null ? _errorStyle(context) : text.bodyMedium,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Flexible(
                child: dishes.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Không có món Hiệu lực phù hợp.', style: text.bodyMedium),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: dishes.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final d = dishes[i];
                          final has = _existing.contains(d['id']);
                          return DishTile(
                            api: widget.api,
                            dish: d,
                            faded: has,
                            below: _photoButton(d),
                            trailing: has
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(LucideIcons.check, size: 16, color: tones.settledInk),
                                      const SizedBox(width: 4),
                                      Text('Đã có', style: text.labelMedium?.copyWith(color: tones.settledInk)),
                                    ],
                                  )
                                : IconButton.filledTonal(
                                    tooltip: 'Thêm ${d['name']}',
                                    onPressed: () {
                                      widget.onAdd(d['id'] as int);
                                      setState(() => _existing.add(d['id']));
                                    },
                                    icon: const Icon(LucideIcons.plus, size: 18),
                                  ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              Text('Chạm dấu + để thêm, thêm được nhiều món liền. Món Ngừng dùng không hiện.', style: text.bodySmall),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Xong')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hỏi lý do hủy thực đơn (bắt buộc).
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog();

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();
  bool _missing = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Hủy thực đơn tuần?'),
      content: TextField(
        controller: _reason,
        maxLines: 3,
        decoration: InputDecoration(labelText: 'Lý do', errorText: _missing ? 'Nhập lý do' : null),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Thôi')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
          onPressed: () {
            final reason = _reason.text.trim();
            if (reason.isEmpty) {
              setState(() => _missing = true);
            } else {
              Navigator.of(context).pop(reason);
            }
          },
          child: const Text('Hủy thực đơn'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Số suất và dị ứng

/// Số suất dự kiến và số người cao tuổi theo loại dị ứng mỗi ngày, bữa (FR-025a): không tên, phòng, tầng; chỉ xem.
class _PlanningScreen extends StatefulWidget {
  const _PlanningScreen({required this.api, required this.menu, required this.catalog, required this.initialDay});

  final ApiClient api;
  final Map<String, dynamic> menu;
  final MenuCatalog catalog;
  final DateTime initialDay;

  @override
  State<_PlanningScreen> createState() => _PlanningScreenState();
}

class _PlanningScreenState extends State<_PlanningScreen> {
  late DateTime _day = widget.initialDay;
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.getList('/menus/${widget.menu['id']}/pre-submit-info');
      if (mounted) setState(() => _rows = rows.cast<Map<String, dynamic>>());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final days = weekOf(parseDate(widget.menu['weekStart'] as String));
    final rows = _rows;
    final ofDay = (rows ?? const <Map<String, dynamic>>[]).where((r) => r['date'] == isoDate(_day)).toList()
      ..sort(
        (a, b) => widget.catalog.meals
            .indexWhere((m) => m['id'] == a['mealId'])
            .compareTo(widget.catalog.meals.indexWhere((m) => m['id'] == b['mealId'])),
      );
    return Scaffold(
      appBar: headerAppBar(
        context,
        title: 'Số suất và dị ứng',
        bottom: DayStrip(
          days: days,
          selected: _day,
          onSelect: (d) => setState(() => _day = d),
          subtitle: 'Tuần ${dm(days.first)} → ${dm(days.last)} · số dự kiến',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const NoticeBlock(
            icon: LucideIcons.info,
            children: [Text('Chỉ là số đếm để lên món, không có tên, phòng, tầng. Không chặn gửi duyệt.')],
          ),
          const SizedBox(height: 12),
          Text(dayLabel(_day).toUpperCase(), style: text.labelLarge),
          const SizedBox(height: 8),
          if (_error != null)
            Text(_error!, style: _errorStyle(context))
          else if (rows == null)
            const Center(child: CircularProgressIndicator())
          else if (ofDay.isEmpty)
            Text('Chưa có số liệu cho ngày này.', style: text.bodyMedium)
          else
            for (final r in ofDay) ...[
              _PlanningCard(row: r, meal: widget.catalog.meal(r['mealId'])),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _PlanningCard extends StatelessWidget {
  const _PlanningCard({required this.row, required this.meal});

  final Map<String, dynamic> row;
  final Map<String, dynamic> meal;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    int n(String k) => (row[k] as num?)?.toInt() ?? 0;
    final total = n('residentPortions') + n('familyPortions') + n('staffPortions');
    final allergies = ((row['allergyCounts'] as List?) ?? const []).cast<Map<String, dynamic>>();
    Widget box(String label, int value) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$value', style: text.headlineSmall),
            Text(label, style: text.labelSmall),
          ],
        ),
      ),
    );
    return MenuCard(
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
              Text('$total suất', style: text.labelLarge),
            ],
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                box('Người cao tuổi', n('residentPortions')),
                const SizedBox(width: 8),
                box('Người thân', n('familyPortions')),
                const SizedBox(width: 8),
                box('Nhân viên', n('staffPortions')),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (allergies.isEmpty)
            Text('Không có người cao tuổi dị ứng cần lưu ý.', style: text.bodySmall)
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Dị ứng:', style: text.labelMedium),
                for (final a in allergies)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: tones.attentionWash, borderRadius: BorderRadius.circular(14)),
                    child: Text(
                      '${a['name'] ?? 'Dị ứng khác'} · ${a['residentCount']} người',
                      style: text.labelMedium?.copyWith(color: tones.attentionInk),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
