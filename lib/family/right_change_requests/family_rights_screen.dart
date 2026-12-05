import 'dart:math';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/theme/app_theme.dart';

const familyRightLabels = {
  'VIEW_HEALTH': 'Xem sức khỏe',
  'VIEW_COSTS': 'Xem chi phí',
  'RECEIVE_URGENT': 'Nhận thông báo khẩn',
  'REGISTER_VISITS': 'Đăng ký thăm',
  'PICKUP_ALLOWED': 'Được phép đón',
  'REQUEST_SERVICES': 'Được yêu cầu thay đổi dịch vụ',
};

const _relationshipLabels = {
  'SPOUSE': 'Vợ/chồng',
  'CHILD': 'Con',
  'GRANDCHILD': 'Cháu',
  'SIBLING': 'Anh chị em',
  'OTHER': 'Khác',
};

/// Quyền bật mà chưa có tác dụng: chỉ quyền xem sức khỏe, khi bản đồng ý chia sẻ dữ liệu chưa gồm người thân (FR-011).
const notEffectiveReason = 'Đang bật nhưng chưa có tác dụng vì bản đồng ý chia sẻ dữ liệu của người cao tuổi chưa gồm '
    'người này. Liên hệ viện để cập nhật bản đồng ý.';

/// Quyền đổi được bằng yêu cầu (FR-013): quyền yêu cầu thay đổi dịch vụ tự theo vai trò người đại diện (FR-010).
const _requestableRights = ['VIEW_HEALTH', 'VIEW_COSTS', 'RECEIVE_URGENT', 'REGISTER_VISITS', 'PICKUP_ALLOWED'];

/// Chọn một ảnh bằng chứng (máy ảnh hoặc thư viện), trả (nội dung, tên tệp); `null` khi bỏ. Test truyền bản giả.
typedef EvidencePicker = Future<(List<int>, String)?> Function(bool camera);

Future<(List<int>, String)?> deviceEvidencePhoto(bool camera) async {
  final file = await ImagePicker().pickImage(
    source: camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1920,
    imageQuality: 85,
  );
  if (file == null) return null;
  return (await file.readAsBytes(), file.name);
}

/// Gia đình và quyền trên app người thân (test luồng BF-12 2026-12-05; 012 FR-013, FR-014, FR-050;
/// `GET /family-portal/residents/{id}/family-members`): người đại diện thấy mọi người thân Hiệu lực, người thân khác chỉ
/// thấy chính mình; mỗi quyền ghi Có, Không, hoặc lý do chưa có tác dụng. Đề nghị thay đổi lập yêu cầu
/// (`POST /right-change-requests`): người đại diện bật, tắt quyền, thêm người được phép đón mới, đổi dấu được tự về, đặt
/// hoặc thôi người đại diện (kèm ảnh bằng chứng, FR-005); người thân khác chỉ tắt quyền của chính mình (FR-014). Backend
/// kiểm lại mọi điều kiện. Chỉ trực tuyến.
class FamilyRightsScreen extends StatefulWidget {
  const FamilyRightsScreen({
    super.key,
    required this.api,
    required this.residentId,
    required this.residentName,
    required this.representative,
    this.pickEvidence = deviceEvidencePhoto,
  });

  final ApiClient api;
  final int residentId;
  final String residentName;
  final bool representative;
  final EvidencePicker pickEvidence;

  @override
  State<FamilyRightsScreen> createState() => _FamilyRightsScreenState();
}

