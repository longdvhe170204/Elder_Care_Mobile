# Kịch bản thuyết trình: luồng SOS của người cao tuổi

Tài liệu cho buổi bảo vệ trước hội đồng: luồng chạy thật, cách nói, chỗ mở code, câu hỏi hội đồng có thể hỏi và cách trả lời.
Mọi thứ dưới đây đã được kiểm tra trên bản chạy thật (backend Docker, app Flutter). Chỗ nào chưa làm, tài liệu nói thẳng ở mục 7.

---

## 1. Luồng của bạn có hợp lý không

Hướng của bạn: **cụ bấm SOS → điều dưỡng tiếp nhận, xử lý, chuyển viện → bác sĩ đóng báo cáo**.
Hệ thống đang chạy đúng như vậy. Ba điểm cần nói rõ để khỏi bị hỏi dồn:

| Điểm | Thực tế trong hệ thống | Cách nói |
|---|---|---|
| **Chuyển viện nằm ở sự cố, không nằm ở cảnh báo** | Cảnh báo SOS phải được *chuyển thành sự cố* (hoặc "kích hoạt khẩn cấp") rồi mới bấm "Chuyển viện" | "SOS là tín hiệu. Khi điều dưỡng thấy nặng, họ lập sự cố. Chuyển viện và đóng đều làm trên sự cố." |
| **Điều dưỡng chuyển viện** | Được phép (điều dưỡng hoặc bác sĩ). Hệ thống tự báo **quản lý viện** để ký giấy chuyển ngoài hệ thống | "Ca cấp cứu chuyển ngay, không chờ ký; quản lý ký bổ sung. Đúng tinh thần Thông tư 14/2014: ca cấp cứu người trực lãnh đạo ký." |
| **Bác sĩ đóng** | SOS và sự cố Khẩn cấp: bác sĩ đóng. Ca không có bác sĩ trực: điều dưỡng, trưởng tầng được đóng | "Người xử lý và người chốt hồ sơ khác nhau; ca đêm không kẹt." |

**SOS do cụ bấm nhầm (đã làm):** nhân viên tới thấy cụ bình thường thì bấm **"Báo nhầm, cụ bình thường"**. Điều dưỡng, trưởng tầng, bác sĩ đều đóng được dù có bác sĩ trực; bắt buộc ghi lý do, bác sĩ trực được báo, không cần duyệt. Không dùng được khi cảnh báo đã chuyển thành sự cố hoặc đã ghi cờ nguy kịch.

**Báo người nhà (đã làm):** sự cố Khẩn cấp báo người liên hệ chính ngay khi ghi nhận (BF-06 bước 8); sự cố Trung bình, Nhẹ cũng gửi tin ngắn (trừ khi nhân viên đã tick đã báo); chuyển viện gửi tin ghi nơi chuyển đến. Tin không nêu bệnh. Quá hạn báo (30 phút, 4 giờ, 24 giờ) mà chưa ghi thì nhắc điều dưỡng, trưởng tầng. Đóng sự cố chưa có tin cho người nhà.

---

## 2. Bản đồ quyền (một trang)

