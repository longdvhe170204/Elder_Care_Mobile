import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/api_client.dart';
import '../api/problem_message.dart';
import 'auth_layout.dart';
import 'forgot_password_screen.dart';
import 'session_controller.dart';

/// Hết phiên trên app phần nhân viên (002 T047c; FR-013a, FR-041a; DESIGN.md 9.1, 9.3, 15.5; bố cục duyệt 2026-11-06), cùng
/// chữ và cách làm với `SessionGuard` của web. Đếm giờ không thao tác như backend: mỗi phản hồi của yêu cầu không kèm
/// `X-Background-Refresh` đếm lại; thời hạn lấy từ `sessionIdleTimeoutSeconds` của `GET /me`, `null` thì không báo. Còn 2
/// phút thì báo, "Tiếp tục làm việc" gửi `GET /me` để đếm lại. Hết giờ hoặc gặp 401 `SESSION_EXPIRED` thì đẩy màn đăng
/// nhập lại lên trên cùng: các màn bên dưới (kể cả màn, bảng đang mở chồng) không bị tháo nên phần đang nhập còn nguyên.
/// Hàng đợi ngoại tuyến không bị đụng tới (FR-041a). Bọc màn gốc (route đầu) để đẩy được route lên Navigator của app.
class SessionGuard extends StatefulWidget {
  const SessionGuard({super.key, required this.session, required this.child, this.now = DateTime.now});

  final SessionController session;
  final Widget child;

  /// Đồng hồ; test truyền đồng hồ giả.
  final DateTime Function() now;

  static const warnBefore = Duration(minutes: 2);

  static const usernameKey = ValueKey('expired.username');
  static const passwordKey = ValueKey('expired.password');

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

const _ended = {'SESSION_EXPIRED', 'UNAUTHORIZED'};

String _countdown(Duration left) {
  final seconds = left.isNegative ? 0 : (left.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _SessionGuardState extends State<SessionGuard> {
  final _remaining = ValueNotifier<Duration>(Duration.zero);
  late DateTime _lastActive = widget.now();
  Duration? _timeout;
  Timer? _timer;
  bool _checkingSession = false;
  Route<void>? _warning;
  Route<void>? _expired;

  ApiClient get _api => widget.session.api;

  @override
  void initState() {
    super.initState();
    _api.addResponseListener(_onResponse);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _tick();
      if (timer.tick % 30 == 0) unawaited(_checkSession());
    });
    _loadTimeout();
  }

  @override
  void dispose() {
    _api.removeResponseListener(_onResponse);
    _timer?.cancel();
    _remaining.dispose();
    super.dispose();
  }

  Future<void> _loadTimeout() async {
    try {
      final seconds = UserInfo.fromJson((await _api.get('/me'))!).sessionIdleTimeoutSeconds;
      if (!mounted || seconds == null) return;
      _timeout = Duration(seconds: seconds);
    } on Exception {
      // Mất mạng: không đếm trên máy; backend vẫn trả 401 SESSION_EXPIRED khi phiên đã hết
    }
  }

  Future<void> _checkSession() async {
    if (_expired != null || _checkingSession || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _checkingSession = true;
    try {
      await _api.requestJson('GET', '/me', headers: {'X-Background-Refresh': 'true'});
    } on Exception {
      // _onResponse xử lý 401. Mất mạng tạm thời thì thử lại ở lần sau.
    } finally {
      _checkingSession = false;
    }
  }

  void _onResponse(int status, String? errorCode, bool background) {
    if (_expired != null) return;
    if (status == 401 && _ended.contains(errorCode)) {
      _expire();
    } else if (!background && status != 401) {
      _lastActive = widget.now();
      _tick();
    }
  }

  void _tick() {
    final timeout = _timeout;
    if (timeout == null || _expired != null || !mounted) return;
    final left = _lastActive.add(timeout).difference(widget.now());
    _remaining.value = left;
    if (left <= Duration.zero) {
      _expire();
    } else if (left <= SessionGuard.warnBefore) {
      _showWarning();
    } else {
      _closeWarning();
    }
  }

  void _showWarning() {
    if (_warning != null) return;
    _warning = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: _WarningDialog(
          remaining: _remaining,
          onContinue: () => _api.get('/me').catchError((_) => null),
          onSignOut: () => widget.session.signOut(),
        ),
      ),
    );
    Navigator.of(context).push(_warning!);
  }

  void _closeWarning() {
    final route = _warning;
    if (route == null) return;
    _warning = null;
    Navigator.of(context).removeRoute(route);
  }

