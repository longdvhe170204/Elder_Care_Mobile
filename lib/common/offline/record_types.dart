/// Nhãn loại bản ghi ghi khi mất mạng (`OfflineHandler.recordType` của từng module), cùng chữ với web
/// (`features/pending-review`). Loại chưa có nhãn thì hiện mã loại; module thêm nhãn khi cài bản ghi ngoại tuyến.
const _labels = {
  'M07.KET_QUA_LIEU': 'Kết quả liều thuốc',
  'M07.DOSE_RESULT': 'Kết quả liều thuốc',
  'M07.PRN_ADMINISTRATION': 'Lần dùng thuốc khi cần',
  'M08.SERVING_CONFIRMATION': 'Xác nhận phục vụ suất ăn',
  'M04.CARE_TASK_RESULT': 'Kết quả công việc chăm sóc',
  'M04.AD_HOC_RECORDING': 'Ghi nhận phát sinh',
  'M06.BAN_GHI_CHI_SO': 'Chỉ số sinh tồn',
};

String recordTypeLabel(String code) => _labels[code] ?? code;
