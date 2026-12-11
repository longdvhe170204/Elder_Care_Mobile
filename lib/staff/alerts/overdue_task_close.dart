import 'package:flutter/material.dart';

/// Đóng cảnh báo "việc quá hạn" kèm xử lý luôn việc đó (BF-06), như bản web: để việc đó sau, ghi hoàn thành muộn, hoặc
/// ghi không thực hiện. Quyền ghi việc do máy chủ quyết (`allowedCommands` của việc); app chỉ hiện lựa chọn khi được phép.
enum TaskChoice { keep, done, skip }

class OverdueTaskOptions {
  OverdueTaskOptions({required Map<String, dynamic> task, required List<Map<String, dynamic>> reasons})
    : title = (task['content'] as String?)?.trim().isNotEmpty == true
          ? (task['content'] as String).trim()
          : (task['taskType'] as String? ?? 'Công việc'),
      reasons = reasons.where((r) => r['status'] == 'ACTIVE').toList(),
      _commands = ((task['allowedCommands'] as List?) ?? const []).cast<String>(),
      _resultType = task['resultType'] as String?;

  final String title;
  final List<Map<String, dynamic>> reasons;
  final List<String> _commands;
  final String? _resultType;

  /// Chỉ việc "đã thực hiện" mới ghi nhanh được; việc đo, ăn uống... cần nhập kết quả riêng ở Checklist ca.
  bool get canRecordHere => _commands.contains('record') && _resultType == 'PERFORMED';

  bool get canSkipHere => _commands.contains('notPerform') && reasons.isNotEmpty;

  bool get needsRecordElsewhere => _commands.contains('record') && !canRecordHere;

  /// Có gì để chọn ngoài "để việc đó sau" thì mới hỏi.
  bool get hasChoice => canRecordHere || canSkipHere || needsRecordElsewhere;
}

Map<String, dynamic> recordBody(String text) {
  final note = text.trim();
  return {'note': note, 'reason': note};
}

Map<String, dynamic> notPerformBody(int reasonTypeId, String text) {
  final note = text.trim();
  return {'reasonTypeId': reasonTypeId, if (note.isNotEmpty) 'note': note};
}

/// Lỗi khi bấm lưu, null là hợp lệ.
String? choiceError({required TaskChoice choice, required int? reasonTypeId, required String text}) {
  if (text.trim().isEmpty) return 'Nhập kết quả xử lý';
  if (choice == TaskChoice.skip && reasonTypeId == null) return 'Chọn loại lý do không thực hiện';
  return null;
}

typedef OverdueCloseResult = ({TaskChoice choice, int? reasonTypeId, String text});

class OverdueTaskCloseSheet extends StatefulWidget {
  const OverdueTaskCloseSheet({super.key, required this.options, this.onOpenTask});

  final OverdueTaskOptions options;

  /// Mở việc ở Checklist ca (việc cần nhập kết quả riêng).
  final VoidCallback? onOpenTask;

  @override
  State<OverdueTaskCloseSheet> createState() => _OverdueTaskCloseSheetState();
}

class _OverdueTaskCloseSheetState extends State<OverdueTaskCloseSheet> {
  final _text = TextEditingController();
  TaskChoice _choice = TaskChoice.keep;
  int? _reasonId;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final error = choiceError(choice: _choice, reasonTypeId: _reasonId, text: _text.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop<OverdueCloseResult>((choice: _choice, reasonTypeId: _reasonId, text: _text.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Đóng cảnh báo', style: text.titleLarge),
          const SizedBox(height: 8),
          Text('Việc đang quá hạn: ${options.title}', style: text.bodyLarge),
          const SizedBox(height: 8),
          RadioGroup<TaskChoice>(
            groupValue: _choice,
            onChanged: (v) => setState(() {
              _choice = v ?? TaskChoice.keep;
              _error = null;
            }),
            child: Column(
              children: [
                const RadioListTile<TaskChoice>(
                  contentPadding: EdgeInsets.zero,
                  value: TaskChoice.keep,
                  title: Text('Để việc đó sau'),
                ),
                if (options.canRecordHere)
                  const RadioListTile<TaskChoice>(
                    contentPadding: EdgeInsets.zero,
                    value: TaskChoice.done,
                    title: Text('Việc đã làm xong: ghi hoàn thành muộn'),
                  ),
                if (options.canSkipHere)
                  const RadioListTile<TaskChoice>(
                    contentPadding: EdgeInsets.zero,
                    value: TaskChoice.skip,
                    title: Text('Việc không làm được: ghi không thực hiện'),
                  ),
              ],
            ),
          ),
          if (options.needsRecordElsewhere)
            Row(
              children: [
                const Expanded(child: Text('Việc này cần nhập kết quả riêng (ví dụ lượng nước).')),
                if (widget.onOpenTask != null)
                  TextButton(onPressed: widget.onOpenTask, child: const Text('Ghi kết quả')),
              ],
            ),
          if (_choice == TaskChoice.skip)
            RadioGroup<int>(
              groupValue: _reasonId,
              onChanged: (v) => setState(() {
                _reasonId = v;
                _error = null;
              }),
              child: Column(
                children: [
                  for (final r in options.reasons)
                    RadioListTile<int>(
                      contentPadding: const EdgeInsets.only(left: 24),
                      value: (r['id'] as num).toInt(),
                      title: Text('${r['name']}'),
                    ),
                ],
              ),
            ),
          TextField(
            controller: _text,
            maxLength: 190,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(labelText: 'Kết quả xử lý', errorText: _error),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: FilledButton(onPressed: _submit, child: const Text('Lưu và đóng cảnh báo')),
          ),
        ],
      ),
    );
  }
}
