import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/problem_message.dart';
import '../widgets/header_app_bar.dart';
import '../widgets/page_body.dart';
import 'session_controller.dart';

/// Đổi mật khẩu trong ứng dụng hoặc bắt buộc lần đầu (002 FR-006). [message] đổi lỗi thành câu báo theo phần app
/// (người cao tuổi dùng câu ngắn của DESIGN.md 15.6).
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({
    super.key,
    required this.session,
    this.message = backendMessage,
    this.requiredAtLogin = true,
  });

  final SessionController session;
  final String Function(Object error) message;
  final bool requiredAtLogin;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _busy = false;
  bool _showCurrent = false;
  bool _showNext = false;
  bool _showAgain = false;
  String? _error;
  String? _newPasswordError;
  String? _againError;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  /// Nút con mắt để xem mật khẩu đã nhập.
  Widget _eye(bool shown, VoidCallback toggle) => IconButton(
    tooltip: shown ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
    icon: Icon(shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
    onPressed: toggle,
  );

  Future<void> _save() async {
    if (_busy) return;
    if (_current.text.isEmpty) {
      setState(() => _error = 'Nhập mật khẩu hiện tại.');
      return;
    }
    if (_next.text.isEmpty) {
      setState(() {
        _error = null;
        _newPasswordError = 'Nhập mật khẩu mới.';
      });
      return;
    }
    if (_next.text == _current.text) {
      setState(() {
        _error = null;
        _newPasswordError = 'Mật khẩu mới phải khác mật khẩu hiện tại.';
      });
      return;
    }
    if (_again.text != _next.text) {
      setState(() {
        _error = null;
        _newPasswordError = null;
        _againError = 'Hai lần nhập mật khẩu mới chưa giống nhau.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _newPasswordError = null;
      _againError = null;
    });
    try {
      await widget.session.changePassword(_current.text, _next.text);
      if (mounted && !widget.requiredAtLogin) Navigator.of(context).pop(true);
    } on ApiProblem catch (p) {
      // 422 báo tại ô (DESIGN.md 15.3)
      if (mounted) {
        setState(() => p.status == 422 ? _newPasswordError = widget.message(p) : _error = widget.message(p));
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _error = widget.message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: widget.requiredAtLogin ? null : headerAppBar(context, title: 'Đổi mật khẩu'),
      body: PageBody(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ListView(
              children: [
                Text('Đặt mật khẩu mới', style: text.headlineMedium),
                const SizedBox(height: 8),
                if (widget.requiredAtLogin)
                  Text('Lần đầu vào ứng dụng cần đặt mật khẩu của riêng mình.', style: text.bodyLarge),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: text.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 16),
                // Cho trình quản lý mật khẩu điền, lưu mật khẩu mới (DESIGN.md 15.5; WCAG 3.3.8)
                AutofillGroup(
                  child: Column(
                    children: [
                      TextField(
                        controller: _current,
                        decoration: InputDecoration(
                          labelText: widget.requiredAtLogin ? 'Mật khẩu nhân viên đưa' : 'Mật khẩu hiện tại',
                          suffixIcon: _eye(_showCurrent, () => setState(() => _showCurrent = !_showCurrent)),
                        ),
                        obscureText: !_showCurrent,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _next,
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu mới',
                          errorText: _newPasswordError,
                          errorMaxLines: 6,
                          suffixIcon: _eye(_showNext, () => setState(() => _showNext = !_showNext)),
                        ),
                        obscureText: !_showNext,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _again,
                        decoration: InputDecoration(
                          labelText: 'Nhập lại mật khẩu mới',
                          errorText: _againError,
                          errorMaxLines: 3,
                          suffixIcon: _eye(_showAgain, () => setState(() => _showAgain = !_showAgain)),
                        ),
                        obscureText: !_showAgain,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _save(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu mật khẩu mới')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
