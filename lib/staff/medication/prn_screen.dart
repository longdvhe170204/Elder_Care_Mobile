import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/format/date_time.dart';
import '../../common/theme/app_theme.dart';
import '../../common/widgets/header_app_bar.dart';
import '../../common/widgets/page_body.dart';
import '../../common/widgets/status_pill.dart';
import 'medication_labels.dart';
import 'medication_round_gateway.dart';

/// Thuốc dùng khi cần trên app nhân viên (006 T046; BR-M07-04, FR-024, FR-025; Q-504, Q-506; DESIGN.md `prn-card`),
/// cùng nội dung với màn web: danh sách đơn khi cần Hiệu lực của viện (`GET /prn-orders`), việc cần làm lên đầu (hết
/// thuốc, chờ ghi hiệu quả, chưa đủ giờ, dùng được). Bấm dòng mở khung: khoảng cách, số lần trong 24 giờ, lần gần
/// nhất; bị chặn thì khối hổ phách "sớm nhất được dùng lúc …", không có nút vượt chặn; ghi lần dùng (lý do bắt buộc,
/// chỉ số nếu có đo, Bác sĩ đồng ý nếu có), ghi hiệu quả. Chặn khoảng cách, số lần do backend tính; màn không tự tính.
/// Lệnh trực tuyến, gửi `Idempotency-Key`.
class PrnScreen extends StatefulWidget {
  const PrnScreen({super.key, required this.gateway, required this.newKey, this.clock = DateTime.now});

  final MedicationRoundGateway gateway;
  final String Function() newKey;
  final DateTime Function() clock;

  @override
  State<PrnScreen> createState() => _PrnScreenState();
}

/// Một dòng của danh sách: đơn khi cần kèm tên thuốc, họ tên; tình trạng là chữ, ưu tiên việc cần làm (như web).
class PrnRow {
  PrnRow(this.order, this.drug, this.residentName, this.allergies);

  final Map<String, dynamic> order;
  final String drug;
  final String residentName;
  final List<String>? allergies;

  int get prescriptionId => (order['prescriptionId'] as num).toInt();

  (String, StatusTone, int) get status {
    if (order['medicationAvailable'] == false) return ('Hết thuốc dùng được', StatusTone.urgent, 0);
    final awaiting = (order['awaitingEffectiveness'] as num?)?.toInt() ?? 0;
    if (awaiting > 0) return ('Chờ ghi hiệu quả ($awaiting)', StatusTone.attention, 1);
    if (order['canAdministerNow'] == false) {
      final at = order['earliestNextAllowedTime'] as String?;
      return (
        at == null ? 'Chưa đủ giờ' : 'Chưa đủ giờ, sớm nhất ${formatTime(DateTime.parse(at))}',
        StatusTone.neutral,
        2,
      );
    }
    return ('Dùng được', StatusTone.settled, 3);
  }

  String get uses {
    final used = (order['usesIn24h'] as num?)?.toInt() ?? 0;
    final max = order['maxDosesPer24h'];
    return max == null ? 'Đã dùng $used lần trong 24 giờ' : 'Đã dùng $used/$max lần trong 24 giờ';
  }

  String get lastUse {
    final at = order['lastAdministeredAt'] as String?;
    return at == null ? 'chưa có' : formatTime(DateTime.parse(at));
  }
}

/// Dị ứng đang có của hồ sơ; không được xem phần sức khỏe thì null (như vòng phát thuốc).
List<String>? allergiesOf(Map<String, dynamic>? resident) {
  if (resident == null || resident.isEmpty) return null;
  if ((resident['hiddenFields'] as List? ?? const []).contains('activeHealthItems')) return null;
  return [
    for (final item in (resident['activeHealthItems'] as List? ?? const []).whereType<Map<dynamic, dynamic>>())
      if (item['type'] == 'ALLERGY' && item['status'] != 'EXCLUDED')
        '${(item['allergen'] as Map?)?['name'] ?? item['freeText']}',
  ];
}

