import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/api_client.dart';
import '../api/problem_message.dart';
import 'auth_layout.dart';

/// Tự đặt lại mật khẩu (002 T105; US3 #12 → #14; FR-052a, BR-M15-25; api-002 `/auth/password-reset/*`): nhập số điện
/// thoại đã đăng ký (sửa 2026-11-29, trước đó nhập tên đăng nhập), nhận mã 6 chữ số qua tin nhắn tới số đó. Ba bước
/// (2026-11-29, chủ dự án yêu cầu): số điện thoại → mã, máy chủ kiểm ngay (`/verify`) → mật khẩu mới (`/confirm` kiểm lại
/// mã). Máy chủ trả như nhau dù số có khớp tài khoản hay không, nên màn không nói mã đã được gửi hay chưa. Đặt xong thì
/// đóng màn, trả `true` cho màn đăng nhập.
///
/// Bố cục theo Figma "Quên mật khẩu · Mobile" (94:259) trên khung chung [AuthLayout]: tiêu đề, một ô "Số điện thoại", nút
/// "Xác nhận" 176, liên kết "Quay lại trang đăng nhập" căn phải. Bước nhập mã chưa có mẫu, dùng cùng khung và tỷ lệ.
/// Số di động 10 chữ số hoặc cố định 11 chữ số bắt đầu bằng 0; cho phép +84/84, khoảng trắng, dấu chấm, gạch, ngoặc như
/// máy chủ so (`PhoneNumbers.key`). Báo sai định dạng trước khi gọi máy chủ không lộ số nào có tài khoản.
bool isPhoneNumber(String value) {
  if (!RegExp(r'^[\d\s.()+-]+$').hasMatch(value)) return false;
  final digits = value.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^84(?=\d{9}$)'), '0');
  return RegExp(r'^0\d{9,10}$').hasMatch(digits);
}

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.api});

  static const phoneKey = ValueKey('reset.phone');
  static const codeKey = ValueKey('reset.code');
  static const newPasswordKey = ValueKey('reset.newPassword');
  static const againKey = ValueKey('reset.again');

  final ApiClient api;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();

  /// 0: số điện thoại, 1: mã, 2: mật khẩu mới.
  int _step = 0;
  bool _busy = false;
  bool _showNext = false;
  bool _showAgain = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    if (_phone.text.trim().isEmpty) {
      setState(() => _error = 'Nhập số điện thoại');
      return;
    }
    if (!isPhoneNumber(_phone.text.trim())) {
      setState(() => _error = 'Số điện thoại chưa đúng, ví dụ 0912 345 678');
      return;
    }
    await _run(() async {
      await widget.api.post('/auth/password-reset/request', {'phoneNumber': _phone.text.trim()});
      if (mounted) setState(() => _step = 1);
    });
  }

  Future<void> _verify() async {
    if (_code.text.trim().isEmpty) {
      setState(() => _error = 'Nhập mã trong tin nhắn');
      return;
    }
    await _run(() async {
      await widget.api.post('/auth/password-reset/verify', {
        'phoneNumber': _phone.text.trim(),
        'code': _code.text.trim(),
      });
      if (mounted) setState(() => _step = 2);
    });
  }

  Future<void> _confirm() async {
    if (_next.text.isEmpty) {
      setState(() => _error = 'Nhập mật khẩu mới');
      return;
    }
    if (_next.text != _again.text) {
      setState(() => _error = 'Hai lần nhập mật khẩu mới chưa giống nhau');
      return;
    }
    await _run(() async {
      await widget.api.post('/auth/password-reset/confirm', {
        'phoneNumber': _phone.text.trim(),
        'code': _code.text.trim(),
        'newPassword': _next.text,
      });
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  Widget _field(
    String label,
    Key key,
    TextEditingController controller,
    String hint,
    IconData icon, {
    bool obscure = false,
    TextInputType? keyboard,
    List<String>? autofill,
    TextInputAction? action,
    VoidCallback? onToggleObscure,
  }) => AuthField(
    label: label,
    child: TextField(
      key: key,
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboard,
      autocorrect: false,
      enableSuggestions: !obscure,
      textInputAction: action,
      autofillHints: autofill,
      style: authInputStyle,
      decoration: authInputDecoration(
        context,
        hint: hint,
        icon: icon,
        // Nút ẩn hiện mật khẩu như màn đăng nhập
        suffix: onToggleObscure == null
            ? null
            : IconButton(
                tooltip: obscure ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                icon: Icon(obscure ? LucideIcons.eye : LucideIcons.eyeOff, size: 20),
                onPressed: onToggleObscure,
              ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AuthLayout(
      children: [
        if (_step == 0) ...[
          const AuthTitle('Quên mật khẩu'),
          const SizedBox(height: 24),
          _field(
            'Số điện thoại',
            ForgotPasswordScreen.phoneKey,
            _phone,
            'Nhập số điện thoại đã đăng ký',
            LucideIcons.phone,
            keyboard: TextInputType.phone,
            autofill: const [AutofillHints.telephoneNumber],
            action: TextInputAction.done,
          ),
        ] else if (_step == 1) ...[
          const AuthTitle('Nhập mã xác nhận'),
          const SizedBox(height: 12),
          Text(
            'Nhập mã OTP đã được gửi về số điện thoại để hoàn tất đặt lại mật khẩu',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          _field(
            'Mã trong tin nhắn',
            ForgotPasswordScreen.codeKey,
            _code,
            'Nhập mã gồm 6 chữ số',
            LucideIcons.messageSquare,
            keyboard: TextInputType.number,
            autofill: const [AutofillHints.oneTimeCode],
            action: TextInputAction.done,
          ),
        ] else ...[
          const AuthTitle('Đặt mật khẩu mới'),
          const SizedBox(height: 24),
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _field(
                  'Mật khẩu mới',
                  ForgotPasswordScreen.newPasswordKey,
                  _next,
                  'Nhập mật khẩu mới',
                  LucideIcons.lock,
                  obscure: !_showNext,
                  autofill: const [AutofillHints.newPassword],
                  action: TextInputAction.next,
                  onToggleObscure: () => setState(() => _showNext = !_showNext),
                ),
                const SizedBox(height: 16),
                _field(
                  'Nhập lại mật khẩu mới',
                  ForgotPasswordScreen.againKey,
                  _again,
                  'Nhập lại mật khẩu mới',
                  LucideIcons.lock,
                  obscure: !_showAgain,
                  autofill: const [AutofillHints.newPassword],
                  action: TextInputAction.done,
                  onToggleObscure: () => setState(() => _showAgain = !_showAgain),
                ),
              ],
            ),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 12), AuthMessage(_error!, error: true)],
        const SizedBox(height: 24),
        AuthPrimaryButton(
          label: _step == 2 ? 'Đặt mật khẩu mới' : 'Xác nhận',
          width: _step == 2 ? 216 : 176,
          busy: _busy,
          busyLabel: 'Đang gửi',
          onPressed: switch (_step) {
            0 => _request,
            1 => _verify,
            _ => _confirm,
          },
        ),
        const SizedBox(height: 4),
        AuthLink(label: 'Quay lại trang đăng nhập', onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }
}
