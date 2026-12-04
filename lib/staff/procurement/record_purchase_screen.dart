import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/care/daily_care_schedule_screen.dart' show isoDate, todayInVietnam;
import '../../common/format/date_time.dart';
import '../../common/widgets/page_body.dart';
import '../../family/balance/family_balance_screen.dart' show money;
import '../belongings/intake_screen.dart' show newIdempotencyKey;
import '../belongings/photo_picker.dart';

const _typeLabels = {
  'INGREDIENT': 'Nguyên liệu',
  'ASSET': 'Tài sản',
  'SERVICE': 'Dịch vụ sửa chữa, bảo trì',
  'OTHER': 'Khác',
  'MEDICATION': 'Thuốc (loại đã bỏ)',
};

/// Phần vượt số được duyệt và phần trăm (một chữ số thập phân), `null` khi không vượt. Cùng cách tính với web `excessOf`.
({int over, double? percent})? excessOf(int? actual, int? approved) {
  if (actual == null || approved == null || actual <= approved) return null;
  final over = actual - approved;
  return (over: over, percent: approved > 0 ? (over * 1000 / approved).round() / 10 : null);
}

String _percent(double value) => value == value.roundToDouble() ? '${value.round()}' : '$value'.replaceAll('.', ',');

/// Ghi đã mua trên app nhân viên (019 BF-18 bước 5, đề xuất U7 2026-12-04): người mua ở chợ chụp hóa đơn rồi ghi ngay,
/// không phải chờ về máy tính. Mở từ Việc của tôi (bước `RECORD_PURCHASE`). Cùng trường và chữ với khung Ghi đã mua của
/// web: số tiền thực tế, ngày mua (không sau hôm nay), nhà cung cấp, ảnh chứng từ (bắt buộc), tự ứng tiền túi (chỉ khi Kế
/// toán chưa ghi đưa tiền, Q-470), lý do vượt khi số thực tế lớn hơn số được duyệt (mức cho phép do backend quyết, Q-468).
class RecordPurchaseScreen extends StatefulWidget {
  const RecordPurchaseScreen({
    super.key,
    required this.api,
    required this.requestId,
    required this.pickPhoto,
    this.pickFromGallery,
    this.today,
  });

  final ApiClient api;
  final int requestId;
  final PhotoPicker pickPhoto;
  final PhotoPicker? pickFromGallery;

  /// Hôm nay dạng yyyy-MM-dd (test truyền cố định); mặc định theo giờ Việt Nam.
  final String? today;

  @override
  State<RecordPurchaseScreen> createState() => _RecordPurchaseScreenState();
}

class _RecordPurchaseScreenState extends State<RecordPurchaseScreen> {
  final _actual = TextEditingController();
  final _supplier = TextEditingController();
  final _reason = TextEditingController();
  late final String _today = widget.today ?? todayInVietnam();
  late String _purchasedOn = _today;
  final List<(List<int>, String)> _photos = [];