class _PrnScreenState extends State<PrnScreen> {
  List<PrnRow>? rows;
  String? error;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<Map<String, dynamic>?> _try(Future<Map<String, dynamic>> Function() read) async {
    try {
      return await read();
    } on Exception {
      return null;
    }
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final orders = await widget.gateway.prnOrders();
      final residentIds = {for (final o in orders) (o['residentId'] as num).toInt()};
      final medicationIds = {for (final o in orders) (o['medicationId'] as num).toInt()};
      final residents = {for (final id in residentIds) id: await _try(() => widget.gateway.resident(id))};
      final medications = {for (final id in medicationIds) id: await _try(() => widget.gateway.medication(id))};
      final next = [
        for (final o in orders)
          PrnRow(
            o,
            _drugLabel(medications[(o['medicationId'] as num).toInt()], o['medicationId']),
            (residents[(o['residentId'] as num).toInt()]?['personalInfo'] as Map?)?['fullName'] as String? ??
                'Người cao tuổi #${o['residentId']}',
            allergiesOf(residents[(o['residentId'] as num).toInt()]),
          ),
      ]..sort((a, b) => a.status.$3.compareTo(b.status.$3));
      if (mounted) setState(() => rows = next);
    } catch (e) {
      if (mounted) {
        setState(() {
          rows = null;
          error = e is ApiProblem
              ? e.detail
              : 'Không tải được thuốc khi cần. Thuốc khi cần cần kết nối mạng, kiểm tra rồi thử lại.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static String _drugLabel(Map<String, dynamic>? medication, Object? id) => medication == null
      ? 'Thuốc #$id'
      : [medication['name'], medication['concentration']].whereType<String>().join(' ');

  Future<void> open(PrnRow row) async {
    final saved = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => PrnSheet(gateway: widget.gateway, row: row, newKey: widget.newKey, clock: widget.clock),
    );
    if (!mounted) return;
    if (saved != null) setState(() => message = saved);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = rows;
    return Scaffold(
      appBar: headerAppBar(context, title: 'Thuốc khi cần'),
      body: PageBody(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            children: [
              if (busy) const LinearProgressIndicator(),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(liveRegion: true, child: Text(message!, style: theme.textTheme.bodyMedium)),
                ),
              if (error != null) ...[
                Semantics(liveRegion: true, child: Text(error!)),
                TextButton(onPressed: busy ? null : load, child: const Text('Thử lại')),
              ],
              if (list != null && list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('Không có đơn thuốc khi cần nào đang hiệu lực.'),
                ),
              if (list != null)
                for (final row in list) _rowTile(context, row),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rowTile(BuildContext context, PrnRow row) {
    final theme = Theme.of(context);
    final (label, tone, _) = row.status;
    final indication = row.order['indication'] as String?;
    return Material(
      color: theme.colorScheme.surface,
      child: InkWell(
        onTap: busy ? null : () => open(row),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(row.residentName, style: theme.textTheme.titleSmall),
                    Text(row.drug, style: theme.textTheme.bodySmall),
                    if (indication != null && indication.isNotEmpty)
                      Text('Khi: $indication', style: theme.textTheme.bodySmall),
                    Text('${row.uses} · gần nhất ${row.lastUse}', style: theme.textTheme.bodySmall),
                    if (row.order['requiresDoctorAgreement'] == true)
                      Text('Cần Bác sĩ đồng ý trước khi dùng', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: label, tone: tone),
            ],
          ),
        ),
      ),
    );
  }
}

const _agreementText = {
  'ORDER_REQUIRES': 'Đơn yêu cầu Bác sĩ đồng ý trước mỗi lần dùng.',
  'CONDITION_NOT_MET': 'Chỉ số không đạt điều kiện dùng gia đình đã ghi. Nên hỏi Bác sĩ trước khi dùng.',
  'BOTH': 'Đơn yêu cầu Bác sĩ đồng ý, và chỉ số không đạt điều kiện dùng gia đình đã ghi.',
};

/// Q-504: lần dùng cần Bác sĩ đồng ý khi đơn yêu cầu hoặc chỉ số nằm ngoài điều kiện của đơn (cảnh báo, không khóa).
/// Cùng quy tắc với web `doctorAgreementNeed` và backend `PrnMedicationService.doctorAgreementReason`.
String? doctorAgreementNeed(Map<String, dynamic> prescription, Map<String, String> measure) {
  final outside = (prescription['measurementConditions'] as List? ?? const []).whereType<Map<dynamic, dynamic>>().any((
    c,
  ) {
    final v = double.tryParse((measure[c['metric']] ?? '').trim().replaceAll(',', '.'));
    if (v == null) return false;
    final min = (c['minValue'] as num?)?.toDouble();
    final max = (c['maxValue'] as num?)?.toDouble();
    return (min != null && v < min) || (max != null && v > max);
  });
  final required = prescription['requiresDoctorAgreement'] == true;
  if (required && outside) return 'BOTH';
  if (required) return 'ORDER_REQUIRES';
  return outside ? 'CONDITION_NOT_MET' : null;
}

/// Khung của một đơn khi cần: tình trạng, các lần chờ ghi hiệu quả, và form ghi lần dùng. Trả câu báo khi đã lưu.
class PrnSheet extends StatefulWidget {
  const PrnSheet({super.key, required this.gateway, required this.row, required this.newKey, required this.clock});

  final MedicationRoundGateway gateway;
  final PrnRow row;
  final String Function() newKey;
  final DateTime Function() clock;

  @override
  State<PrnSheet> createState() => _PrnSheetState();
}

class _PrnSheetState extends State<PrnSheet> {
  Map<String, dynamic>? prescription;
  Map<String, dynamic>? history;
  List<Map<String, dynamic>> doctors = const [];
  String? loadError;
  String? problem;
  String? earliest;
  bool busy = true;
  bool recording = false;
  bool submitted = false;
  int? doctorId;
  late final String key = widget.newKey();
  final time = TextEditingController();
  final reason = TextEditingController();
  final reaction = TextEditingController();
  final measures = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    time.text = formatDateTime(widget.clock());
    _load();
  }

  @override
  void dispose() {
    for (final c in [time, reason, reaction, ...measures.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final id = widget.row.prescriptionId;
      final p = await widget.gateway.prescription(id);
      final h = await widget.gateway.prnHistory(id);
      List<Map<String, dynamic>> d;
      try {
        d = await widget.gateway.prnDoctors();
      } on Exception {
        d = const [];
      }
      for (final code in (p['requiredMeasurements'] as List? ?? const []).cast<String>()) {
        measures[code] = TextEditingController();
      }
      if (mounted) {
        setState(() {
          prescription = p;
          history = h;
          doctors = d;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => loadError = e is ApiProblem ? e.detail : 'Không tải được đơn. Thuốc khi cần cần kết nối mạng.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Map<String, dynamic>> _in24h({required bool withEffect}) {
    final now = widget.clock();
    return [
      for (final a in (history?['administrations'] as List? ?? const []).whereType<Map<String, dynamic>>())
        if ((a['effectiveness'] != null) == withEffect &&
            now.difference(DateTime.parse(a['administeredAt'] as String)) < const Duration(hours: 24) &&
            !DateTime.parse(a['administeredAt'] as String).isAfter(now))
          a,
    ];
  }

  Map<String, String> get _measureValues => {for (final e in measures.entries) e.key: e.value.text};

  Future<void> save() async {
    setState(() {
      submitted = true;
      problem = null;
      earliest = null;
    });
    final at = parseVnDateTime(time.text);
    if (at == null || at.isAfter(widget.clock()) || reason.text.trim().isEmpty) return;
    final values = <Map<String, dynamic>>[];
    for (final MapEntry(key: code, value: c) in measures.entries) {
      final text = c.text.trim();
      if (text.isEmpty) continue;
      final v = double.tryParse(text.replaceAll(',', '.'));
      if (v == null) {
        setState(() => problem = 'Chỉ số ${measurementLabels[code]?.$1 ?? code} phải là số.');
        return;
      }
      values.add({'code': code, 'value': v});
    }
    final need = doctorAgreementNeed(prescription!, _measureValues);
    setState(() => busy = true);
    try {
      await widget.gateway.recordPrn(widget.row.prescriptionId, {
        'administeredAt': vnIso(at),
        'dosage': prescription!['dosage'],
        'reason': reason.text.trim(),
        if (reaction.text.trim().isNotEmpty) 'adverseReaction': reaction.text.trim(),
        if (need != null && doctorId != null) 'agreedDoctorId': doctorId,
        if (values.isNotEmpty) 'measurements': values,
      }, key);
      if (mounted) Navigator.pop(context, 'Đã ghi lần dùng ${widget.row.drug} cho ${widget.row.residentName}.');
    } on ApiProblem catch (e) {
      final at = e.properties['earliestAllowedAt'] as String?;
      setState(() {
        problem = e.detail ?? 'Không ghi được lần dùng.';
        earliest = at == null ? null : formatTime(DateTime.parse(at));
        busy = false;
      });
    } on ApiUnreachable {
      setState(() {
        problem = 'Ghi thuốc khi cần cần kết nối mạng. Kiểm tra kết nối rồi thử lại.';
        busy = false;
      });
    }
  }

  Future<void> recordEffect(Map<String, dynamic> use) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _EffectDialog(time: formatTime(DateTime.parse(use['administeredAt'] as String))),
    );
    if (text == null || !mounted) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await widget.gateway.recordPrnEffect(
        widget.row.prescriptionId,
        (use['id'] as num).toInt(),
        text,
        widget.newKey(),
      );
      if (mounted) Navigator.pop(context, 'Đã ghi hiệu quả lần dùng ${widget.row.drug}.');
    } on ApiProblem catch (e) {
      setState(() {
        problem = e.detail ?? 'Không ghi được hiệu quả.';
        busy = false;
      });
    } on ApiUnreachable {
      setState(() {
        problem = 'Ghi hiệu quả cần kết nối mạng. Kiểm tra kết nối rồi thử lại.';
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tones = theme.extension<Tones>()!;
    final row = widget.row;
    final p = prescription;
    final h = history;
    final available = h?['medicationAvailable'] != false && row.order['medicationAvailable'] != false;
    final canNow = h?['canAdministerNow'] != false;
    final next = h?['earliestNextAllowedTime'] as String?;
    final indication = (h?['indication'] ?? row.order['indication']) as String? ?? '';
    final options = indication.split(';').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final need = p == null ? null : doctorAgreementNeed(p, _measureValues);
    final at = parseVnDateTime(time.text);
    final timeError = !submitted
        ? null
        : at == null
        ? 'Nhập theo dạng dd/MM/yyyy HH:mm.'
        : at.isAfter(widget.clock())
        ? 'Không ghi giờ sau hiện tại.'
        : null;
    final minutes = (p?['minIntervalMinutes'] as num?)?.toInt();
    return PopScope(
      canPop: !busy || loadError != null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(row.residentName, style: theme.textTheme.titleLarge),
              if (row.allergies != null && row.allergies!.isNotEmpty)
                Text(
                  'Dị ứng: ${row.allergies!.join(', ')}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: tones.attentionInk),
                ),
              const SizedBox(height: 4),
              Text(
                [
                  row.drug,
                  if (p?['dosage'] != null)
                    '${row.order['dosage'] ?? p!['dosage']} ${row.order['dosageUnit'] ?? ''}'.trim(),
                  if (p?['route'] != null) p!['route'] as String,
                ].join(', '),
                style: theme.textTheme.bodyMedium,
              ),
              if (indication.isNotEmpty) Text('Khi: $indication', style: theme.textTheme.bodySmall),
              if (busy && p == null) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
              if (loadError != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(loadError!)),
              if (p != null) ...[
                const SizedBox(height: 12),
                Text(
                  [
                    if (minutes != null) 'Cách ít nhất ${_hours(minutes)} giờ',
                    if (p['maxDosesPer24h'] != null) 'tối đa ${p['maxDosesPer24h']} lần/24 giờ',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                Text('${row.uses} · gần nhất ${row.lastUse}', style: theme.textTheme.bodySmall),
                if (!available)
                  _Band(
                    color: theme.colorScheme.errorContainer,
                    ink: theme.colorScheme.onErrorContainer,
                    text:
                        'Hết thuốc dùng được: không còn lô thuốc gia đình gửi Được sử dụng, còn hạn. Tiếp nhận thêm thuốc ở mục Thuốc gia đình gửi.',
                  ),
                if (available && !canNow)
                  _Band(
                    color: tones.attentionWash,
                    ink: tones.attentionInk,
                    text:
                        'Chưa được dùng tiếp${next == null ? '' : ': sớm nhất được dùng lúc ${formatTime(DateTime.parse(next))}'}. Không có thao tác vượt chặn; cần thì báo bác sĩ.',
                  ),
                for (final use in _in24h(withEffect: false))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Lần dùng lúc ${formatTime(DateTime.parse(use['administeredAt'] as String))} chưa ghi hiệu quả',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: busy ? null : () => recordEffect(use),
                          child: const Text('Ghi hiệu quả'),
                        ),
                      ],
                    ),
                  ),
                for (final use in _in24h(withEffect: true))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Hiệu quả lúc ${formatTime(DateTime.parse(use['administeredAt'] as String))}: ${use['effectiveness']}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        [
                          problem!,
                          if (earliest != null) 'Sớm nhất được dùng lúc $earliest. Cần thì báo bác sĩ.',
                        ].join(' '),
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
                      ),
                    ),
                  ),
                if (available && canNow && !recording) ...[
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : () => setState(() => recording = true),
                    child: const Text('Ghi lần dùng'),
                  ),
                ],
                if (recording) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: time,
                    enabled: !busy,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: 'Thời điểm dùng', errorText: timeError),
                  ),
                  if (options.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Theo hướng dẫn của gia đình:', style: theme.textTheme.bodySmall),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final o in options)
                          ActionChip(label: Text(o), onPressed: busy ? null : () => setState(() => reason.text = o)),
                      ],
                    ),
                  ],
                  TextField(
                    controller: reason,
                    enabled: !busy,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Lý do dùng (bắt buộc)',
                      errorText: submitted && reason.text.trim().isEmpty ? 'Nhập lý do dùng thuốc khi cần.' : null,
                    ),
                  ),
                  for (final MapEntry(key: code, value: c) in measures.entries)
                    TextField(
                      controller: c,
                      enabled: !busy,
                      onChanged: (_) => setState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            '${measurementLabels[code]?.$1 ?? code} trước khi dùng (${measurementLabels[code]?.$2 ?? ''})',
                        helperText: thresholdNote(code, p['measurementConditions'] as List?) ?? 'Nhập nếu có đo.',
                        helperMaxLines: 3,
                      ),
                    ),
                  if (need != null) ...[
                    _Band(color: tones.attentionWash, ink: tones.attentionInk, text: _agreementText[need]!),
                    DropdownButtonFormField<int?>(
                      initialValue: doctorId,
                      decoration: const InputDecoration(labelText: 'Bác sĩ đồng ý cho dùng (nếu có)'),
                      items: [
                        const DropdownMenuItem<int?>(child: Text('Chưa chọn')),
                        for (final d in doctors)
                          DropdownMenuItem<int?>(
                            value: (d['accountId'] as num).toInt(),
                            child: Text('${d['fullName'] ?? 'Bác sĩ #${d['accountId']}'}'),
                          ),
                      ],
                      onChanged: busy ? null : (v) => setState(() => doctorId = v),
                    ),
                    Text(
                      'Không chọn thì vẫn lưu được, hệ thống báo Bác sĩ trực xem lại. Chọn Bác sĩ thì Bác sĩ đó xác nhận lại.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  TextField(
                    controller: reaction,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Phản ứng sau dùng (nếu có)',
                      helperText: 'Có ghi phản ứng thì hệ thống tạo cảnh báo cho người phụ trách.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Đang lưu…' : 'Lưu lần dùng')),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _hours(int minutes) {
    final h = minutes / 60;
    return h == h.roundToDouble() ? h.toInt().toString() : h.toStringAsFixed(1).replaceAll('.', ',');
  }
}