| Việc | Ai |
|---|---|
| Cụ bấm SOS | Cụ (token thiết bị, không cần đăng nhập mỗi lần). Chỉ khi cụ đang ở viện; bán trú phải có mặt |
| Ai nhận thông báo | Điều dưỡng phụ trách, người phụ trách ca, trưởng tầng **của tầng giường**; bác sĩ trực (không có thì mọi bác sĩ và quản lý); **nhân viên chăm sóc đang trực tầng giường** (chỉ để tới giúp) |
| Cụ báo ở tầng khác | Tầng đó được báo thêm và xem được; **tầng giường vẫn chịu trách nhiệm** |
| Gọi hỗ trợ | Mọi nhân viên có nút "Hỗ trợ khẩn cấp"; ai xem được cảnh báo đều có "Tôi đến giúp" |
| Tiếp nhận | Điều dưỡng, trưởng tầng, bác sĩ; người tầng báo thêm có quyền xử lý ở đó cũng được; quản lý viện không tiếp nhận SOS (cảnh báo Khẩn cấp không leo thang cấp 2); chỉ khi không có bác sĩ trực thì quản lý cũng được báo |
| Xử lý (bắt đầu, đổi mức, chuyển sự cố, kích hoạt khẩn cấp) | Điều dưỡng, trưởng tầng, bác sĩ. Hạ mức từ Khẩn cấp: chỉ bác sĩ. Quản lý viện không xử lý |
| Chuyển viện | Điều dưỡng, bác sĩ. Sự cố Mới hoặc Đang xử lý |
| **Đóng** | Nhẹ, Trung bình: điều dưỡng, trưởng tầng, bác sĩ. **Khẩn cấp: bác sĩ**, không có bác sĩ trực thì điều dưỡng, trưởng tầng |
| Nhân viên chăm sóc | Ghi kết quả theo dõi; chỉ đóng cảnh báo Nhẹ loại nhắc việc chăm sóc, kèm lý do |

---

## 3. Kịch bản demo (khoảng 12 phút)

### Chuẩn bị trước giờ demo (làm từ hôm trước)
1. Bật Docker Desktop, bật hai container `eldercare-gio-mysql-1` và `eldercare-gio-backend-1`.
2. Bật proxy CORS (cổng 8090) và hai bản app Chrome: cổng **5050** cho cụ, cổng **5051** cho nhân viên.
3. **Dọn cảnh báo cũ** (cảnh báo mở từ hôm trước sẽ gộp lần bấm mới và không gửi thông báo mới). Dùng một cụ mới, hoặc đóng hết cảnh báo cũ.
4. Kiểm tra có bác sĩ đang trực không (quyết định ai đóng được). Cả hai nhánh đều có kịch bản bên dưới.
5. Đăng nhập sẵn: cửa sổ 1 = cụ; cửa sổ 2 = điều dưỡng; cửa sổ 3 (cửa sổ ẩn danh khác) = bác sĩ.

### Phần A. Cụ bấm SOS (3 phút) — màn cụ, cổng 5050
| Bước | Thao tác | Lời nói | Mở code |
|---|---|---|---|
| A1 | Màn Hôm nay: chỉ nút **SOS** nhỏ ở góc phải trên | "Nút ở góc xa ngón cái, tránh bấm nhầm. Nó **không thay chuông gọi đầu giường**." | `lib/resident/today/today_screen.dart` |
| A2 | Bấm SOS, ra **màn đỏ**, một nút trắng rất to | "Một nút duy nhất, chữ to, nền đỏ. Bấm nhầm thì có nút 'Bấm nhầm, quay lại'." | `lib/resident/sos/sos_button.dart` (`_SosScreen`) |
| A3 | Bấm nút to: hiện "Đã gửi. Nhân viên đang được báo." | "SOS gửi **trước**. Việc hỏi vị trí làm sau, không chặn." | `SosService.press` |
| A4 | Màn **"Bạn đang ở tầng nào?"**: tầng của cụ nổi bật ở đầu | "Cụ chỉ chạm, không gõ chữ. Hai lần chạm là xong." | `_floorStep`, `_spotStep` |
| A5 | Chọn **tầng khác tầng giường** (ví dụ Tầng 1 Nhà A), rồi "Hành lang" | "Cụ có thể báo nhầm, nên có **Chọn lại nơi**, đổi được đến khi có người tới (tối đa 5 lần)." | `SosService.place`, `placeKey` |

