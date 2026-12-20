import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../common/auth/session_controller.dart';
import '../common/care/daily_care_schedule_screen.dart';
import '../common/notifications/notification_api.dart';
import '../common/notifications/push_coordinator.dart';
import '../common/theme/app_theme.dart';
import '../common/widgets/header_app_bar.dart';
import '../common/widgets/status_pill.dart';
import '../staff/account/staff_account_screen.dart';
import '../staff/nutrition/shared_menu_screen.dart';
import '../staff/shift_home/shift_home_screen.dart';
import '../staff/staff_dashboard_style.dart';
import '../staff/staff_navigation.dart' show StaffTab;
import 'admissions/change_requests_home.dart';
import 'admissions/contract_screen.dart';
import 'admissions/ending_request_screen.dart';
import 'belongings/family_belongings_screen.dart';
import 'feedback/feedback_screen.dart';
import 'medication/prn_guidance_screen.dart';
import 'notifications/family_inbox_screen.dart';
import 'portal/family_activities_screen.dart';
import 'portal/family_selection.dart';
import 'portal/family_tabs.dart';
import 'portal/portal_screen.dart' show HealthScreen, familyHealthLock, familyStatusLabels;
import 'profile/family_profile_screen.dart';
import 'right_change_requests/right_change_requests_screen.dart';

/// Gốc phần người thân, cùng bố cục với app nhân viên (Figma "Trang chủ nhân viên · Điều hướng ba tab"): đầu màn tối có
/// tên người dùng, ba tab Trang chủ · Thông báo · Tài khoản. Trang chủ là lưới ô lối vào tính theo người cao tuổi đang chọn;
/// người thân của nhiều người cao tuổi chọn người ở đầu Trang chủ. Lối vào thiếu quyền vẫn hiện và nói rõ lý do khi mở.
class FamilyRoot extends StatefulWidget {
  const FamilyRoot({super.key, required this.session, this.push});

  final SessionController session;
  final PushCoordinator? push;

  @override
  State<FamilyRoot> createState() => _FamilyRootState();
}

class _FamilyRootState extends State<FamilyRoot> {
  StaffTab _tab = StaffTab.home;
  bool _hasUnread = false;
  Timer? _unreadTimer;
  late final FamilySelection _selection = FamilySelection(widget.session.api)..addListener(_changed);

  @override
  void initState() {
    super.initState();
    widget.push?.addListener(_onPush);
    // Bấm thông báo mở app từ trạng thái tắt: thông báo có trước khi màn này nghe, nên xét ngay lúc dựng.
    if (widget.push?.hasOpened ?? false) _tab = StaffTab.inbox;
    _selection.load();
    _loadUnread();
    // Không phải lúc nào cũng có thông báo đẩy (bản web), nên hỏi lại định kỳ
    _unreadTimer = Timer.periodic(const Duration(seconds: 15), (_) => _loadUnread());
  }

  @override
  void dispose() {
    _unreadTimer?.cancel();
    widget.push?.removeListener(_onPush);
    _selection.dispose();
    super.dispose();
  }

  /// Chấm đỏ ở tab Thông báo khi còn thông báo chưa xem; lỗi mạng thì giữ trạng thái cũ.
  Future<void> _loadUnread() async {
    try {
      final page = await NotificationApi(widget.session.api).page(filter: const NotificationFilter(unread: true));
      if (mounted) setState(() => _hasUnread = page.unreadCount > 0);
    } catch (_) {}
  }

  Future<Map<String, dynamic>?>? _general;

  void _changed() {
    if (!mounted) return;
    final current = _selection.current;
    setState(() {
      _general = current == null || _selection.error != null
          ? null
          : widget.session.api.get('/family-portal/residents/${current.id}/general').onError<Exception>((_, _) => null);
    });
  }

  /// Chạm vào thông báo đẩy khi đang ở tab khác thì mở hộp thông báo.
  void _onPush() {
    _loadUnread();
    if (_tab != StaffTab.inbox && widget.push!.hasOpened) setState(() => _tab = StaffTab.inbox);
  }

