import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../common/auth/session_controller.dart';
import '../common/notifications/push_coordinator.dart';
import '../common/theme/app_theme.dart';
import '../common/widgets/header_app_bar.dart';
import '../staff/account/staff_account_screen.dart';
import '../staff/shift_home/shift_home_screen.dart';
import '../staff/staff_dashboard_style.dart';
import '../staff/staff_navigation.dart' show StaffTab;
import 'admissions/change_request_screen.dart';
import 'admissions/contract_screen.dart';
import 'admissions/ending_request_screen.dart';
import 'belongings/family_belongings_screen.dart';
import 'feedback/feedback_screen.dart';
import 'notifications/family_inbox_screen.dart';
import 'portal/family_selection.dart';
import 'portal/family_tabs.dart';
import 'profile/family_profile_screen.dart';
import 'right_change_requests/family_rights_screen.dart';
import 'right_change_requests/right_change_requests_screen.dart';
import 'visits/visit_registration_screen.dart';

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
  late final FamilySelection _selection = FamilySelection(widget.session.api)..addListener(_changed);

  /// Số việc chờ người đại diện xác nhận của người đang chọn (test luồng BF-12 2026-12-05); null khi chưa biết.
  int? _pending;
  int? _pendingFor;

  @override
  void initState() {
    super.initState();
    widget.push?.addListener(_onPush);
    _selection.load();
  }

  @override
  void dispose() {
    widget.push?.removeListener(_onPush);
    _selection.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
    final current = _selection.current;
    if (current != null && current.representative && current.id != _pendingFor) _loadPending(current.id);
  }

  /// Yêu cầu thay đổi quyền và ngoại lệ đón Chờ xác nhận của người cao tuổi đang chọn; lỗi thì không ghi số.
  Future<void> _loadPending(int residentId) async {
    _pendingFor = residentId;
    try {
      final api = widget.session.api;
      final lists = await Future.wait([
        api.getList('/right-change-requests?status=PENDING_CONFIRMATION'),
        api.getList('/pickup-exceptions?status=PENDING_CONFIRMATION'),
      ]);
      final count = lists.expand((l) => l).where((r) => (r as Map)['residentId'] == residentId).length;
      if (mounted && _pendingFor == residentId) setState(() => _pending = count);
    } on Exception {
      if (mounted && _pendingFor == residentId) setState(() => _pending = null);
    }
  }

  /// Chạm vào thông báo đẩy khi đang ở tab khác thì mở hộp thông báo.
  void _onPush() {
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
          StaffTab.inbox => FamilyInboxScreen(api: widget.session.api, push: widget.push),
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
            onDestinationSelected: (index) => setState(() => _tab = StaffTab.values[index]),
            destinations: [
              for (final tab in StaffTab.values)
                NavigationDestination(
                  icon: StaffDashboardIcon(tab.icon, color: tones.headerInk),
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
              _ResidentCard(resident: current),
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
    ShortcutCard tile(String title, Widget icon, StaffShortcutTone tone, Widget Function() body, {String? subtitle}) =>
        ShortcutCard(
          shortcut: StaffShortcut(title, icon, tone, () => _open(title, body), subtitle: subtitle),
          subtitle: subtitle,
          onTap: () => _open(title, body),
        );
    final follow = [
      tile(
        'Hôm nay',
        const Icon(LucideIcons.heartHandshake),
        StaffShortcutTone.blue,
        () => FamilyTodayTab(api: api, resident: resident),
        subtitle: 'Lịch, bữa ăn, sức khỏe',
      ),
      tile(
        'Lịch thăm',
        StaffDashboardIcon('calendar', color: secondary),
        StaffShortcutTone.violet,
        // Có quyền thì mở thẳng màn đăng ký (đã có lượt thăm của bạn, nút hủy); thiếu quyền thì màn nói rõ lý do
        () => resident.can('REGISTER_VISITS')
            ? VisitRegistrationScreen(api: api, residentId: resident.id, residentName: resident.fullName)
            : FamilyVisitsTab(api: api, resident: resident),
        subtitle: 'Đăng ký, xem lượt thăm',
      ),
      tile(
        'Chi phí',
        const Icon(LucideIcons.wallet),
        StaffShortcutTone.green,
        () => FamilyCostsTab(api: api, resident: resident),
        subtitle: 'Số dư, bảng chi phí',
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
        subtitle: switch (_pending) {
          null => 'Đổi quyền, ngoại lệ đón cần bạn duyệt',
          0 => 'Không có việc chờ',
          final n => '$n việc chờ bạn xác nhận',
        },
      ),
      tile(
        'Yêu cầu thay đổi dịch vụ',
        const Icon(LucideIcons.arrowLeftRight),
        StaffShortcutTone.paleViolet,
        () => ChangeRequestScreen(api: api, residentId: resident.id),
      ),
      tile('Hợp đồng', const Icon(LucideIcons.fileText), StaffShortcutTone.paleGreen, () => ContractScreen(api: api)),
      tile(
        'Kết thúc lưu trú',
        const Icon(LucideIcons.doorOpen),
        StaffShortcutTone.paleGold,
        () => EndingRequestScreen(api: api, residentId: resident.id),
        subtitle: 'Gửi yêu cầu, theo dõi',
      ),
    ];
    final tools = [
      tile(
        'Phản hồi',
        const Icon(LucideIcons.messageSquare),
        StaffShortcutTone.sky,
        () => FeedbackScreen(api: api, residentId: resident.id),
      ),
      tile(
        'Gia đình và quyền',
        const Icon(LucideIcons.users),
        StaffShortcutTone.green,
        () => FamilyRightsScreen(
          api: api,
          residentId: resident.id,
          residentName: resident.fullName,
          representative: resident.representative,
        ),
        subtitle: resident.representative ? 'Quyền của người thân, đề nghị thay đổi' : 'Quyền của bạn',
      ),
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

  Future<void> _open(String title, Widget Function() body) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: headerAppBar(context, title: title),
          body: body(),
        ),
      ),
    );
    // Quay về Trang chủ thì đếm lại việc chờ (vừa xác nhận, từ chối)
    final current = _selection.current;
    if (mounted && current != null && current.representative) await _loadPending(current.id);
  }
}

/// Thẻ người cao tuổi đang chọn ở đầu Trang chủ.
class _ResidentCard extends StatelessWidget {
  const _ResidentCard({required this.resident});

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
                    Text(
                      'Người cao tuổi bạn đang theo dõi',
                      style: theme.textTheme.labelMedium?.copyWith(fontSize: 13, color: scheme.onSurfaceVariant),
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