### Phần B. Điều dưỡng nhận và xử lý (4 phút) — màn nhân viên, cổng 5051
| Bước | Thao tác | Lời nói | Mở code |
|---|---|---|---|
| B1 | Trong khoảng 10 giây hiện **hộp thoại KHẨN CẤP** giữa màn hình | "Chưa có Firebase nên app tự hỏi máy chủ mỗi 10 giây khi đang mở." | `lib/staff/staff_root.dart` (`_pollUrgent`) |
| B2 | Bấm **Xem ngay**: vào thẳng cảnh báo, thấy hai dòng **Giường của cụ** và **Cụ báo đang ở** | "Hai dòng này để không nhầm: giường là tầng chịu trách nhiệm, nơi cụ báo là tầng được báo thêm." | `lib/staff/alerts/alerts_screen.dart` (`_sosPlaceLines`) |
| B3 | Đăng nhập thêm điều dưỡng **tầng giường** và điều dưỡng **tầng cụ báo**: cả hai thấy cảnh báo | "Tầng giường không mất quyền khi cụ báo sang tầng khác." | `AlertExtraFloorAccess`, `V007_21` |
| B4 | Điều dưỡng bấm **Tiếp nhận**; màn cụ đổi thành "*Tên điều dưỡng* đang đến" | "Cụ biết có người đang tới." | `AlertCommandService.receive` |
| B5 | Điều dưỡng thứ hai bấm Tiếp nhận: báo "đã có người tiếp nhận" | "Hai người không nhận trùng." | `ALREADY_RECEIVED` |
| B6 | **Đã tới nơi**, rồi **Bắt đầu xử lý** | "Ai tới trước thì nhận, kể cả tầng báo thêm." | `AlertHandlingService.markArrived` |

### Phần C. Chuyển viện và đóng (4 phút) — màn web hoặc app nhân viên
| Bước | Thao tác | Lời nói | Mở code |
|---|---|---|---|
| C1 | Điều dưỡng bấm **Kích hoạt khẩn cấp / chuyển sự cố**: hiện thẻ thông tin khẩn cấp (dị ứng, thuốc, nguyện vọng) | "Từ cảnh báo thành sự cố Khẩn cấp; hệ thống hiện ngay thông tin cần thiết." | `AlertConversionService` |
| C2 | Bấm **Chuyển viện**: nhập cơ sở tiếp nhận, người đi kèm; hệ thống tạo **phiếu tóm tắt PDF** | "Điều dưỡng chuyển ngay, không chờ ký. Phiếu này không thay giấy chuyển chính thức." | `TransferOutService.transfer` |
| C3 | Chuyển sang tài khoản **quản lý viện**: thấy thông báo "Đã chuyển viện, cần ký giấy chuyển" | "Ca cấp cứu ký bổ sung. Đây là bước ghi nhận để quản lý không bỏ sót." | `TransferNotices` |
| C4 | **Điều dưỡng thử đóng sự cố**: không có nút (khi có bác sĩ trực) | "Người xử lý không tự chốt hồ sơ Khẩn cấp." | `IncidentCloseRule` |
| C5 | Tài khoản **bác sĩ** bấm **Đóng**, nhập kết quả xử lý | "Bác sĩ chốt. Đóng bắt buộc có kết quả." | `IncidentHandlingService.close` |

**Nhánh không có bác sĩ trực (ca đêm):** ở C4 điều dưỡng hoặc trưởng tầng **đóng được**. Nói: "Để không tồn đọng qua đêm; hệ thống kiểm tra bác sĩ trực ngay lúc đóng."

---

## 4. Các trường hợp khác (hội đồng hay hỏi)

### 4.1 Cảnh báo không phải sự cố
Cảnh báo là *tín hiệu cần phản ứng*, không phải mọi cảnh báo đều thành sự cố. Ví dụ: uống nước thiếu, việc chăm sóc quá hạn.
- Mức Nhẹ: người xử lý **ghi kết quả rồi đóng thẳng**, không lập sự cố. Nhân viên chăm sóc cũng đóng được loại nhắc việc Nhẹ, kèm lý do.
- Nếu nguồn đã được làm (công việc đã xong, liều thuốc đã uống): **hệ thống tự đóng**.
- Chưa ai tiếp nhận: cảnh báo **Nhẹ, Trung bình** leo thang theo cấp (cấp 1 trưởng tầng và bác sĩ trực cùng lúc, cấp 2 quản lý viện); tới cấp cao nhất vẫn chưa nhận thì nhắc lại, không thêm cấp. Cảnh báo **Khẩn cấp (gồm SOS) không leo thang theo cấp**: mọi người nhận được báo đồng thời ngay từ đầu (BF-06, Q-67; hạn tiếp nhận của Khẩn cấp là ngay lập tức).
- Cụ bấm SOS lại khi cảnh báo còn mở: **gộp** vào cảnh báo cũ và **báo lại** nhóm nhận (tối đa 1 lần mỗi phút).

