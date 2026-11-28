import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/choose_portal_screen.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';

import '../../support/fake_backend.dart';

// Q-462 (chủ dự án chốt 2026-11-29; api-002 PUT /me/portal): tài khoản vừa là nhân viên vừa là người thân chọn cổng
// "Nhân viên của viện" hoặc "Người thân" sau mỗi lần đăng nhập, đổi được trong phiên; quyền theo cổng đang chọn.

const _both = ['STAFF', 'FAMILY_MEMBER'];

Map<String, dynamic> _me({required String type, String? portal, List<String> roles = const []}) => {
  ...user(type, roles: roles),
  'portals': _both,
  'portal': portal,
};

Future<SessionController> _started(FakeBackend backend) async {
  final store = MemoryStore();
  await store.write(SessionController.tokenKey, 'session-1');
  final s = session(backend, store, FakeBiometric());
  await s.start();
  return s;
}

void main() {
  test('Q462_haiCongChuaChon_phaiChonCong', () async {
    final backend = FakeBackend()..on('GET', '/me', 200, _me(type: 'STAFF'));
    final s = await _started(backend);

    expect(s.status, SessionStatus.choosePortal);
    expect(s.user!.hasBothPortals, isTrue);
  });

  test('Q462_motCong_vaoThang', () async {
    final backend = FakeBackend()
      ..on('GET', '/me', 200, {
        ...user('STAFF'),
        'portals': ['STAFF'],
        'portal': 'STAFF',
      });
    final s = await _started(backend);

    expect(s.status, SessionStatus.signedIn);
    expect(s.user!.hasBothPortals, isFalse);
  });

  test('Q462_chonNguoiThan_goiPutMePortal_vaoCongNguoiThan', () async {
    final backend = FakeBackend()
      ..on('GET', '/me', 200, _me(type: 'STAFF'))
      ..on('PUT', '/me/portal', 200, _me(type: 'FAMILY_MEMBER', portal: 'FAMILY_MEMBER', roles: ['AC-10']));
    final s = await _started(backend);

    await s.choosePortal(AccountType.familyMember);

    expect(jsonDecode(backend.calls('PUT', '/me/portal').single.body), {'portal': 'FAMILY_MEMBER'});
    expect(s.status, SessionStatus.signedIn);
    expect(s.user!.type, AccountType.familyMember);
    expect(s.user!.roles, {'AC-10'});
  });

  test('Q462_doiCongTrongPhien_hienLaiManChon', () async {
    final backend = FakeBackend()..on('GET', '/me', 200, _me(type: 'STAFF', portal: 'STAFF', roles: ['AC-04']));
    final s = await _started(backend);
    expect(s.status, SessionStatus.signedIn);

    s.switchPortal();

    expect(s.status, SessionStatus.choosePortal);
  });

  testWidgets('Q462_manChonCong_haiNut_chonNhanVien', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/me', 200, _me(type: 'FAMILY_MEMBER', portal: 'FAMILY_MEMBER', roles: ['AC-10']))
      ..on('PUT', '/me/portal', 200, _me(type: 'STAFF', portal: 'STAFF', roles: ['AC-04']));
    final s = await tester.runAsync(() => _started(backend));
    s!.switchPortal();

    await tester.pumpWidget(MaterialApp(home: ChoosePortalScreen(session: s)));

    expect(find.text('Người thân'), findsOneWidget);
    expect(find.text('Đang dùng'), findsOneWidget);
    await tester.tap(find.text('Nhân viên của viện'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(s.status, SessionStatus.signedIn);
    expect(s.user!.type, AccountType.staff);
  });
}