class _FamilyRightsScreenState extends State<FamilyRightsScreen> {
  List<Map<String, dynamic>>? _members;
  Object? _loadError;
  bool _requesting = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = (await widget.api.getList(
        '/family-portal/residents/${widget.residentId}/family-members',
      )).cast<Map<String, dynamic>>();
      if (mounted) {
        setState(() {
          _members = rows;
          _loadError = null;
        });
      }
    } on Exception catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    if (_loadError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(backendMessage(_loadError!), style: text.bodyMedium),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Tải lại')),
          ],
        ),
      );
    }
    final members = _members;
    if (members == null) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Người thân của ${widget.residentName}', style: text.titleLarge),
        const SizedBox(height: 4),
        Text(
          widget.representative
              ? 'Bạn là người đại diện: thấy quyền của mọi người thân và đề nghị thay đổi được.'
              : 'Bạn thấy quyền của chính mình. Muốn thêm quyền thì liên hệ người đại diện hoặc viện.',
          style: text.bodySmall,
        ),
        const SizedBox(height: 16),
        for (final m in members) ...[_MemberCard(member: m), const SizedBox(height: 8)],
        if (_notice != null) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(_notice!, style: text.bodyMedium)),
        ],
        const SizedBox(height: 8),
        if (_requesting)
          _RequestForm(
            api: widget.api,
            residentId: widget.residentId,
            representative: widget.representative,
            members: members,
            pickEvidence: widget.pickEvidence,
            onCancel: () => setState(() => _requesting = false),
            onDone: () {
              setState(() {
                _requesting = false;
                _notice = widget.representative
                    ? 'Đã gửi đề nghị. Yêu cầu có hiệu lực khi một người đại diện khác hoặc viện xác nhận.'
                    : 'Đã gửi đề nghị. Yêu cầu có hiệu lực khi người đại diện xác nhận.';
              });
              _load();
            },
          )
        else
          FilledButton(
            onPressed: () => setState(() {
              _requesting = true;
              _notice = null;
            }),
            child: const Text('Đề nghị thay đổi quyền'),
          ),
      ],
    );
  }
}

