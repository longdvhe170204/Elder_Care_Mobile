import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/format/date_time.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/header_app_bar.dart';
import '../../common/widgets/page_body.dart';
import '../../common/widgets/status_pill.dart';
import '../handover/personal_handover_screen.dart';
import 'my_shifts_controller.dart';
import 'shift_absence_sheet.dart';
import 'shift_labels.dart';

/// Ca của tôi (008 T016b, FR-033, FR-054); bố cục và hai thay đổi nền được A duyệt qua xác nhận của E.
class MyShiftsScreen extends StatefulWidget {
  const MyShiftsScreen({super.key, required this.api, this.now});

  final ApiClient api;
  final DateTime? now;

  @override
  State<MyShiftsScreen> createState() => _MyShiftsScreenState();
}

class _MyShiftsScreenState extends State<MyShiftsScreen> {
  late final MyShiftsController _controller;
  late DateTime _now;
  Timer? _clock;
  bool _pastExpanded = false;
  final _dayAnchors = <String, GlobalKey>{};
  final _dayScroll = ScrollController();
  late String _selectedDay;
  bool _alignDays = true;

  @override
  void initState() {
    super.initState();
    _now = widget.now ?? DateTime.now();
    _selectedDay = _dateKey(_vietnamTime(_now));
    _controller = MyShiftsController(api: widget.api, now: widget.now);
    unawaited(_controller.load());
    if (widget.now == null) {
      _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() => _now = DateTime.now()));
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _dayScroll.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _showDetails(Map<String, dynamic> shift) async {
    final refresh = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _ShiftDetails(api: widget.api, shift: shift, names: _controller.staffNames),
    );
    if (refresh == true && mounted) await _controller.load();
  }

  Map<String, dynamic>? get _activeShift {
    for (final shift in _controller.shifts) {
      if (shift['status'] != 'IN_PROGRESS') continue;
      final start = DateTime.parse(shift['startsAt'] as String);
      final end = DateTime.parse(shift['endsAt'] as String);
      if (!_now.isBefore(start) && _now.isBefore(end)) return shift;
    }
    return null;
  }

  Future<void> _openHandover() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: headerAppBar(context, title: 'Bàn giao việc còn lại'),
        body: PersonalHandoverScreen(api: widget.api),
      ),
    ),
  );

  void _changeMonth(int offset) {
    setState(() {
      _pastExpanded = false;
      _dayAnchors.clear();
      _selectedDay = _dateKey(DateTime.utc(_controller.month.year, _controller.month.month + offset));
      _alignDays = true;
    });
    unawaited(_controller.changeMonth(offset));
  }

  void _selectDay(String day) {
    final shifts = _controller.shifts.where((shift) => _shiftDay(shift) == day);
    setState(() {
      _selectedDay = day;
      if (shifts.every((shift) => !DateTime.parse(shift['endsAt'] as String).isAfter(_now))) _pastExpanded = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _dayAnchors[day]?.currentContext;
      if (target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: 0.05,
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
          ),
        );
      }
    });
  }

  Widget _dayPicker(Map<String, List<Map<String, dynamic>>> groups) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final month = _controller.month;
      final first = DateTime.utc(month.year, month.month);
      final start = first.subtract(Duration(days: first.weekday - DateTime.monday));
      final last = DateTime.utc(month.year, month.month + 1, 0);
      final end = last.add(Duration(days: DateTime.sunday - last.weekday));
      final count = end.difference(start).inDays + 1;
      final minWidth = 48 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 2);
      final width = (constraints.maxWidth / 7).clamp(minWidth, double.infinity).toDouble();
      if (_alignDays) {
        _alignDays = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_dayScroll.hasClients) return;
          final selected = DateTime.parse('${_selectedDay}T00:00:00Z');
          final weekStart = selected.subtract(Duration(days: selected.weekday - DateTime.monday));
          final index = weekStart.difference(start).inDays;
          _dayScroll.jumpTo((index * width).clamp(0, _dayScroll.position.maxScrollExtent));
        });
      }
      return Material(
        color: theme.colorScheme.surface,
        child: SingleChildScrollView(
          controller: _dayScroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var day = 0; day < count; day++)
                Builder(
                  builder: (context) {
                    final date = start.add(Duration(days: day));
                    final key = _dateKey(date);
                    final shifts = groups[key]?.length ?? 0;
                    final selected = key == _selectedDay;
                    return Semantics(
                      key: ValueKey('select-day:$key'),
                      label: '${_shiftDate(date, fullWeekday: true)}, $shifts ca',
                      selected: selected,
                      button: shifts > 0,
                      child: ExcludeSemantics(
                        child: SizedBox(
                          width: width,
                          child: InkWell(
                            onTap: shifts == 0 ? null : () => _selectDay(key),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                children: [
                                  Text(
                                    _weekday(date),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Container(
                                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: selected ? theme.colorScheme.primary : null,
                                    ),
                                    child: Text(
                                      '${date.day}',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        color: selected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SizedBox(
                                    height: 6,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        for (var i = 0; i < shifts.clamp(0, 3); i++)
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 1),
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: theme.colorScheme.secondary,
                                              ),
                                              child: const SizedBox(width: 4, height: 4),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _shiftList(Map<String, List<Map<String, dynamic>>> groups) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Column(
      children: [
        for (final (index, entry) in groups.entries.indexed) ...[
          if (index > 0) const Divider(height: 1),
          KeyedSubtree(
            key: ValueKey('shift-day:${entry.key}'),
            child: _ShiftDay(
              key: _dayAnchors.putIfAbsent(entry.key, GlobalKey.new),
              day: DateTime.parse('${entry.key}T00:00:00Z'),
              shifts: entry.value,
              names: _controller.staffNames,
              onDetails: (shift) => unawaited(_showDetails(shift)),
            ),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final text = Theme.of(context).textTheme;
      final month = _controller.month;
      final active = _activeShift;
      final vnNow = _vietnamTime(_now);
      final currentMonth = month.year == vnNow.year && month.month == vnNow.month;
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final shift in _controller.shifts) {
        groups.putIfAbsent(_shiftDay(shift), () => []).add(shift);
      }
      // Gom trọn ngày trước khi chia nhóm: ca đã qua và ca còn lại cùng ngày luôn ở cạnh nhau.
      final upcoming = <String, List<Map<String, dynamic>>>{};
      final past = <String, List<Map<String, dynamic>>>{};
      for (final entry in groups.entries) {
        final remaining = entry.value.any((shift) => DateTime.parse(shift['endsAt'] as String).isAfter(_now));
        (remaining ? upcoming : past)[entry.key] = entry.value;
      }
      final next = _controller.shifts
          .where((shift) => shift['status'] != 'CANCELLED' && DateTime.parse(shift['startsAt'] as String).isAfter(_now))
          .firstOrNull;
      return PageBody(
        child: RefreshIndicator(
          onRefresh: _controller.load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Tháng trước',
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        onPressed: () => _changeMonth(-1),
                        icon: const Icon(LucideIcons.chevronLeft),
                      ),
                      Expanded(
                        child: Text(
                          'Tháng ${month.month}/${month.year}',
                          style: text.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tháng sau',
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        onPressed: () => _changeMonth(1),
                        icon: const Icon(LucideIcons.chevronRight),
                      ),
                    ],
                  ),
                  if (!_controller.loading && _controller.error == null && groups.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _dayPicker(groups),
                  ],
                  const SizedBox(height: 16),
                  if (_controller.loading)
                    const _MessageCard(message: 'Đang tải lịch ca…')
                  else if (_controller.error != null)
                    _MessageCard(message: backendMessage(_controller.error!), retry: _controller.load)
                  else if (_controller.shifts.isEmpty)
                    const _MessageCard(message: 'Bạn không có ca nào trong tháng này.')
                  else ...[
                    if (active != null) ...[
                      _ShiftProgress(
                        start: DateTime.parse(active['startsAt'] as String),
                        end: DateTime.parse(active['endsAt'] as String),
                        now: _now,
                        onDetails: () => unawaited(_showDetails(active)),
                        onHandover: () => unawaited(_openHandover()),
                      ),
                      const SizedBox(height: 24),
                    ] else if (next != null) ...[
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => unawaited(_showDetails(next)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Ca tiếp theo: ${_shiftDate(DateTime.parse(next['startsAt'] as String), fullWeekday: true)}, ${formatTime(DateTime.parse(next['startsAt'] as String))}',
                                    style: text.titleSmall,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const ExcludeSemantics(child: Icon(LucideIcons.chevronRight, size: 20)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                    if (!currentMonth)
                      _shiftList(groups)
                    else ...[
                      if (upcoming.isNotEmpty) ...[
                        Text('Sắp tới', style: text.titleMedium),
                        const SizedBox(height: 8),
                        _shiftList(upcoming),
                      ],
                      if (past.isNotEmpty) ...[
                        if (upcoming.isNotEmpty) const SizedBox(height: 16),
                        Semantics(
                          button: true,
                          expanded: _pastExpanded,
                          child: InkWell(
                            onTap: () => setState(() => _pastExpanded = !_pastExpanded),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Row(
                                children: [
                                  Expanded(child: Text('Đã qua', style: text.titleMedium)),
                                  ExcludeSemantics(
                                    child: Icon(
                                      _pastExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                                      size: 20,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_pastExpanded) _shiftList(past),
                      ],
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ShiftProgress extends StatelessWidget {
  const _ShiftProgress({
    required this.start,
    required this.end,
    required this.now,
    required this.onDetails,
    required this.onHandover,
  });

  final DateTime start;
  final DateTime end;
  final DateTime now;
  final VoidCallback onDetails, onHandover;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = theme.extension<Tones>()!;
    final remaining = end.difference(now);
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final timeLeft = [if (hours > 0) '$hours giờ', if (minutes > 0) '$minutes phút'].join(' ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onDetails,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(child: Icon(LucideIcons.clock, color: theme.colorScheme.secondary)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Ca đang diễn ra', style: theme.textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text(
                              '${formatTime(start)}–${formatTime(end)} · Còn ${timeLeft.isEmpty ? 'dưới 1 phút' : timeLeft}',
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const ExcludeSemantics(child: Icon(LucideIcons.chevronRight, size: 20)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  LinearProgressIndicator(
                    value: now.difference(start).inMilliseconds / end.difference(start).inMilliseconds,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    color: tones.brandGraphic,
                    semanticsLabel: 'Tiến độ ca',
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: onHandover,
              icon: const ExcludeSemantics(child: Icon(LucideIcons.arrowLeftRight, size: 20)),
              label: const Text('Bàn giao việc còn lại', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, this.retry});

  final String message;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: Text(message, style: Theme.of(context).textTheme.bodyMedium)),
          if (retry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: retry, child: const Text('Thử lại')),
          ],
        ],
      ),
    ),
  );
}

class _ShiftDay extends StatelessWidget {
  const _ShiftDay({super.key, required this.day, required this.shifts, required this.names, required this.onDetails});

  final DateTime day;
  final List<Map<String, dynamic>> shifts;
  final Map<int, String> names;
  final ValueChanged<Map<String, dynamic>> onDetails;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final date = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(formatDateTime(day).substring(0, 5), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(_weekday(day), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      );
      final rows = Column(
        children: [
          for (final (index, shift) in shifts.indexed) ...[
            if (index > 0) const Divider(height: 1, indent: 12),
            _ShiftRow(
              key: ValueKey('shift:${shift['id']}'),
              shift: shift,
              number: shifts.length > 1 ? index + 1 : null,
              names: names,
              onDetails: () => onDetails(shift),
            ),
          ],
        ],
      );
      if (stacked) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: date),
            const Divider(height: 1),
            rows,
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (constraints.maxWidth * 0.22).clamp(80, 104),
              child: Center(child: date),
            ),
            VerticalDivider(width: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
            Expanded(child: rows),
          ],
        ),
      );
    },
  );
}

class _ShiftRow extends StatelessWidget {
  const _ShiftRow({super.key, required this.shift, required this.names, required this.onDetails, this.number});

  final Map<String, dynamic> shift;
  final Map<int, String> names;
  final VoidCallback onDetails;
  final int? number;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final start = DateTime.parse(shift['startsAt'] as String);
    final end = DateTime.parse(shift['endsAt'] as String);
    final vnStart = _vietnamTime(start);
    final vnEnd = _vietnamTime(end);
    final overnight = vnStart.year != vnEnd.year || vnStart.month != vnEnd.month || vnStart.day != vnEnd.day;
    final lead = shift['leadStaffId'] as int?;
    final (label, tone) = shiftStatusLabel(shift['status'] as String);
    return InkWell(
      onTap: onDetails,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (number != null) Text('Ca $number', style: text.titleSmall),
                            StatusPill(label: label, tone: tone),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          label: '${formatTime(start)} đến ${formatTime(end)}${overnight ? ', ngày hôm sau' : ''}',
                          child: ExcludeSemantics(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(formatTime(start), style: text.bodyMedium),
                                Icon(
                                  LucideIcons.arrowRight,
                                  size: 16,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                                Text('${formatTime(end)}${overnight ? ' (+1 ngày)' : ''}', style: text.bodyMedium),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lead == null
                              ? 'Chưa có người phụ trách'
                              : 'Phụ trách: ${names[lead] ?? 'Chưa có thông tin được phép xem'}',
                          style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const ExcludeSemantics(child: Icon(LucideIcons.chevronRight, size: 20)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

DateTime _vietnamTime(DateTime value) => value.toUtc().add(const Duration(hours: 7));

String _dateKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _shiftDay(Map<String, dynamic> shift) => _dateKey(_vietnamTime(DateTime.parse(shift['startsAt'] as String)));

String _weekday(DateTime date) => date.weekday == DateTime.sunday ? 'CN' : 'T${date.weekday + 1}';

String _shiftDate(DateTime value, {bool fullWeekday = false}) {
  final day = _vietnamTime(value).weekday;
  const weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'];
  final weekday = fullWeekday ? weekdays[day - 1] : (day == DateTime.sunday ? 'CN' : 'T${day + 1}');
  return '$weekday, ${formatDateTime(value).substring(0, 5)}';
}

class _ShiftDetails extends StatelessWidget {
  const _ShiftDetails({required this.api, required this.shift, required this.names});

  final ApiClient api;
  final Map<String, dynamic> shift;
  final Map<int, String> names;

  String _name(int id) => names[id] ?? 'Chưa có thông tin được phép xem';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final lead = shift['leadStaffId'] as int?;
    final (label, tone) = shiftStatusLabel(shift['status'] as String);
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Chi tiết ca', style: text.titleLarge)),
                IconButton(
                  tooltip: 'Đóng chi tiết ca',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Từ ${formatDateTime(DateTime.parse(shift['startsAt'] as String))}', style: text.bodyMedium),
            Text('Đến ${formatDateTime(DateTime.parse(shift['endsAt'] as String))}', style: text.bodyMedium),
            const SizedBox(height: 8),
            StatusPill(label: label, tone: tone),
            const SizedBox(height: 20),
            Text('Người phụ trách ca', style: text.titleSmall),
            const SizedBox(height: 8),
            Text(lead == null ? 'Chưa có người phụ trách' : _name(lead), style: text.bodyMedium),
            const SizedBox(height: 20),
            Text('Nhân viên trong ca', style: text.titleSmall),
            for (final member in (shift['staff'] as List<dynamic>).cast<Map<String, dynamic>>()) ...[
              const SizedBox(height: 12),
              Text(_name(member['staffId'] as int), style: text.bodyMedium),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (member['onDutyDoctor'] == true) const StatusPill(label: 'Bác sĩ trực', tone: StatusTone.neutral),
                  if (member['absent'] == true) const StatusPill(label: 'Vắng ca', tone: StatusTone.attention),
                  if (member['approvedLeave'] == true)
                    const StatusPill(label: 'Nghỉ được duyệt', tone: StatusTone.neutral),
                ],
              ),
            ],
            if ((shift['allowedCommands'] as List<dynamic>? ?? []).contains('recordAbsence')) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                icon: const Icon(LucideIcons.userMinus),
                label: const Text('Ghi nhận vắng ca'),
                onPressed: () async {
                  final refresh = await showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) => ShiftAbsenceSheet(api: api, shift: shift, names: names),
                  );
                  if (refresh == true && context.mounted) Navigator.of(context).pop(true);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