### 4.2 Sự cố chuyển sang "Đang theo dõi"
Dùng khi **xử lý xong nhưng còn cần quan sát** (ví dụ sau ngã).
- **Điều kiện chuyển:** sự cố đang xử lý, có ít nhất **một diễn biến đánh giá và một diễn biến xử lý**.
- Trong lúc theo dõi vẫn ghi thêm diễn biến.
- **Xấu đi:** *Mở lại xử lý* (bắt buộc ghi lý do).
- **Ổn định:** đóng thẳng từ "Đang theo dõi" (cùng quy tắc đóng theo mức).

### 4.2b Cụ không ở viện bấm SOS (ở nhà hoặc nằm bệnh viện)
- **Cụ thấy:** màn "Chưa gửi được" với nút to nhất **"Gọi người nhà: tên"** (số của người đại diện, app lưu sẵn trong máy), rồi "Gọi cấp cứu 115", rồi "Gọi viện" ở dạng nút phụ.
- **Hệ thống làm:** không tạo cảnh báo (nhân viên không tới được). Người liên hệ chính nhận thông báo khẩn kèm nút **"Xem vị trí lúc bấm SOS"**: bản đồ trong app, vòng sai số, "Chỉ đường từ chỗ tôi". Bác sĩ trực và trưởng tầng chỉ nhận tin mức Nhẹ để biết.
- **Vị trí:** gửi **một lần lúc bấm**, không theo dõi liên tục; không có quyền hoặc không bắt được GPS thì thông báo vẫn đi, chỉ thiếu bản đồ.
- **Người nhà chưa có tài khoản:** không nhận được thông báo, nhưng cụ vẫn bấm gọi được người đại diện từ máy của mình.
- **Chờ lâu khi cụ ở viện:** không thêm nút gọi viện (nhân viên tới được); cụ bấm lại thì hệ thống báo lại.
- **Lưu ý khi nói:** phần gửi vị trí cho người nhà **trái Q-373** ("người thân không thấy vị trí"), đã ghi đề xuất ở `specs/007-health-alert-incident/de-xuat-sos-ngoai-vien.md`, chờ chủ dự án duyệt.

### 4.2c Bản đồ trong app
- Nhân viên mở GPS của cảnh báo SOS: bản đồ ngay trong app (OpenStreetMap), nút "Chỉ đường từ chỗ tôi" vẽ đường và thời gian ước tính; "Mở Google Maps" giữ làm phương án phụ để dẫn đường giọng nói.
- Nền bản đồ và đường đi hiện dùng dịch vụ công cộng dùng thử; bản chạy thật cần máy chủ bản đồ riêng hoặc gói trả phí.

### 4.3 Vòng đời tóm tắt
- **Cảnh báo:** Mới → (Leo thang, chỉ Nhẹ và Trung bình) → Đã tiếp nhận → Đang xử lý → Đã đóng, hoặc → *Chuyển sự cố*.
- **Sự cố:** Mới → Đang xử lý ⇄ Đang theo dõi → Đã đóng. *Chuyển viện* ghi vào diễn biến, sự cố vẫn mở cho tới khi bác sĩ đóng.

---

## 5. Hội đồng hỏi gì và trả lời thế nào

