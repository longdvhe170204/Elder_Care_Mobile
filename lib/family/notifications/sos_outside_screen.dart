import 'package:flutter/material.dart';

import '../../common/api/api_client.dart';
import '../../common/api/problem_message.dart';
import '../../common/format/date_time.dart';
import '../../common/maps/place_map_screen.dart';
import '../../common/widgets/page_body.dart';

/// Mở từ thông báo "Người thân bấm nút SOS" (nguồn `M05.SOS_OUTSIDE`, mã là mã lần bấm): cụ tạm vắng hoặc nằm bệnh viện
/// bấm SOS, nhân viên viện không tới được nên người liên hệ chính tự gọi, tự tới. Có vị trí thì hiện bản đồ trong app và
/// đường đi; máy của cụ không gửi được vị trí thì chỉ báo giờ bấm.
class SosOutsideScreen extends StatefulWidget {
  const SosOutsideScreen({super.key, required this.api, required this.pressId, this.routes});

  final ApiClient api;
  final int pressId;
  final RouteService? routes;

  @override
  State<SosOutsideScreen> createState() => _SosOutsideScreenState();
}

class _SosOutsideScreenState extends State<SosOutsideScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.api.get('/family-portal/sos-outside/${widget.pressId}');
      if (mounted) setState(() => _data = data);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = backendMessage(e));
    }
  }

  String _where(String? status) => status == 'HOSPITALIZED' ? 'đang ở bệnh viện' : 'đang không ở viện';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null && data['latitude'] != null && data['longitude'] != null) {
      final accuracy = (data['accuracyMeters'] as num?)?.toDouble();
      final measured = data['measuredAt'] as String?;
      return PlaceMapScreen(
        latitude: (data['latitude'] as num).toDouble(),
        longitude: (data['longitude'] as num).toDouble(),
        accuracyMeters: accuracy,
        title: 'Vị trí lúc bấm SOS',
        routes: widget.routes,
        caption:
            'Bấm SOS lúc ${formatDateTime(DateTime.parse(data['pressedAt'] as String))}, ${_where(data['residentStatus'] as String?)}.'
            '${measured == null ? '' : ' Vị trí đo lúc ${formatDateTime(DateTime.parse(measured))}'}'
            '${accuracy == null ? '' : ', sai số ${accuracy.round()} m'}.',
      );
    }
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Người thân bấm SOS')),
      body: PageBody(
        child: _error != null
            ? Text(_error!)
            : data == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bấm SOS lúc ${formatDateTime(DateTime.parse(data['pressedAt'] as String))}, '
                    '${_where(data['residentStatus'] as String?)}.',
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Máy của người thân chưa gửi được vị trí. Hãy gọi ngay cho người thân, hoặc gọi 115 nếu cần.',
                    style: text.bodyLarge,
                  ),
                ],
              ),
      ),
    );
  }
}
