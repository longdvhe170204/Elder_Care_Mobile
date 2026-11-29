import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/problem_message.dart';
import '../widgets/page_body.dart';
import 'session_controller.dart';

/// Chọn cổng (Q-462, chủ dự án chốt 2026-11-29; api-002 `PUT /me/portal`): tài khoản vừa là nhân viên vừa là người thân
/// chọn dùng app với tư cách nhân viên của viện hay người thân sau mỗi lần đăng nhập, và mở lại để đổi cổng trong phiên.
/// Quyền theo cổng đang chọn; các vai trò nhân viên vẫn hợp quyền, không chọn ở đây. Bố cục như màn Đổi mật khẩu.
class ChoosePortalScreen extends StatefulWidget {
  const ChoosePortalScreen({super.key, required this.session});

  final SessionController session;

  @override
  State<ChoosePortalScreen> createState() => _ChoosePortalScreenState();
}

class _ChoosePortalScreenState extends State<ChoosePortalScreen> {
  AccountType? _busy;
  String? _error;

  Future<void> _choose(AccountType portal) async {
    if (_busy != null) return;
    setState(() {
      _busy = portal;
      _error = null;
    });
    try {
      await widget.session.choosePortal(portal);
    } on ApiProblem catch (p) {
      if (mounted) setState(() => _error = backendMessage(p));
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final current = widget.session.user?.portal;
    return Scaffold(
      body: PageBody(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ListView(
              children: [
                Text('Bạn dùng ứng dụng với tư cách', style: text.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Tài khoản của bạn vừa là nhân viên của viện vừa là người thân. Đổi lại được ở mục Tài khoản.',
                  style: text.bodyLarge,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: text.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 16),
                _PortalButton(
                  title: 'Nhân viên của viện',
                  hint: 'Ca trực, chăm sóc, công việc theo vai trò của bạn',
                  icon: Icons.badge_outlined,
                  current: current == AccountType.staff,
                  onPressed: _busy == null ? () => _choose(AccountType.staff) : null,
                ),
                const SizedBox(height: 12),
                _PortalButton(
                  title: 'Người thân',
                  hint: 'Thông tin, lịch thăm, chi phí của người nhà bạn',
                  icon: Icons.family_restroom,
                  current: current == AccountType.familyMember,
                  onPressed: _busy == null ? () => _choose(AccountType.familyMember) : null,
                ),
                if (current != null) ...[
                  const SizedBox(height: 16),
                  TextButton(onPressed: widget.session.keepPortal, child: const Text('Quay lại')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PortalButton extends StatelessWidget {
  const _PortalButton({
    required this.title,
    required this.hint,
    required this.icon,
    required this.current,
    required this.onPressed,
  });

  final String title;
  final String hint;
  final IconData icon;
  final bool current;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title),
                Text(current ? 'Đang dùng' : hint, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
    final style = ButtonStyle(minimumSize: const WidgetStatePropertyAll(Size.fromHeight(56)));
    return current
        ? FilledButton(onPressed: onPressed, style: style, child: content)
        : OutlinedButton(onPressed: onPressed, style: style, child: content);
  }
}
