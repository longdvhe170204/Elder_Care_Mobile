import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/notifications/notification_api.dart' show newIdempotencyKey;
import '../../common/widgets/status_pill.dart';

/// Nhân viên bếp lập thực đơn tuần chung trên app (011 T062a; US3, FR-023 → FR-025a, FR-029; Q-454): tạo Nháp (tùy chọn
/// sao chép thực đơn tuần trước), xếp món theo ngày, bữa, xem số suất dự kiến và số người theo dị ứng, gửi duyệt, rút lại,
/// hủy. Công bố, trả lại của Quản lý viện và đổi món sau công bố vẫn ở web. Chỉ trực tuyến: sửa nội dung cần `If-Match` theo
/// phiên bản nên không đưa vào hàng đợi ngoại tuyến. Như web, không kiểm độ phủ, lặp món, dị ứng.
class MenuPlanningScreen extends StatefulWidget {
  const MenuPlanningScreen({super.key, required this.api, this.today});

  final ApiClient api;

  /// Ngày hôm nay theo giờ Việt Nam; test đặt sẵn.
  final DateTime? today;

  @override
  State<MenuPlanningScreen> createState() => _MenuPlanningScreenState();
}

const _statusNames = {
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

const _commandNames = {'submit': 'Gửi duyệt', 'cancel': 'Hủy thực đơn…', 'withdraw': 'Rút lại'};

const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'];

String _two(int v) => v.toString().padLeft(2, '0');

String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

DateTime _date(String iso) {
  final d = DateTime.parse(iso);
  return DateTime.utc(d.year, d.month, d.day);
}

String _dmy(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

String _dayLabel(String iso) {
  final d = _date(iso);
  return '${_weekdays[d.weekday - 1]}, ${_two(d.day)}/${_two(d.month)}';
}

/// Thời điểm (Instant) hiện theo giờ Việt Nam.
String _dateTime(String instant) {
  final d = DateTime.parse(instant).toUtc().add(const Duration(hours: 7));
  return '${_two(d.hour)}:${_two(d.minute)} ${_dmy(d)}';
}

DateTime _monday(DateTime d) => DateTime.utc(d.year, d.month, d.day).subtract(Duration(days: d.weekday - 1));

String _status(Object? s) => _statusNames[s] ?? '$s';

StatusPill _pill(Object? s) => StatusPill(label: _status(s), tone: _statusTones[s] ?? StatusTone.neutral);

/// Lệnh hợp lệ của bếp theo trạng thái (như `menuCommands` của web, phía bếp).
List<String> _commands(Object? status) => switch (status) {
  'DRAFT' => const ['submit', 'cancel'],
  'PENDING_PUBLICATION' => const ['withdraw'],
  _ => const [],
};

/// Danh mục bữa (đang dùng, theo thứ tự) và món, tải một lần cho các màn con.
class _Catalog {
  _Catalog(this.meals, this.dishes);

  final List<Map<String, dynamic>> meals;
  final List<Map<String, dynamic>> dishes;

  String dishName(Object? id) =>
      dishes.firstWhere((d) => d['id'] == id, orElse: () => const {})['name'] as String? ?? 'Món mã $id';

  String mealName(Object? id) =>
      meals.firstWhere((m) => m['id'] == id, orElse: () => const {})['name'] as String? ?? 'Bữa mã $id';

  static Future<_Catalog> load(ApiClient api) async {
    final results = await Future.wait([api.getList('/nutrition/meals'), api.getList('/nutrition/dishes')]);
    final meals = results[0].cast<Map<String, dynamic>>().where((m) => (m['status'] ?? 'ACTIVE') == 'ACTIVE').toList()
      ..sort((a, b) => ((a['sortOrder'] as int?) ?? 0).compareTo((b['sortOrder'] as int?) ?? 0));
    return _Catalog(meals, results[1].cast<Map<String, dynamic>>());
  }
}

class _MenuPlanningScreenState extends State<MenuPlanningScreen> {
  late DateTime _week = _monday(widget.today ?? DateTime.now().toUtc().add(const Duration(hours: 7)));
  List<Map<String, dynamic>>? _menus;
  _Catalog? _catalog;
  String? _error, _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _menus = null;
      _error = null;
    });
    try {
      _catalog ??= await _Catalog.load(widget.api);
      final rows = await widget.api.getList('/menus?week=${_iso(_week)}');
      if (mounted) setState(() => _menus = rows.cast<Map<String, dynamic>>());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  void _moveWeek(int days) {
    setState(() {
      _week = _week.add(Duration(days: days));
      _notice = null;
    });
    _load();
  }

  Future<void> _create() async {
    final week = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CreateMenuSheet(api: widget.api, weekStart: _week),
    );
    if (week == null || !mounted) return;
    setState(() {
      _week = week;
      _notice = 'Đã tạo thực đơn Nháp.';
    });
    unawaited(_load());
  }

  Future<void> _open(Map<String, dynamic> menu) async {
    final message = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _MenuDetailScreen(api: widget.api, id: menu['id'] as int, catalog: _catalog!),
      ),
    );
    if (!mounted) return;
    setState(() => _notice = message);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final menus = _menus;
    return Scaffold(
      appBar: AppBar(title: const Text('Lập thực đơn tuần')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                OutlinedButton(onPressed: () => _moveWeek(-7), child: const Text('Tuần trước')),
                Expanded(
                  child: Text(
                    '${_two(_week.day)}/${_two(_week.month)} → ${_dmy(_week.add(const Duration(days: 6)))}',
                    textAlign: TextAlign.center,
                    style: text.labelLarge,
                  ),
                ),
                OutlinedButton(onPressed: () => _moveWeek(7), child: const Text('Tuần sau')),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: _catalog == null ? null : _create, child: const Text('Tạo thực đơn tuần')),
            if (_notice != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_notice!, style: text.bodyMedium),
                ),
              ),
            const SizedBox(height: 12),
            if (_error != null) ...[
              Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
              OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
            ] else if (menus == null)
              const Center(child: CircularProgressIndicator())
            else if (menus.isEmpty)
              Text('Tuần này chưa có thực đơn. Tạo thực đơn tuần rồi gửi Quản lý viện duyệt.', style: text.bodyMedium)
            else
              for (final m in menus)
                ListTile(
                  minTileHeight: 64,
                  title: Text('Thực đơn tuần ${_dmy(_date(m['weekStart'] as String))}'),
                  subtitle: m['submittedAt'] == null
                      ? null
                      : Text(
                          'Gửi duyệt ${_dateTime(m['submittedAt'] as String)}'
                          '${m['submittedBy'] == null ? '' : ', ${m['submittedBy']}'}',
                        ),
                  trailing: _pill(m['status']),
                  onTap: () => _open(m),
                ),
          ],
        ),
      ),
    );
  }
}

