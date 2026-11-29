import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/theme/app_theme.dart';

/// Phần dùng chung của các màn thực đơn (thiết kế lại 2026-11-29, Figma "03 · App nhân viên"): ngày theo giờ Việt Nam,
/// dải chọn ngày trong đầu màn, ảnh món.

const weekdayNames = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ nhật'];
const weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

String two(int v) => v.toString().padLeft(2, '0');

String isoDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

DateTime parseDate(String iso) {
  final d = DateTime.parse(iso);
  return DateTime.utc(d.year, d.month, d.day);
}

String dm(DateTime d) => '${two(d.day)}/${two(d.month)}';

String dmy(DateTime d) => '${dm(d)}/${d.year}';

/// "Thứ Hai, 30/11".
String dayLabel(DateTime d) => '${weekdayNames[d.weekday - 1]}, ${dm(d)}';

/// Hôm nay (và giờ hiện tại) theo giờ Việt Nam.
DateTime vietnamNow() => DateTime.now().toUtc().add(const Duration(hours: 7));

DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

DateTime mondayOf(DateTime d) => dateOnly(d).subtract(Duration(days: d.weekday - 1));

List<DateTime> weekOf(DateTime monday) => [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];

/// Thời điểm (Instant) hiện theo giờ Việt Nam: "11:35 29/11/2026".
String vnDateTime(String instant) {
  final d = DateTime.parse(instant).toUtc().add(const Duration(hours: 7));
  return '${two(d.hour)}:${two(d.minute)} ${dmy(d)}';
}

/// Dải 7 ngày trong khối đầu màn: ngày đang chọn nền trắng, chấm dưới ngày đã có món.
class DayStrip extends StatelessWidget implements PreferredSizeWidget {
  const DayStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.onSelect,
    this.hasDishes,
    this.subtitle,
    this.onPreviousWeek,
    this.onNextWeek,
    this.onThisWeek,
  });

  final List<DateTime> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final bool Function(DateTime day)? hasDishes;

  /// Dòng phụ dưới tiêu đề (phạm vi tuần, trạng thái).
  final String? subtitle;

  /// Có thì dòng phụ có nút tuần trước, tuần sau; [onThisWeek] có thì thêm nút "Tuần này" (đang xem tuần khác).
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;
  final VoidCallback? onThisWeek;

  bool get _weekNav => onPreviousWeek != null || onNextWeek != null;

  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? 76 : (_weekNav ? 124 : 104));

  @override
  Widget build(BuildContext context) {
    final tones = Theme.of(context).extension<Tones>()!;
    final text = Theme.of(context).textTheme;
    final subtitleText = subtitle == null
        ? null
        : Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: tones.headerInk),
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(_weekNav ? 4 : 16, 0, _weekNav ? 4 : 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (subtitleText != null && !_weekNav)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: subtitleText),
          if (subtitleText != null && _weekNav)
            Row(
              children: [
                IconButton(
                  tooltip: 'Tuần trước',
                  color: tones.headerInkStrong,
                  onPressed: onPreviousWeek,
                  icon: const Icon(LucideIcons.chevronLeft),
                ),
                Expanded(child: subtitleText),
                if (onThisWeek != null)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: tones.headerInkStrong),
                    onPressed: onThisWeek,
                    child: const Text('Tuần này'),
                  ),
                IconButton(
                  tooltip: 'Tuần sau',
                  color: tones.headerInkStrong,
                  onPressed: onNextWeek,
                  icon: const Icon(LucideIcons.chevronRight),
                ),
              ],
            ),
          Row(
            children: [
              if (_weekNav) const SizedBox(width: 12),
              for (final day in days)
                Expanded(
                  child: _DayChip(day: day, selected: day == selected, has: hasDishes?.call(day), onTap: onSelect),
                ),
              if (_weekNav) const SizedBox(width: 12),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({required this.day, required this.selected, required this.has, required this.onTap});

  final DateTime day;
  final bool selected;
  final bool? has;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final tones = Theme.of(context).extension<Tones>()!;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final label =
        '${dayLabel(day)}${has == null
            ? ''
            : has!
            ? ', có món'
            : ', chưa có món'}';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Material(
          color: selected ? scheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            onTap: () => onTap(day),
            child: SizedBox(
              height: 60,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekdayShort[day.weekday - 1],
                    style: text.labelMedium?.copyWith(color: selected ? scheme.onSurfaceVariant : tones.headerInkMuted),
                  ),
                  Text(
                    two(day.day),
                    style: text.titleMedium?.copyWith(color: selected ? scheme.onSurface : tones.headerInkStrong),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: has == true ? (selected ? scheme.primary : tones.brandGraphic) : Colors.transparent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ảnh món 48 px: ảnh tải qua phiên đăng nhập (`GET /files/{id}`, Q-445), chưa có ảnh thì biểu tượng.
class DishThumb extends StatefulWidget {
  const DishThumb({super.key, required this.api, this.url});

  final ApiClient api;
  final String? url;

  @override
  State<DishThumb> createState() => _DishThumbState();
}

class _DishThumbState extends State<DishThumb> {
  late final Future<Uint8List>? _bytes = widget.url == null
      ? null
      : widget.api.getBytes(widget.url!.replaceFirst('/api/v1', ''));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Center(child: Icon(LucideIcons.utensils, size: 20, color: scheme.onSurfaceVariant)),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: 48,
        height: 48,
        child: _bytes == null
            ? placeholder
            : FutureBuilder<Uint8List>(
                future: _bytes,
                builder: (context, snap) => snap.hasData
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Image.memory(snap.data!, fit: BoxFit.cover),
                      )
                    : placeholder,
              ),
      ),
    );
  }
}

/// Một món: ảnh, tên, mô tả; bên phải tùy chọn (nút bỏ, nhãn); dưới mô tả tùy chọn (nút thêm, đổi ảnh).
class DishTile extends StatelessWidget {
  const DishTile({super.key, required this.api, required this.dish, this.trailing, this.below, this.faded = false});

  final ApiClient api;
  final Map<String, dynamic> dish;
  final Widget? trailing;
  final Widget? below;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final description = dish['description'] as String?;
    return Opacity(
      opacity: faded ? 0.6 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            DishThumb(key: ValueKey(dish['imageUrl']), api: api, url: dish['imageUrl'] as String?),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${dish['name']}', style: text.bodyLarge),
                  if (description != null && description.isNotEmpty)
                    Text(description, style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ?below,
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// Khối nhắc trên nền nhạt (thông tin, chú ý), có biểu tượng và chữ.
class NoticeBlock extends StatelessWidget {
  const NoticeBlock({super.key, required this.icon, required this.children, this.attention = false});

  final IconData icon;
  final List<Widget> children;
  final bool attention;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tones = Theme.of(context).extension<Tones>()!;
    final ink = attention ? tones.attentionInk : scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: attention ? tones.attentionWash : scheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 18, color: ink)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thẻ trắng viền mảnh của màn thực đơn.
class MenuCard extends StatelessWidget {
  const MenuCard({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