String _rightValue(Map<String, dynamic> member, String right) {
  final state = (member['rights'] as Map?)?[right] as Map?;
  if (state?['enabled'] != true) return 'Không';
  return state?['effective'] == false ? notEffectiveReason : 'Có';
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.member});

  final Map<String, dynamic> member;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = theme.extension<Tones>()!;
    final roles = [
      _relationshipLabels[member['relationship']] ?? '${member['relationship']}',
      if (member['representative'] == true) 'Người đại diện',
      if (member['primaryContact'] == true) 'Người liên hệ chính',
    ].join(', ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              member['self'] == true ? '${member['fullName']} (bạn)' : '${member['fullName']}',
              style: theme.textTheme.titleSmall,
            ),
            Text(roles, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            for (final MapEntry(key: right, value: label) in familyRightLabels.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: Text(label, style: theme.textTheme.bodyMedium)),
                    Expanded(
                      flex: 3,
                      child: Text(
                        _rightValue(member, right),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: _rightValue(member, right) == notEffectiveReason ? tones.attentionInk : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Loại đề nghị (api-012 CreateRightChangeRequest.type; người đón mới đi kèm RIGHT bật PICKUP_ALLOWED).
enum _Kind { right, picker, selfReturn, setRepresentative, removeRepresentative }

const _kindLabels = {
  _Kind.right: 'Bật, tắt quyền',
  _Kind.picker: 'Thêm người được phép đón mới',
  _Kind.selfReturn: 'Dấu được tự về',
  _Kind.setRepresentative: 'Đặt thêm người đại diện',
  _Kind.removeRepresentative: 'Thôi người đại diện',
};

class _RequestForm extends StatefulWidget {
  const _RequestForm({
    required this.api,
    required this.residentId,
    required this.representative,
    required this.members,
    required this.pickEvidence,
    required this.onCancel,
    required this.onDone,
  });

  final ApiClient api;
  final int residentId;
  final bool representative;
  final List<Map<String, dynamic>> members;
  final EvidencePicker pickEvidence;
  final VoidCallback onCancel;
  final VoidCallback onDone;

  @override
  State<_RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<_RequestForm> {
  final _reason = TextEditingController();
  final _pickerName = TextEditingController();
  final _pickerPhone = TextEditingController();
  final _pickerRelationship = TextEditingController();
  final _pickerDocNumber = TextEditingController();
  final String _key = _uuid();
  _Kind? _kind;
  int? _relationshipId;
  String? _right;
  bool? _newValue;
  String _pickerDocType = 'CCCD';
  (List<int>, String)? _evidence;
  bool _submitted = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.representative) {
      // Người thân không phải người đại diện chỉ tắt quyền của chính mình (FR-014)
      _kind = _Kind.right;
      _newValue = false;
      _relationshipId = widget.members.where((m) => m['self'] == true).firstOrNull?['relationshipId'] as int?;
    }
  }

  @override
  void dispose() {
    for (final c in [_reason, _pickerName, _pickerPhone, _pickerRelationship, _pickerDocNumber]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? get _member => widget.members.where((m) => m['relationshipId'] == _relationshipId).firstOrNull;

  bool _enabled(Map<String, dynamic>? m, String right) => ((m?['rights'] as Map?)?[right] as Map?)?['enabled'] == true;

  /// Lỗi theo ô; rỗng là đủ để gửi.
  Map<String, String> get _errors => {
    if (_kind == null) 'kind': 'Chọn loại đề nghị',
    if ((_kind == _Kind.right || _kind == _Kind.setRepresentative || _kind == _Kind.removeRepresentative) &&
        _relationshipId == null)
      'member': 'Chọn người thân',
    if (_kind == _Kind.right && _right == null) 'right': 'Chọn quyền',
    if ((_kind == _Kind.right || _kind == _Kind.selfReturn) && _newValue == null) 'value': 'Chọn bật hoặc tắt',
    if (_kind == _Kind.picker && _pickerName.text.trim().isEmpty) 'pickerName': 'Nhập họ tên',
    if (_kind == _Kind.picker && _pickerPhone.text.trim().isEmpty) 'pickerPhone': 'Nhập số điện thoại',
    if (_kind == _Kind.picker && _pickerRelationship.text.trim().isEmpty) 'pickerRelationship': 'Nhập quan hệ',
    if (_kind == _Kind.picker && _pickerDocNumber.text.trim().isEmpty) 'pickerDoc': 'Nhập số giấy tờ',
    if ((_kind == _Kind.setRepresentative || _kind == _Kind.removeRepresentative) && _evidence == null)
      'evidence': 'Chụp hoặc chọn ảnh bằng chứng',
    if (_reason.text.trim().isEmpty) 'reason': 'Nhập lý do',
  };

  String? _show(String field) => _submitted ? _errors[field] : null;

  Future<void> _pick(bool camera) async {
    final photo = await widget.pickEvidence(camera);
    if (photo != null && mounted) setState(() => _evidence = photo);
  }

  Future<void> _submit() async {
    setState(() => _submitted = true);
    if (_errors.isNotEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{'residentId': widget.residentId, 'reason': _reason.text.trim()};
      switch (_kind!) {
        case _Kind.right:
          body.addAll({'type': 'RIGHT', 'relationshipId': _relationshipId, 'right': _right, 'newValue': _newValue});
        case _Kind.picker:
          body.addAll({
            'type': 'RIGHT',
            'right': 'PICKUP_ALLOWED',
            'newValue': true,
            'newPicker': {
              'fullName': _pickerName.text.trim(),
              'phoneNumber': _pickerPhone.text.trim(),
              'relationship': _pickerRelationship.text.trim(),
              'idDocumentType': _pickerDocType,
              'idDocumentNumber': _pickerDocNumber.text.trim(),
            },
          });
        case _Kind.selfReturn:
          body.addAll({'type': 'SELF_RETURN', 'newValue': _newValue});
        case _Kind.setRepresentative || _Kind.removeRepresentative:
          final (bytes, name) = _evidence!;
          final type = name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
          final uploaded = await widget.api.uploadFile('/files', 'file', bytes, name, type);
          body.addAll({
            'type': _kind == _Kind.setRepresentative ? 'SET_REPRESENTATIVE' : 'REMOVE_REPRESENTATIVE',
            'relationshipId': _relationshipId,
            'evidenceFileId': uploaded!['fileId'],
          });
      }
      await widget.api.post('/right-change-requests', body, headers: {'Idempotency-Key': _key});
      widget.onDone();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _chips<T>(String label, List<(T, String)> options, T? value, ValueChanged<T> onPick, String? error) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (code, text) in options)
              ChoiceChip(
                label: Text(text),
                selected: value == code,
                onSelected: _busy ? null : (_) => setState(() => onPick(code)),
              ),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 4),
          Text(error, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _field(TextEditingController c, String label, String errorKey, {TextInputType? keyboard}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: c,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, errorText: _show(errorKey)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = theme.extension<Tones>()!;
    final self = widget.members.where((m) => m['self'] == true).firstOrNull;
    final member = _member;
    final rightOptions = widget.representative
        ? [for (final r in _requestableRights) (r, familyRightLabels[r]!)]
        : [
            for (final r in _requestableRights)
              if (_enabled(self, r)) (r, familyRightLabels[r]!),
          ];
    final people = switch (_kind) {
      _Kind.setRepresentative => widget.members.where((m) => m['representative'] != true),
      _Kind.removeRepresentative => widget.members.where((m) => m['representative'] == true),
      _ => widget.members,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Đề nghị thay đổi quyền', style: theme.textTheme.titleSmall),
            const SizedBox(height: 12),
            if (widget.representative) ...[
              _chips(
                'Loại đề nghị',
                [for (final k in _Kind.values) (k, _kindLabels[k]!)],
                _kind,
                (k) {
                  _kind = k;
                  _relationshipId = null;
                  _right = null;
                  _newValue = null;
                },
                _show('kind'),
              ),
              if (_kind == _Kind.right ||
                  _kind == _Kind.setRepresentative ||
                  _kind == _Kind.removeRepresentative)
                _chips(
                  'Người thân',
                  [for (final m in people) (m['relationshipId'] as int, '${m['fullName']}')],
                  _relationshipId,
                  (id) => _relationshipId = id,
                  _show('member'),
                ),
            ] else ...[
              Text('Bạn chỉ tắt được quyền của chính mình.', style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
            ],
            if (_kind == _Kind.right) ...[
              if (rightOptions.isEmpty)
                Text('Bạn chưa có quyền nào đang bật.', style: theme.textTheme.bodyMedium)
              else
                _chips('Quyền', rightOptions, _right, (r) => _right = r, _show('right')),
              if (widget.representative)
                _chips(
                  member == null || _right == null
                      ? 'Bật hay tắt'
                      : 'Bật hay tắt (hiện ${_enabled(member, _right!) ? 'đang bật' : 'đang tắt'})',
                  const [(true, 'Bật'), (false, 'Tắt')],
                  _newValue,
                  (v) => _newValue = v,
                  _show('value'),
                ),
              if (_right == 'VIEW_HEALTH' && _newValue == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Quyền xem sức khỏe chỉ có tác dụng khi bản đồng ý chia sẻ dữ liệu của người cao tuổi gồm người này.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
            if (_kind == _Kind.picker) ...[
              _field(_pickerName, 'Họ tên người đón', 'pickerName'),
              _field(_pickerPhone, 'Số điện thoại', 'pickerPhone', keyboard: TextInputType.phone),
              _field(_pickerRelationship, 'Quan hệ với người cao tuổi', 'pickerRelationship'),
              _chips(
                'Loại giấy tờ',
                const [('CCCD', 'CCCD'), ('Hộ chiếu', 'Hộ chiếu'), ('Giấy tờ khác', 'Giấy tờ khác')],
                _pickerDocType,
                (t) => _pickerDocType = t,
                null,
              ),
              _field(_pickerDocNumber, 'Số giấy tờ', 'pickerDoc', keyboard: TextInputType.number),
            ],
            if (_kind == _Kind.selfReturn)
              _chips(
                'Người cao tuổi được tự về',
                const [(true, 'Bật'), (false, 'Tắt')],
                _newValue,
                (v) => _newValue = v,
                _show('value'),
              ),
            if (_kind == _Kind.setRepresentative || _kind == _Kind.removeRepresentative) ...[
              Text(
                'Cần ảnh bằng chứng: văn bản ủy quyền, giấy tờ quan hệ hoặc hợp đồng đã ký.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(onPressed: _busy ? null : () => _pick(true), child: const Text('Chụp ảnh')),
                  OutlinedButton(onPressed: _busy ? null : () => _pick(false), child: const Text('Chọn ảnh')),
                ],
              ),
              if (_evidence != null) Text('Đã chọn: ${_evidence!.$2}', style: theme.textTheme.bodySmall),
              if (_show('evidence') != null)
                Text(_show('evidence')!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _reason,
              minLines: 2,
              maxLines: 4,
              maxLength: 2000,
              decoration: InputDecoration(labelText: 'Lý do', errorText: _show('reason')),
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: tones.attentionInk)),
              ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _submit, child: const Text('Gửi đề nghị')),
            TextButton(onPressed: _busy ? null : widget.onCancel, child: const Text('Hủy')),
          ],
        ),
      ),
    );
  }
}

/// Khóa idempotency dạng UUID v4 cho một lần gửi.
String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