class _Band extends StatelessWidget {
  const _Band({required this.color, required this.ink, required this.text});

  final Color color;
  final Color ink;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink)),
      ),
    ),
  );
}

/// Ghi hiệu quả của một lần dùng (BR-M07-04): bắt buộc nội dung, mỗi lần dùng một lần ghi.
class _EffectDialog extends StatefulWidget {
  const _EffectDialog({required this.time});

  final String time;

  @override
  State<_EffectDialog> createState() => _EffectDialogState();
}

class _EffectDialogState extends State<_EffectDialog> {
  final text = TextEditingController();
  bool submitted = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Hiệu quả lần dùng lúc ${widget.time}'),
    content: TextField(
      controller: text,
      maxLines: 3,
      decoration: InputDecoration(
        labelText: 'Hiệu quả',
        hintText: 'Ví dụ: hết đau sau 30 phút, hạ sốt',
        errorText: submitted && text.text.trim().isEmpty ? 'Nhập hiệu quả sau khi dùng thuốc.' : null,
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
      FilledButton(
        onPressed: () {
          if (text.text.trim().isEmpty) {
            setState(() => submitted = true);
            return;
          }
          Navigator.pop(context, text.text.trim());
        },
        child: const Text('Lưu hiệu quả'),
      ),
    ],
  );
}