| # | Câu hỏi | Trả lời ngắn |
|---|---|---|
| 1 | Cụ bấm nhầm thì sao? | Màn đỏ có nút "Bấm nhầm, quay lại"; sau khi gửi vẫn chọn lại được nơi; nhân viên thấy ngay và hủy theo quy trình. |
| 2 | Cụ không nói được, không biết mình ở đâu? | SOS gửi trước, vị trí sau, không bắt buộc. Nhân viên luôn thấy giường của cụ. GPS gửi thêm nếu cụ cho phép. |
| 3 | Không ai tiếp nhận thì sao? | SOS là Khẩn cấp nên không leo thang từng cấp: điều dưỡng phụ trách, người phụ trách ca, trưởng tầng, bác sĩ trực (không có thì mọi bác sĩ và quản lý) và nhân viên chăm sóc tầng giường được báo cùng lúc. Cụ bấm lại thì báo lại mỗi phút. Leo thang theo cấp chỉ áp cho cảnh báo Nhẹ, Trung bình. |
| 4 | Hai điều dưỡng cùng nhận? | Khóa dòng cảnh báo; người sau nhận thông báo "đã có người tiếp nhận". |
| 5 | Sao điều dưỡng được chuyển viện? | Ca cấp cứu phải chuyển ngay. Có thông báo quản lý ký bổ sung, nhật ký đầy đủ, phiếu tóm tắt. Bước duyệt trước cho ca không gấp là hướng phát triển. |
| 6 | Sao bác sĩ mới đóng? | Tách người xử lý và người chốt hồ sơ; ca không có bác sĩ trực thì điều dưỡng đóng để không tồn đọng. |
| 7 | Bảo mật dữ liệu sức khỏe? | Phân quyền theo vai trò và phạm vi (tầng, người được giao). Nội dung thông báo tự ẩn theo loại thông tin nếu người nhận không có quyền. Nhật ký ghi mọi thao tác. (Hồ sơ sức khỏe là dữ liệu nhạy cảm, nên đối chiếu thêm Nghị định 13/2023 về bảo vệ dữ liệu cá nhân.) |
| 8 | Cụ không đăng nhập mỗi lần? | Mỗi máy gắn với một tài khoản bằng token thiết bị; đăng xuất thì gỡ thiết bị. |
| 9 | Mất mạng thì sao? | Màn cụ hiện số viện đã lưu và 115, không xếp hàng gửi sau. Nhân viên có hàng đợi ghi chép offline cho các thao tác khác. |
| 10 | Thông báo đẩy? | Chưa cấu hình Firebase. Hiện app nhân viên tự hỏi máy chủ mỗi 10 giây khi đang mở. Với app tắt, cần Firebase (đã có mã, thiếu khóa cấu hình). |
| 11 | GPS trong nhà? | Sai số lớn, nên chỉ để tham khảo. Cụ chọn tầng, phòng bằng nút. Hướng sau: BLE hoặc thẻ NFC như hệ thống chuyên dụng. |
| 12 | Cụ lú lẫn, không thao tác? | Nút không thay chuông gọi đầu giường; nút hỗ trợ của nhân viên và chuông vẫn là kênh chính. |
| 13 | Đã kiểm thử thế nào? | App 749 test; backend 1030 test đơn vị và 57 test tích hợp (SOS, sự cố, hợp đồng API); đã chạy kịch bản đầu cuối với 16 vai trò thật. |
| 14 | Chuẩn trợ năng? | Theo WCAG 2.2: đích chạm 72–88 px (chuẩn 24 px), chữ phóng 200% không tràn, biểu tượng luôn kèm chữ, có lối thoát ở mọi bước. Chưa thử với người cao tuổi thật. |
| 15 | Người thân có được báo không? | Cụ **đang ở viện** bấm SOS: không báo người nhà, để viện xử lý; người liên hệ chính được báo theo luồng sự cố Khẩn cấp và khi chuyển viện. Cụ **không ở viện** (ở nhà, nằm bệnh viện): người liên hệ chính được báo ngay kèm vị trí vì nhân viên không tới được (đề xuất, chờ chủ dự án duyệt). |
| 18 | Cụ ở nhà bấm SOS thì sao? | Không tạo cảnh báo. Màn cụ hiện nút gọi người đại diện, 115 và viện; người liên hệ chính nhận thông báo kèm bản đồ; bác sĩ và trưởng tầng nhận tin để biết. |
| 19 | Vị trí của cụ có bị theo dõi liên tục không? | Không. Chỉ gửi một lần lúc cụ bấm SOS khi không ở viện; trong viện gửi mỗi 30 giây chỉ tới khi có người tới nơi; không theo dõi nền. |
| 20 | Sao gọi lại 115 vẫn ghi lại một lần nữa? | Mỗi lượt gọi 115 là một mốc cấp cứu thật nên phải ghi; lần gọi lại thường do lần đầu chưa hiệu quả (máy bận, xe chưa tới), rất đáng truy vết. |
| 21 | Sao không bắt ghi kết quả mọi lượt gọi? | Lúc đang cấp cứu, mỗi thao tác thêm là chậm. Lần đầu bắt buộc "Đã gọi được / Không gọi được"; các lần gọi lại chỉ có dòng nhỏ "Kết quả?" bỏ qua được, vẫn đủ giờ gọi. |
| 22 | Bỏ qua kết quả thì báo cáo có thiếu? | Báo cáo vẫn có đủ giờ và số lượt gọi. Kết quả lần đầu luôn có; kết quả các lần sau nhân viên ghi vào Diễn biến nếu cần. |
| 23 | Có chống bấm nhầm 115 không? | Nút chỉ mở trình quay số của máy; cuộc gọi chỉ diễn ra khi người dùng bấm gọi. Ghi mốc không gọi và không tốn phí. |
| 16 | Báo nhầm cũng phải bác sĩ đóng? | Không. Có nút "Báo nhầm, cụ bình thường": điều dưỡng, trưởng tầng đóng ngay, bắt buộc ghi lý do, bác sĩ trực được báo. Ca đã thành sự cố hoặc nguy kịch thì vẫn do bác sĩ đóng. |
| 17 | Vì sao phải có "tầng báo thêm"? | Để người ở gần cụ nhất tới ngay, mà người chịu trách nhiệm (tầng giường) không mất quyền kiểm soát. |