  String get _name {
    final fullName = widget.session.user?.fullName?.trim() ?? '';
    return fullName.isNotEmpty ? fullName : widget.session.username ?? 'Người thân';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tones = theme.extension<Tones>()!;
    final extraTextHeight = (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0.0, double.infinity).toDouble();
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 16,
        toolbarHeight: 70 + extraTextHeight * 2,
        backgroundColor: tones.header,
        foregroundColor: tones.headerInkStrong,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _tab == StaffTab.home
              ? StaffIdentity(name: _name, role: 'Người thân', inHeader: true)
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _tab.label,
                    style: theme.textTheme.headlineMedium?.copyWith(fontSize: 28, color: tones.headerInkStrong),
                  ),
                ),
        ),
      ),
      body: KeyedSubtree(
        key: ValueKey(_tab),
        child: switch (_tab) {
          StaffTab.home => _home(context),
          StaffTab.inbox => FamilyInboxScreen(api: widget.session.api, push: widget.push, resident: _selection.current),
          StaffTab.account => StaffAccountScreen(session: widget.session, name: _name, role: 'Người thân'),
        },
      ),
      bottomNavigationBar: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(23)),
        child: NavigationBarTheme(
          data: theme.navigationBarTheme.copyWith(
            labelTextStyle: WidgetStatePropertyAll(theme.textTheme.labelMedium?.copyWith(color: tones.headerInkStrong)),
            backgroundColor: tones.header,
            indicatorColor: scheme.brightness == Brightness.light ? scheme.primary : scheme.secondaryContainer,
          ),
          child: NavigationBar(
            height: 68,
            selectedIndex: _tab.index,
            onDestinationSelected: (index) {
              setState(() => _tab = StaffTab.values[index]);
              _loadUnread();
            },
            destinations: [
              for (final tab in StaffTab.values)
                NavigationDestination(
                  icon: tab == StaffTab.inbox
                      ? Badge(
                          isLabelVisible: _hasUnread,
                          backgroundColor: scheme.error,
                          smallSize: 10,
                          child: StaffDashboardIcon(tab.icon, color: tones.headerInk),
                        )
                      : StaffDashboardIcon(tab.icon, color: tones.headerInk),
                  label: tab.label,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _home(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final residents = _selection.residents;
    if (_selection.error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(_selection.error!, style: text.bodyMedium),
      );
    }
    if (residents == null) return const Center(child: CircularProgressIndicator());
    final current = _selection.current;
    if (current == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Chưa có người cao tuổi nào có quan hệ Hiệu lực với tài khoản này.', style: text.bodyMedium),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: RefreshIndicator(
          onRefresh: _selection.load,
          child: ListView(
            key: const PageStorageKey('family-home'),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (residents.length > 1) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final r in residents)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(r.fullName),
                            selected: r.id == current.id,
                            onSelected: (_) => _selection.select(r.id),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              _ResidentCard(resident: current, general: _general!),
              ..._sections(context, current),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, FamilyResident resident) {
    final api = widget.session.api;
    final secondary = Theme.of(context).colorScheme.secondary;
    ShortcutCard tile(
      String title,
      Widget icon,
      StaffShortcutTone tone,
      Widget Function() body, {
      String? subtitle,
      bool standalone = false,
    }) {
      Future<void> open() async {
        if (standalone) {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => body()));
        } else {
          await _open(title, body);
        }
      }

      return ShortcutCard(
        shortcut: StaffShortcut(title, icon, tone, open, subtitle: subtitle),
        subtitle: subtitle,
        onTap: open,
      );
    }

    final follow = [
      tile(
        'Hôm nay',
        const Icon(LucideIcons.heartHandshake),
        StaffShortcutTone.blue,
        () => Scaffold(
          appBar: AppBar(title: const Text('Lịch chăm sóc hằng ngày')),
          body: DailyCareScheduleScreen(
            api: api,
            path: '/family-portal/residents/${resident.id}/daily-care-schedule',
            residentName: resident.fullName,
          ),
        ),
        subtitle: 'Lịch chăm sóc',
        standalone: true,
      ),
      tile(
        'Bữa ăn hôm nay',
        const Icon(LucideIcons.utensils),
        StaffShortcutTone.green,
        () => SharedMenuScreen.family(api: api, residentId: resident.id),
        standalone: true,
      ),
      tile(
        'Sự cố',
        const Icon(LucideIcons.triangleAlert),
        StaffShortcutTone.gold,
        () => FamilyIncidentsTab(api: api, resident: resident),
        subtitle: 'Đang diễn ra, thống kê',
      ),
      tile(
        'Lịch thăm',
        StaffDashboardIcon('calendar', color: secondary),
        StaffShortcutTone.violet,
        () => FamilyVisitsTab(api: api, resident: resident),
        subtitle: 'Đăng ký thăm',
      ),
      tile(
        'Chi phí',
        const Icon(LucideIcons.wallet),
        StaffShortcutTone.green,
        () => FamilyCostsTab(api: api, resident: resident),
        subtitle: 'Số dư, bảng chi phí',
      ),
      tile(
        'Hoạt động',
        const Icon(LucideIcons.calendarDays),
        StaffShortcutTone.violet,
        () => FamilyActivitiesScreen(api: api, residentId: resident.id, representative: resident.representative),
        subtitle: 'Lịch sinh hoạt',
        standalone: true,
      ),
      tile(
        'Sức khỏe',
        const Icon(LucideIcons.heartPulse),
        StaffShortcutTone.paleBlue,
        () => resident.can('VIEW_HEALTH')
            ? HealthScreen(api: api, residentId: resident.id, residentName: resident.fullName)
            : const Padding(padding: EdgeInsets.all(16), child: Text(familyHealthLock)),
        standalone: resident.can('VIEW_HEALTH'),
      ),
      if (resident.belongings)
        tile(
          'Đồ gửi',
          const Icon(LucideIcons.package),
          StaffShortcutTone.gold,
          () => FamilyBelongingsScreen(api: api, residentId: resident.id),
        ),
    ];
    final representative = [
      tile(
        'Yêu cầu chờ xác nhận',
        const Icon(LucideIcons.clipboardCheck),
        StaffShortcutTone.paleBlue,
        () => RightChangeRequestsScreen(api: api),
      ),
      // BF-08: dịch vụ không đổi qua cổng (Q-492) nên không gọi là "thay đổi dịch vụ"
      tile(
        'Điều chỉnh hợp đồng',
        const Icon(LucideIcons.arrowLeftRight),
        StaffShortcutTone.paleViolet,
        () => ChangeRequestsHome(api: api, residentId: resident.id),
        subtitle: 'Gửi đề nghị, theo dõi',
      ),
      tile('Hợp đồng', const Icon(LucideIcons.fileText), StaffShortcutTone.paleGreen, () => ContractScreen(api: api)),
      // 006 Q-512: xác nhận hoặc báo sai hướng dẫn dùng thuốc khi cần viện đã ghi theo lời gia đình
      tile(
        'Thuốc dùng khi cần',
        const Icon(LucideIcons.pill),
        StaffShortcutTone.paleBlue,
        () => PrnGuidanceScreen(api: api, residentId: resident.id),
        subtitle: 'Xác nhận hướng dẫn',
      ),
      tile(
        'Kết thúc lưu trú',
        const Icon(LucideIcons.doorOpen),
        StaffShortcutTone.paleGold,
        () => EndingRequestScreen(api: api, residentId: resident.id),
        subtitle: 'Gửi yêu cầu, theo dõi',
      ),
    ];
    final tools = [
      tile('Phản hồi', const Icon(LucideIcons.messageSquare), StaffShortcutTone.sky, () => FeedbackScreen(api: api)),
      tile(
        'Hồ sơ',
        StaffDashboardIcon('people', color: secondary),
        StaffShortcutTone.indigo,
        () => FamilyProfileScreen(api: api),
        subtitle: 'Người thân, người cao tuổi',
      ),
    ];
    return [
      const SizedBox(height: 16),
      ShortcutSection(title: 'Theo dõi người thân', tiles: follow),
      if (resident.representative) ...[
        const SizedBox(height: 24),
        ShortcutSection(title: 'Việc của người đại diện', tiles: representative),
      ],
      const SizedBox(height: 24),
      ShortcutSection(title: 'Tiện ích', tiles: tools),
    ];
  }

  Future<void> _open(String title, Widget Function() body) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: headerAppBar(context, title: title),
        body: body(),
      ),
    ),
  );
}

/// Thẻ người cao tuổi đang chọn ở đầu Trang chủ.
class _ResidentCard extends StatelessWidget {
  const _ResidentCard({required this.resident, required this.general});

  final Future<Map<String, dynamic>?> general;

  final FamilyResident resident;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return staffDashboardCard(
      context,
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(resident.fullName, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    FutureBuilder(
                      key: ValueKey(resident.id),
                      future: general,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const LinearProgressIndicator();
                        }
                        final status = familyStatusLabels[snapshot.data?['status']];
                        final location = snapshot.data?['location'] as String?;
                        return Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (status != null)
                              StatusPill(label: status.$1, tone: status.$2)
                            else
                              Text('Chưa có thông tin lưu trú', style: theme.textTheme.labelSmall),
                            if (location != null && location.isNotEmpty)
                              Text(
                                location,
                                style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              if (resident.representative) ...[
                const SizedBox(width: 8),
                DecoratedBox(
                  decoration: ShapeDecoration(color: scheme.secondaryContainer, shape: const StadiumBorder()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Text(
                      'Người đại diện',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      radius: 14,
    );
  }
}