  /// Mã tệp của ảnh đã tải ở lần gửi trước; đổi ảnh thì bỏ.
  List<int>? _uploadedIds;
  bool _selfAdvanced = false;
  Map<String, dynamic>? _request;
  Object? _loadError;
  Map<String, String> _errors = {};
  String? _failure;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _actual.dispose();
    _supplier.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final request = await widget.api.get('/procurement-requests/${widget.requestId}');
      if (mounted) setState(() => _request = request);
    } on Exception catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  int? get _actualValue {
    final digits = _actual.text.replaceAll(RegExp(r'\D'), '');
    return digits.isEmpty ? null : int.tryParse(digits);
  }

  Map<String, String> _validate() => {
    if (_actualValue == null || _actualValue! <= 0) 'actual': 'Nhập số tiền thực tế',
    if (_purchasedOn.compareTo(_today) > 0) 'date': 'Ngày mua không sau hôm nay',
    if (_supplier.text.trim().isEmpty) 'supplier': 'Nhập nhà cung cấp',
    if (_photos.isEmpty) 'receipts': 'Chụp ảnh hóa đơn hoặc phiếu bán hàng',
  };

  Future<int> _upload(List<int> bytes, String filename) async {
    final name = filename.toLowerCase();
    final type = name.endsWith('.png')
        ? 'image/png'
        : name.endsWith('.pdf')
        ? 'application/pdf'
        : 'image/jpeg';
    final result = await widget.api.uploadFile('/files', 'file', bytes, filename, type);
    return result!['fileId'] as int;
  }

  Future<void> _save() async {
    final errors = _validate();
    setState(() {
      _errors = errors;
      _failure = null;
    });
    if (errors.isNotEmpty) return;
    setState(() => _busy = true);
    try {
      // Ảnh đã tải ở lần gửi trước (bị backend chặn) thì dùng lại, không tải lần nữa
      _uploadedIds ??= [for (final p in _photos) await _upload(p.$1, p.$2)];
      final reason = _reason.text.trim();
      await widget.api.requestJson(
        'POST',
        '/procurement-requests/${widget.requestId}/record-purchased',
        headers: {'Idempotency-Key': newIdempotencyKey()},
        body: {
          'actualAmount': _actualValue,
          'purchasedOn': _purchasedOn,
          'supplier': _supplier.text.trim(),
          'receiptFileIds': _uploadedIds,
          if (reason.isNotEmpty && _excess != null) 'reason': reason,
          if (_selfAdvanced) 'selfAdvanced': true,
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text('Đã ghi đã mua yêu cầu #${widget.requestId}; chờ Kế toán đối chiếu')));
      Navigator.of(context).pop(true);
    } on Exception catch (e) {
      if (mounted) setState(() => _failure = backendMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  ({int over, double? percent})? get _excess => excessOf(_actualValue, (_request?['approvedAmount'] as num?)?.toInt());

  Future<void> _pickDate() async {
    final today = DateTime.parse(_today);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_purchasedOn),
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today,
      helpText: 'Ngày mua',
    );
    if (picked != null) setState(() => _purchasedOn = isoDate(picked));
  }

  Future<void> _addPhoto(PhotoPicker picker) async {
    final photo = await picker();
    if (photo != null) {
      setState(() {
        _photos.add(photo);
        _uploadedIds = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Ghi đã mua yêu cầu #${widget.requestId}')),
    body: PageBody(child: _body(context)),
  );

  Widget _body(BuildContext context) {
    if (_loadError != null) return Center(child: Text(backendMessage(_loadError!)));
    final request = _request;
    if (request == null) return const Center(child: CircularProgressIndicator());
    final theme = Theme.of(context);
    final error = TextStyle(color: theme.colorScheme.error);
    final allowed = ((request['allowedCommands'] as List?) ?? const []).contains('record-purchased');
    final lines = ((request['lines'] as List?) ?? const []).whereType<Map<String, dynamic>>();
    final approved = (request['approvedAmount'] as num?)?.toInt();
    final type = '${request['type']}';
    final linkable = type == 'ASSET' || type == 'SERVICE';
    final noLink = linkable && !(((request['linkedSourceTotal'] as num?) ?? 0) > 0);
    final excess = _excess;

    final summary = <Widget>[
      Text(_typeLabels[type] ?? type, style: theme.textTheme.titleMedium),
      const SizedBox(height: 4),
      for (final l in lines) Text('${l['name']} × ${l['quantity']}'),
      const SizedBox(height: 4),
      if (approved != null) Text('Số được duyệt: ${money(approved)}'),
      if (request['advance'] is Map)
        Text('Kế toán đã đưa tiền: ${money((request['advance'] as Map)['amount'] as num)}'),
      const SizedBox(height: 12),
    ];

    if (!allowed) {
      return ListView(
        children: [
          ...summary,
          const Text('Yêu cầu này không còn chờ bạn ghi đã mua (đã ghi, đã hủy hoặc bạn không phụ trách bộ phận).'),
        ],
      );
    }

    // Cuộn cả form một lần (không dựng theo phần nhìn thấy) để lỗi dưới cùng và nút Lưu luôn có
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...summary,
          if (noLink)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                border: Border.all(color: theme.colorScheme.outlineVariant),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                type == 'ASSET'
                    ? 'Chưa gắn tài sản nào. Ghi tăng tài sản mua mới trên web và chọn yêu cầu này trước khi ghi đã mua.'
                    : 'Chưa gắn kết quả bảo trì nào. Ghi kết quả bảo trì thuê ngoài trên web và chọn yêu cầu này trước khi ghi đã mua.',
              ),
            ),
          TextField(
            key: const Key('purchase-actual'),
            controller: _actual,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Số tiền thực tế (đồng)',
              helperText: _actualValue == null ? null : money(_actualValue!),
              errorText: _errors['actual'],
            ),
          ),
          if (excess != null) ...[
            const SizedBox(height: 8),
            Text(
              'Vượt số được duyệt ${money(excess.over)}'
              '${excess.percent != null ? ' (${_percent(excess.percent!)}%)' : ''}.',
            ),
            TextField(
              key: const Key('purchase-reason'),
              controller: _reason,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Lý do vượt số được duyệt',
                helperText: 'Bắt buộc khi vượt quá mức viện cho phép (mặc định 10%).',
                helperMaxLines: 2,
              ),
            ),
          ],
          const SizedBox(height: 12),
          InputDecorator(
            decoration: InputDecoration(labelText: 'Ngày mua', errorText: _errors['date']),
            child: InkWell(
              key: const Key('purchase-date'),
              onTap: _busy ? null : _pickDate,
              child: Row(
                children: [
                  Expanded(child: Text(formatDate(_purchasedOn))),
                  const Icon(LucideIcons.calendar, size: 20),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('purchase-supplier'),
            controller: _supplier,
            decoration: InputDecoration(labelText: 'Nhà cung cấp', errorText: _errors['supplier']),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _addPhoto(widget.pickPhoto),
                icon: const Icon(LucideIcons.camera),
                label: const Text('Chụp hóa đơn'),
              ),
              if (widget.pickFromGallery != null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _addPhoto(widget.pickFromGallery!),
                  icon: const Icon(LucideIcons.image),
                  label: const Text('Chọn ảnh có sẵn'),
                ),
              if (_photos.isNotEmpty)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _photos.clear();
                          _uploadedIds = null;
                        }),
                  child: const Text('Bỏ ảnh đã chọn'),
                ),
            ],
          ),
          Text(_photos.isEmpty ? 'Chưa có ảnh chứng từ' : 'Đã có ${_photos.length} ảnh chứng từ'),
          if (_errors['receipts'] != null) Text(_errors['receipts']!, style: error),
          if (request['advance'] == null && request['selfAdvanced'] != true)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _selfAdvanced,
              onChanged: _busy ? null : (v) => setState(() => _selfAdvanced = v ?? false),
              title: const Text('Tôi tự ứng tiền túi để mua; viện thanh toán lại sau khi đối chiếu'),
            ),
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(liveRegion: true, child: Text(_failure!, style: error)),
            ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu đã mua')),
        ],
      ),
    );
  }
}