---

## 6. Số liệu để nhắc nhanh
- App: **749** test đạt, `flutter analyze` sạch.
- Backend: **1030** test đơn vị, **57** test tích hợp liên quan SOS và sự cố, test đối chiếu hợp đồng API đạt.
- Đầu cuối: cụ thử bấm SOS, **16 vai trò** nhân viên kiểm tra ai nhận, ai mở được, ai có lệnh gì.

---

## 7. Chưa làm hoặc chưa kiểm chứng (nói thẳng, đừng giấu)
1. **Firebase** (thông báo đẩy khi app tắt): chưa cấu hình.
2. **Thử với người cao tuổi thật**: chưa. Cần thử nhóm nhỏ trước.
3. **Duyệt chuyển viện trước (hướng B)**: để sau, cần chủ dự án duyệt hợp đồng.
4. **Tin báo người nhà khi đóng sự cố** ("đã xử lý xong"): chưa làm. Người nhà không có tài khoản app thì không nhận được tin tự động, chỉ còn nhân viên gọi điện.
5. **Tài liệu nghiệp vụ BF-06 đã cập nhật ngày 01/12** (bước 6, bước 11, BR-M05-09 trong `luong-nghiep-vu.md`, `nghiep-vu.md`): sự cố Khẩn cấp do bác sĩ đóng, thêm "Báo nhầm". Chưa commit lên nhánh chung, chờ duyệt cùng nhánh.
5b. **Gửi vị trí GPS cho người nhà khi cụ không ở viện trái Q-373**: đã cài, chưa sửa Q-373, BR-M05-28, spec 009, spec 012; chờ chủ dự án duyệt (xem `specs/007-health-alert-incident/de-xuat-sos-ngoai-vien.md`).
5c. **Người liên hệ chính chưa có tài khoản app** thì không nhận thông báo và bản đồ; cụ vẫn gọi được người đại diện. Chưa có kênh SMS dự phòng.
5d. **Bản đồ và đường đi dùng dịch vụ công cộng dùng thử** (OpenStreetMap, OSRM): chưa dùng thật nhiều người được.
5e. **Chưa thử bằng điện thoại thật** (GPS thật, màn quay số): xem `docs/kiem-thu-may-that-sos.md`.
6. **Hợp đồng API đổi** (`/sos/floors`, `floorId`, `roomId`, `extra_floor_area_id`): cần chủ dự án duyệt; tài liệu `glossary.md` dòng 810 cần thêm `activeFloors`, `activeRooms`.
7. **Chưa push**: mã nằm ở nhánh cục bộ (app: `claude/flutter-elderly-screen-db21aa`; backend: `feature/gio-sinh-hoat-chung`).
8. **Giới hạn demo:** bản web Chrome dùng proxy CORS tạm; trên điện thoại thật không cần.