  void _expire() {
    if (_expired != null || !mounted) return;
    _closeWarning();
    _expired = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PopScope(
        canPop: false,
        child: _ExpiredScreen(session: widget.session, onResumed: _resumed),
      ),
    );
    Navigator.of(context).push(_expired!);
  }

  void _resumed() {
    final route = _expired;
    if (route == null || !mounted) return;
    _expired = null;
    _lastActive = widget.now();
    Navigator.of(context).removeRoute(route);
    _tick();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _WarningDialog extends StatelessWidget {
  const _WarningDialog({required this.remaining, required this.onContinue, required this.onSignOut});

  final ValueListenable<Duration> remaining;
  final VoidCallback onContinue;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Phiên đăng nhập sắp hết'),
      content: ValueListenableBuilder(
        valueListenable: remaining,
        builder: (context, left, _) => Text(
          'Bạn chưa thao tác một lúc. Phiên sẽ kết thúc sau ${_countdown(left)}; phần đang nhập vẫn còn nếu bạn đăng '
          'nhập lại.',
        ),
      ),
      actions: [
        TextButton(onPressed: onSignOut, child: const Text('Đăng xuất')),
        // Focus đầu tiên vào nút giữ phiên, không vào Đăng xuất
        FilledButton(autofocus: true, onPressed: onContinue, child: const Text('Tiếp tục làm việc')),
      ],
    );
  }
}

/// Màn che kín để người khác dùng máy không đọc được dữ liệu; nút quay lại không đóng được. Tên đăng nhập điền sẵn và
/// khóa khi đã biết, vì chỉ đúng tài khoản này được làm tiếp (DESIGN.md 9.1). Dựng trên [AuthLayout] và các ô, nút của
/// màn đăng nhập chung để hai màn cùng giao diện; không dùng lại `LoginScreen` vì màn này là route chồng lên màn đang mở
/// và gọi `resume` chứ không đăng nhập mới.
class _ExpiredScreen extends StatefulWidget {
  const _ExpiredScreen({required this.session, required this.onResumed});

  final SessionController session;
  final VoidCallback onResumed;

  @override
  State<_ExpiredScreen> createState() => _ExpiredScreenState();
}

class _ExpiredScreenState extends State<_ExpiredScreen> {
  late final _username = TextEditingController(text: widget.session.username);
  final _password = TextEditingController();
  late final bool _known = widget.session.username != null;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;
  bool _resetAvailable = false;
  bool _resetDone = false;

  @override
  void initState() {
    super.initState();
    _checkReset();
  }

  // Như màn đăng nhập chung: không gọi được máy chủ thì ẩn "Quên mật khẩu?" (FR-052a)
  Future<void> _checkReset() async {
    try {
      final body = await widget.session.api.get('/auth/password-reset/availability');
      if (mounted) setState(() => _resetAvailable = body?['available'] == true);
    } on Exception {
      return;
    }
  }

  Future<void> _forgot() async {
    final done = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => ForgotPasswordScreen(api: widget.session.api)));
    if (mounted && done == true) setState(() => _resetDone = true);
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.session.resume(_username.text.trim(), _password.text);
      widget.onResumed();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final usernameDecoration = authInputDecoration(
      context,
      hint: 'Nhập tên đăng nhập',
      icon: LucideIcons.userRound,
      // Ô khóa: nền xám và biểu tượng khóa để thấy không sửa được
      suffix: _known
          ? Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(LucideIcons.lock, size: 18, color: colors.onSurfaceVariant, semanticLabel: 'Không sửa được'),
            )
          : null,
    );
    return AuthLayout(
      children: [
        const AuthTitle('Phiên đăng nhập đã hết'),
        const SizedBox(height: 8),
        Text(
          'Phiên có thể đã hết hạn hoặc tài khoản đã đăng nhập trên thiết bị khác. '
          'Đăng nhập lại đúng tài khoản để tiếp tục phần đang nhập.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        if (_resetDone) ...[
          const AuthMessage('Đã đặt mật khẩu mới. Đăng nhập bằng mật khẩu mới.'),
          const SizedBox(height: 16),
        ],
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthField(
                label: 'Tên đăng nhập',
                child: TextField(
                  key: SessionGuard.usernameKey,
                  controller: _username,
                  readOnly: _known,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  style: authInputStyle.copyWith(color: _known ? colors.onSurfaceVariant : null),
                  decoration: _known
                      ? usernameDecoration.copyWith(filled: true, fillColor: colors.surfaceContainerHighest)
                      : usernameDecoration,
                ),
              ),
              const SizedBox(height: 16),
              AuthField(
                label: 'Mật khẩu',
                child: TextField(
                  key: SessionGuard.passwordKey,
                  controller: _password,
                  autofocus: true,
                  obscureText: !_showPassword,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _submit(),
                  style: authInputStyle,
                  decoration: authInputDecoration(
                    context,
                    hint: 'Nhập mật khẩu',
                    icon: LucideIcons.lock,
                    suffix: IconButton(
                      tooltip: _showPassword ? 'Ẩn mật khẩu' : 'Hiện mật khẩu',
                      icon: Icon(_showPassword ? LucideIcons.eyeOff : LucideIcons.eye, size: 20),
                      onPressed: () => setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_resetAvailable) AuthLink(label: 'Quên mật khẩu?', onPressed: _forgot) else const SizedBox(height: 24),
        if (_error != null) ...[AuthMessage(_error!, error: true), const SizedBox(height: 12)],
        const SizedBox(height: 10),
        AuthPrimaryButton(
          label: 'Đăng nhập lại',
          width: 244,
          busy: _busy,
          busyLabel: 'Đang đăng nhập',
          onPressed: _submit,
        ),
        const SizedBox(height: 8),
        AuthLink(label: 'Đăng xuất', alignment: Alignment.center, onPressed: () => widget.session.signOut()),
      ],
    );
  }
}
