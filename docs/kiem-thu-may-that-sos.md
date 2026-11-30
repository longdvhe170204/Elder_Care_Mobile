# Bảng kiểm bằng điện thoại thật: luồng SOS

*Mục đích:* kiểm những thứ chỉ điện thoại thật làm được: GPS thật, mở màn quay số, quyền vị trí, mạng yếu. Phần còn lại (logic, quyền, thông báo) đã có test tự động và đã thử trên trình duyệt.

## Chuẩn bị

| Việc | Ghi chú |
| ---- | ------- |
| 3 điện thoại Android (hoặc iPhone) cài app | Máy **cụ**, máy **nhân viên** (điều dưỡng), máy **người nhà** |
| Backend chạy được từ điện thoại | Cùng mạng wifi, địa chỉ máy chủ trong app; hoặc máy chủ thử có địa chỉ công khai |
| Tài khoản | 1 cụ đã gắn máy; 1 điều dưỡng phụ trách tầng của cụ; **người đại diện có số điện thoại** và là **người liên hệ chính có tài khoản app** |
| Quyền vị trí | Máy cụ để ở "chỉ khi dùng app" |
| Dữ liệu | Nhờ Hành chính đặt cụ ở trạng thái **Đang lưu trú** (phần A), rồi **Tạm vắng** (phần B) |

## A. Cụ đang lưu trú bấm SOS

| # | Làm | Mong đợi | Đạt |
| - | --- | -------- | --- |
| A1 | Máy cụ: mở app, chạm nút SOS nhỏ góc phải | Màn đỏ, hộp xin quyền vị trí hiện **trước** khi chạm nút trắng | |
| A2 | Chạm nút trắng | "Đã gửi. Nhân viên đang được báo." trong chưa tới 3 giây, kể cả khi GPS chậm | |
| A3 | Máy nhân viên (đang mở app) | Trong khoảng 10 giây hiện hộp "KHẨN CẤP"; chạm "Xem ngay" mở đúng cảnh báo | |
| A4 | Máy nhân viên: xem thẻ vị trí GPS, chạm "Chỉ đường" | Bản đồ trong app hiện điểm của cụ; **nền bản đồ tải được trên mạng di động** | |
| A5 | Máy nhân viên: "Chỉ đường từ chỗ tôi" (cho phép vị trí) | Vẽ đường đi, hiện km và phút; "Mở Google Maps" mở được ứng dụng bản đồ | |
| A6 | Máy cụ: chờ quá 3 phút mà nhân viên chưa tiếp nhận | Màn vẫn "Đã gửi", **không** có nút gọi viện (cụ đang ở viện); bấm SOS lại thì nhân viên được báo lại | |
| A7 | Máy nhân viên: Tiếp nhận, Đã tới nơi | Máy cụ hiện "[tên] đang đến", rồi "đã tới" | |
| A8 | Cụ bình thường: nhân viên chạm "Báo nhầm, cụ bình thường" | Đóng ngay; bác sĩ trực nhận tin mức Nhẹ; máy cụ không báo lỗi | |

## B. Cụ tạm vắng hoặc nằm bệnh viện bấm SOS (cần người nhà có tài khoản)

| # | Làm | Mong đợi | Đạt |
| - | --- | -------- | --- |
| B1 | Máy cụ: bấm SOS (còn mạng, đã cho quyền vị trí, đứng ngoài trời) | Màn "Chưa gửi được"; nút **"Gọi người nhà: tên"** to nhất, dưới là 115, rồi "Gọi viện" | |
| B2 | Chạm "Gọi người nhà" | Mở màn quay số với **đúng số người đại diện** | |
| B3 | Máy người nhà: trong khoảng 10 giây | Thông báo khẩn "Cảnh báo Khẩn cấp"; mở có nút "Xem vị trí lúc bấm SOS" | |
| B4 | Chạm nút đó | Bản đồ hiện đúng chỗ máy cụ lúc bấm (so với chỗ thật, sai số vài chục mét ngoài trời) | |
| B5 | Máy người nhà: "Chỉ đường từ chỗ tôi" | Vẽ đường và thời gian; "Mở Google Maps" mở ứng dụng bản đồ | |
| B6 | Máy bác sĩ trực | Có tin mức Nhẹ "Người cao tuổi bấm SOS ngoài viện", không có cảnh báo cần tiếp nhận | |
| B7 | Cụ bấm SOS lại 3 lần trong 1 phút | Người nhà chỉ nhận **1** thông báo | |

## C. Tình huống xấu

| # | Làm | Mong đợi | Đạt |
| - | --- | -------- | --- |
| C1 | Máy cụ: **từ chối** quyền vị trí, rồi bấm SOS ngoài viện | Vẫn gửi; người nhà nhận thông báo **không có** nút xem vị trí, nội dung "Máy chưa gửi được vị trí" | |
| C2 | Máy cụ: tắt GPS của máy, bấm SOS ngoài viện | Như C1, không bị treo quá 4 giây | |
| C3 | Máy cụ: bật chế độ máy bay (đã mở app có mạng trước đó), bấm SOS | "Máy chưa kết nối mạng"; vẫn có nút "Gọi người nhà" và số viện, 115 (số đã lưu sẵn); chạm gọi được | |
| C4 | Máy cụ: **lần đầu cài app**, mất mạng ngay, bấm SOS | Chỉ có 115 (chưa có số lưu); ghi nhận để báo lại | |
| C5 | Người liên hệ chính **chưa có tài khoản** | Máy cụ vẫn có nút gọi người đại diện; người nhà không nhận thông báo (đúng giới hạn đã biết) | |
| C6 | Người nhà **không phải** người liên hệ chính mở đường xem vị trí | Bị từ chối (403) | |

## D. Quyền riêng tư (hỏi chủ dự án trước khi dùng thật)

- Vị trí của cụ chỉ gửi **một lần** lúc bấm SOS ngoài viện; không có theo dõi nền: kiểm tra pin và biểu tượng vị trí của máy sau khi đóng app.
- Chỉ người liên hệ chính hiện tại xem được vị trí.
- Phần này **trái Q-373** đã chốt, chờ chủ dự án duyệt (xem `specs/007-health-alert-incident/de-xuat-sos-ngoai-vien.md` ở kho backend).

## Ghi kết quả

Ghi ngày, tên máy, bản Android hoặc iOS, và mọi dòng không đạt kèm ảnh chụp màn hình, rồi gửi lại để sửa.