---

## 8. Đối chiếu với luồng nghiệp vụ BF-06 (`docs/business/luong-nghiep-vu.md`)

| Bước BF-06 | Nội dung theo tài liệu | Hệ thống và kịch bản này | Khớp |
|---|---|---|---|
| 1, 2, 3 | Tạo cảnh báo, xác định hạn, điều dưỡng phụ trách tiếp nhận | SOS tạo cảnh báo Khẩn cấp, hạn ngay lập tức, điều dưỡng và các nhóm nhận được báo | Khớp |
| 4, 5 | Quá hạn thì leo thang cấp 1 (trưởng tầng và bác sĩ), cấp 2 (quản lý, chỉ giao người) | Chỉ áp Nhẹ, Trung bình. **Khẩn cấp không leo thang, báo đồng thời** (dòng 213, Q-67) | Khớp (đã sửa lời trong kịch bản) |
| 6 | Điều dưỡng, bác sĩ, trưởng tầng xử lý, đóng hoặc chuyển sự cố | Đúng. **Riêng SOS: bác sĩ đóng, không có bác sĩ trực thì điều dưỡng, trưởng tầng**; thêm lối "báo nhầm" cho điều dưỡng | Khớp (tài liệu đã cập nhật 01/12) |
| 7, 7a | Ghi nhận sự cố, kích hoạt khẩn cấp, phân công người xử lý | Đúng (Kích hoạt khẩn cấp, Tiếp nhận xử lý, giao người) | Khớp |
| 8 | Sự cố Khẩn cấp báo bác sĩ trực, trưởng tầng, quản lý, người liên hệ chính | Đúng, tin người liên hệ chính đã có sẵn | Khớp |
| 9 | Sự cố ngã: báo bác sĩ, lập việc theo dõi, xem kế hoạch chăm sóc | Không thuộc luồng SOS, nằm ở nghiệp vụ sự cố ngã | Khớp |
| 10, 10a | Chuyển viện (điều dưỡng, bác sĩ), phiếu tóm tắt, ghi nhận trở về | Đúng. Thêm: báo quản lý ký giấy chuyển, báo người nhà | Mở rộng thêm |
| 11 | Điều dưỡng hoặc bác sĩ đóng sự cố; Trung bình trở lên cần xác nhận | **Khẩn cấp: bác sĩ đóng** (không có bác sĩ trực thì điều dưỡng, trưởng tầng); Nhẹ, Trung bình không đổi | Khớp (tài liệu đã cập nhật 01/12) |
| Dòng 214 (SOS) | Cảnh báo Khẩn cấp kèm phòng, giường, nơi tự chọn, GPS gửi lại mỗi 30 giây | Đúng. Thêm chọn tầng rồi chỗ, tầng báo thêm, chọn lại nơi | Khớp, mở rộng |

Hai chỗ trước đây lệch là quyết định mới của chủ dự án (ngày 30/11/2026); tài liệu đã cập nhật ngày 01/12/2026. Khi thuyết trình nói rõ: "tài liệu cũ cho điều dưỡng hoặc bác sĩ đóng; theo thực tế viện, ca Khẩn cấp do bác sĩ chốt, nên đã siết lại và cập nhật tài liệu".

Chỗ còn lệch với quy định đã chốt: **Q-373** ("người thân không thấy vị trí") và dòng "người thân không được báo khi cụ bấm nút". Phần cụ không ở viện bấm SOS làm ngược hai dòng này, đã ghi đề xuất, chờ chủ dự án duyệt.