/// Tạo thực đơn Nháp cho một tuần, tùy chọn sao chép thực đơn tuần trước đó (FR-023). Trả tuần đã tạo.
class _CreateMenuSheet extends StatefulWidget {
  const _CreateMenuSheet({required this.api, required this.weekStart});

  final ApiClient api;
  final DateTime weekStart;

  @override
  State<_CreateMenuSheet> createState() => _CreateMenuSheetState();
}

class _CreateMenuSheetState extends State<_CreateMenuSheet> {
  late DateTime _week = widget.weekStart;
  List<Map<String, dynamic>>? _previous;
  int? _copyFrom;
  bool _busy = false;
  String? _error;
  final _key = newIdempotencyKey();

  @override
  void initState() {
    super.initState();
    _loadPrevious();
  }

  Future<void> _loadPrevious() async {
    setState(() {
      _previous = null;
      _copyFrom = null;
    });
    try {
      final rows = await widget.api.getList('/menus?week=${_iso(_week.subtract(const Duration(days: 7)))}');
      if (mounted) {
        setState(() => _previous = rows.cast<Map<String, dynamic>>().where((m) => m['status'] != 'CANCELLED').toList());
      }
    } on Exception {
      if (mounted) setState(() => _previous = const []);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(
        '/menus',
        {'weekStart': _iso(_week), if (_copyFrom != null) 'copyFromId': _copyFrom},
        headers: {'Idempotency-Key': _key},
      );
      if (mounted) Navigator.of(context).pop(_week);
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
    final previous = _previous;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Tạo thực đơn tuần', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Thực đơn mới ở Nháp. Sao chép từ thực đơn tuần trước thì món không còn Hiệu lực được đánh dấu để thay.',
                style: text.bodySmall,
              ),
              const SizedBox(height: 16),
              Text('Tuần bắt đầu (thứ Hai)', style: text.labelLarge),
              Row(
                children: [
                  IconButton(
                    tooltip: 'Tuần trước',
                    onPressed: () {
                      setState(() => _week = _week.subtract(const Duration(days: 7)));
                      _loadPrevious();
                    },
                    icon: const Icon(LucideIcons.chevronLeft),
                  ),
                  Expanded(
                    child: Text(_dmy(_week), textAlign: TextAlign.center, style: text.bodyLarge),
                  ),
                  IconButton(
                    tooltip: 'Tuần sau',
                    onPressed: () {
                      setState(() => _week = _week.add(const Duration(days: 7)));
                      _loadPrevious();
                    },
                    icon: const Icon(LucideIcons.chevronRight),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('Sao chép từ', style: text.labelLarge),
              if (previous == null)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                RadioGroup<int?>(
                  groupValue: _copyFrom,
                  onChanged: (v) => setState(() => _copyFrom = v),
                  child: Column(
                    children: [
                      const RadioListTile<int?>(value: null, title: Text('Không sao chép')),
                      for (final m in previous)
                        RadioListTile<int?>(
                          value: m['id'] as int,
                          title: Text('Tuần ${_dmy(_date(m['weekStart'] as String))}, ${_status(m['status'])}'),
                        ),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error)),
                ),
              const SizedBox(height: 16),
              FilledButton(onPressed: _busy ? null : _submit, child: const Text('Tạo thực đơn')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chi tiết một thực đơn: trạng thái, mốc gửi duyệt, lý do trả lại, món cần thay; lệnh của bếp theo trạng thái.
class _MenuDetailScreen extends StatefulWidget {
  const _MenuDetailScreen({required this.api, required this.id, required this.catalog});

  final ApiClient api;
  final int id;
  final _Catalog catalog;

  @override
  State<_MenuDetailScreen> createState() => _MenuDetailScreenState();
}

class _MenuDetailScreenState extends State<_MenuDetailScreen> {
  Map<String, dynamic>? _menu;
  String? _etag, _error, _commandError, _notice;
  String? _asking;
  bool _busy = false, _reasonMissing = false;
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response = await widget.api.requestResponse('GET', '/menus/${widget.id}');
      if (mounted) {
        setState(() {
          _menu = response.body as Map<String, dynamic>?;
          _etag = response.headers['etag'];
          _error = null;
        });
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  void _start(String command) {
    setState(() {
      _commandError = null;
      _reasonMissing = false;
    });
    if (command == 'cancel') {
      setState(() => _asking = command);
    } else {
      _run(command);
    }
  }

  Future<void> _run(String command) async {
    final reason = _reason.text.trim();
    if (command == 'cancel' && reason.isEmpty) {
      setState(() => _reasonMissing = true);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.api.post(
        '/menus/${widget.id}/$command',
        command == 'cancel' ? {'reason': reason} : const {},
        headers: {'Idempotency-Key': newIdempotencyKey()},
      );
      _reason.clear();
      setState(() {
        _asking = null;
        _notice = '${_commandNames[command]!.replaceAll('…', '')}: xong.';
      });
      await _load();
    } on Exception catch (e) {
      if (mounted) setState(() => _commandError = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openContent(bool editable) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            _MenuContentScreen(api: widget.api, menu: _menu!, etag: _etag, catalog: widget.catalog, editable: editable),
      ),
    );
    if (saved == true && mounted) {
      setState(() => _notice = 'Đã lưu nội dung.');
      unawaited(_load());
    }
  }

  void _openPlanning() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _PlanningScreen(api: widget.api, menu: _menu!, catalog: widget.catalog),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final menu = _menu;
    final status = menu?['status'];
    final dishes = ((menu?['content'] as Map?)?['dishes'] as List?) ?? const [];
    final toReplace = ((menu?['dishesToReplace'] as List?) ?? const []).cast<Map<String, dynamic>>();
    Widget info(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium),
          Text(value, style: text.bodyLarge),
        ],
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_notice);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Chi tiết thực đơn')),
        body: menu == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_error!, style: text.bodyMedium),
                      ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Thực đơn tuần ${_dmy(_date(menu['weekStart'] as String))}', style: text.titleLarge),
                  const SizedBox(height: 4),
                  Align(alignment: Alignment.centerLeft, child: _pill(status)),
                  const SizedBox(height: 16),
                  info('Số món đã xếp', '${dishes.length}'),
                  if (toReplace.isNotEmpty)
                    info(
                      'Món cần thay (không còn Hiệu lực)',
                      toReplace.map((r) => widget.catalog.dishName(r['dishId'])).toSet().join(', '),
                    ),
                  if (menu['submittedAt'] != null)
                    info(
                      'Gửi duyệt',
                      '${_dateTime(menu['submittedAt'] as String)}'
                          '${menu['submittedBy'] == null ? '' : ', ${menu['submittedBy']}'}',
                    ),
                  if (menu['publishedAt'] != null) info('Công bố', _dateTime(menu['publishedAt'] as String)),
                  if (menu['returnReason'] != null) info('Lý do trả lại', '${menu['returnReason']}'),
                  if (menu['cancelReason'] != null) info('Lý do hủy', '${menu['cancelReason']}'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () => _openContent(status == 'DRAFT'),
                        child: Text(status == 'DRAFT' ? 'Sửa nội dung' : 'Xem nội dung'),
                      ),
                      if (status != 'CANCELLED')
                        OutlinedButton(onPressed: _openPlanning, child: const Text('Số suất và dị ứng')),
                    ],
                  ),
                  if (_notice != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(_notice!, style: text.bodyMedium),
                      ),
                    ),
                  if (_commandError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _commandError!,
                        style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  const Divider(height: 32),
                  if (_asking == 'cancel') ...[
                    TextField(
                      controller: _reason,
                      maxLines: 3,
                      decoration: InputDecoration(labelText: 'Lý do', errorText: _reasonMissing ? 'Nhập lý do' : null),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(onPressed: () => setState(() => _asking = null), child: const Text('Thôi')),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                          onPressed: _busy ? null : () => _run('cancel'),
                          child: const Text('Hủy thực đơn'),
                        ),
                      ],
                    ),
                  ] else
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final command in _commands(status))
                          command == 'submit'
                              ? FilledButton(
                                  onPressed: _busy ? null : () => _start(command),
                                  child: Text(_commandNames[command]!),
                                )
                              : OutlinedButton(
                                  onPressed: _busy ? null : () => _start(command),
                                  child: Text(_commandNames[command]!),
                                ),
                      ],
                    ),
                ],
              ),
      ),
    );
  }
}

/// Nội dung thực đơn: mỗi ngày, mỗi bữa một danh sách món dùng chung cả viện (FR-024). Nháp thì thêm, bỏ món Hiệu lực rồi
/// lưu với `If-Match`; trạng thái khác chỉ xem.
class _MenuContentScreen extends StatefulWidget {
  const _MenuContentScreen({
    required this.api,
    required this.menu,
    required this.etag,
    required this.catalog,
    required this.editable,
  });

  final ApiClient api;
  final Map<String, dynamic> menu;
  final String? etag;
  final _Catalog catalog;
  final bool editable;

  @override
  State<_MenuContentScreen> createState() => _MenuContentScreenState();
}

class _MenuContentScreenState extends State<_MenuContentScreen> {
  late final List<Map<String, dynamic>> _rows = [
    for (final r in ((widget.menu['content'] as Map?)?['dishes'] as List?) ?? const [])
      {'date': (r as Map)['date'], 'mealId': r['mealId'], 'dishId': r['dishId']},
  ];
  bool _busy = false;
  String? _error;
  final _key = newIdempotencyKey();

  Future<void> _add(String date, Map<String, dynamic> meal) async {
    final active = widget.catalog.dishes.where((d) => d['status'] == 'ACTIVE').toList();
    final dishId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Thêm món: ${_dayLabel(date)}, ${meal['name']}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (active.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Chưa có món Hiệu lực.')),
              for (final d in active)
                ListTile(
                  minTileHeight: 56,
                  title: Text('${d['name']}'),
                  onTap: () => Navigator.of(context).pop(d['id'] as int),
                ),
            ],
          ),
        ),
      ),
    );
    if (dishId != null) setState(() => _rows.add({'date': date, 'mealId': meal['id'], 'dishId': dishId}));
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.requestJson(
        'PUT',
        '/menus/${widget.menu['id']}',
        body: {'dishes': _rows},
        headers: {'Idempotency-Key': _key, 'If-Match': ?widget.etag},
      );
      if (mounted) Navigator.of(context).pop(true);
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
    final start = _date(widget.menu['weekStart'] as String);
    final days = [for (var i = 0; i < 7; i++) _iso(start.add(Duration(days: i)))];
    return Scaffold(
      appBar: AppBar(title: Text('Nội dung tuần ${_dmy(start)}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.editable
                ? 'Mỗi bữa là các món dùng chung cho cả viện. Chỉ chọn được món Hiệu lực.'
                : 'Chỉ xem: thực đơn không còn ở Nháp.',
            style: text.bodySmall,
          ),
          for (final date in days) ...[
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Text(_dayLabel(date), style: text.titleMedium),
            ),
            for (final meal in widget.catalog.meals)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${meal['name']}', style: text.labelLarge),
                      for (final row in _rows.where((r) => r['date'] == date && r['mealId'] == meal['id']).toList())
                        Row(
                          children: [
                            Expanded(child: Text(widget.catalog.dishName(row['dishId']), style: text.bodyLarge)),
                            if (widget.editable)
                              Semantics(
                                label:
                                    'Bỏ ${widget.catalog.dishName(row['dishId'])}, ${_dayLabel(date)}, ${meal['name']}',
                                button: true,
                                excludeSemantics: true,
                                child: TextButton(
                                  onPressed: () => setState(() => _rows.remove(row)),
                                  child: const Text('Bỏ'),
                                ),
                              ),
                          ],
                        ),
                      if (widget.editable)
                        Semantics(
                          label: 'Thêm món ${_dayLabel(date)}, ${meal['name']}',
                          button: true,
                          excludeSemantics: true,
                          child: TextButton.icon(
                            onPressed: () => _add(date, meal),
                            icon: const Icon(LucideIcons.plus),
                            label: const Text('Thêm món'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
      bottomNavigationBar: widget.editable
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _error!,
                          style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu nội dung')),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}

/// Số suất dự kiến và số người cao tuổi theo loại dị ứng mỗi ngày, bữa (FR-025a): không tên, phòng, tầng; chỉ xem.
class _PlanningScreen extends StatefulWidget {
  const _PlanningScreen({required this.api, required this.menu, required this.catalog});

  final ApiClient api;
  final Map<String, dynamic> menu;
  final _Catalog catalog;

  @override
  State<_PlanningScreen> createState() => _PlanningScreenState();
}

class _PlanningScreenState extends State<_PlanningScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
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
    final rows = _rows;
    return Scaffold(
      appBar: AppBar(title: const Text('Số suất và dị ứng')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Tuần ${_dmy(_date(widget.menu['weekStart'] as String))}. Số dự kiến, không tên, phòng, tầng.',
              style: text.bodySmall,
            ),
          ),
          if (_error != null)
            Text(_error!, style: text.bodyMedium)
          else if (rows == null)
            const Center(child: CircularProgressIndicator())
          else if (rows.isEmpty)
            Text('Chưa có số liệu cho tuần này.', style: text.bodyMedium)
          else
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_dayLabel(r['date'] as String)}, ${widget.catalog.mealName(r['mealId'])}',
                      style: text.titleSmall,
                    ),
                    Text(
                      'Người cao tuổi ${r['residentPortions']} · Người thân ${r['familyPortions']} · Nhân viên ${r['staffPortions']}',
                      style: text.bodyMedium,
                    ),
                    for (final a in ((r['allergyCounts'] as List?) ?? const []).cast<Map<String, dynamic>>())
                      Text('${a['name'] ?? 'Dị ứng khác'}: ${a['residentCount']} người', style: text.bodySmall),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
