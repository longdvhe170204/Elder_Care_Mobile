# Kịch bản demo SOS từng bước: bấm gì, thấy gì, nói gì

## 0. Các màn đã mở sẵn (khung điện thoại 420x860)

| Tab | Vai trò | Địa chỉ | Tài khoản | Ghi chú |
|---|---|---|---|---|
| Cụ A | Cụ **Vũ Văn Hải** (trong viện, Tầng 3 Nhà A) | `localhost:5070` | `cu.test54577` / `CuTest@2026Strong!` | Đang lưu trú |
| Điều dưỡng | **Lý Thị Mai** (phụ trách Tầng 3) | `localhost:5072` | `demo.dieuduong3` / `Demo2026!` | |
| Trưởng tầng | **Lê Hoàng Nam** (Trưởng tầng 3) | `localhost:5073` | `demo.truongtang3` / `Demo2026!` | Ghi nhận cụ về; tab này trước là cụ B, **đăng xuất rồi đăng nhập `cu.test80007` / `CuTest@2026Strong!` khi cần thử ca ngoài viện (N9)** |
| Người nhà | **Lê Văn Cường** (người đại diện, liên hệ chính của cụ B) | `localhost:5071` | `demo.nguoithan` / `Demo2026!` | |
| Bác sĩ (web) | **Phạm Đức Bình** | `127.0.0.1:5173` | `demo.bacsi` / `Demo2026!` | Màn máy tính. Đang có **ca trực toàn viện số 332** để bác sĩ là "Bác sĩ trực" (hết hạn sau khoảng 10 giờ kể từ lúc tạo) |

- **Không bấm F5** ở 4 tab điện thoại: GPS giả lập (cụ A Hoàn Kiếm, cụ B Cầu Giấy, điều dưỡng Bách Khoa, người nhà Hai Bà Trưng) sẽ mất; nếu lỡ thì nhờ tôi gắn lại.
- Chrome trên máy tính **không gọi điện được**: nút Gọi chỉ mở trình quay số trên điện thoại thật. Khi demo, nói rõ "nút này mở bàn phím gọi của điện thoại".
- Khung điện thoại bị đặt lại về máy tính thì chọn **Mobile** ở menu Viewport của khung trình duyệt.
- Đổi trạng thái cụ khi cần: `bash <thư mục scratchpad>/doi-trang-thai-cu.sh <mã cụ> <trạng thái>` (mục 3).

---

## 1. Luồng chính (khoảng 8 phút): cụ ở viện bấm SOS, điều dưỡng xử lý, chuyển viện, bác sĩ đóng

| # | Tab | Bấm | Sẽ thấy | Lời nói |
|---|---|---|---|---|
| 1 | Cụ A | Nút đỏ **SOS** góc phải trên | Màn đỏ, nút trắng to "GỌI NGƯỜI GIÚP", "Bấm nhầm, quay lại" nhỏ ở dưới | "Nút SOS nhỏ, đặt xa ngón cái để tránh bấm nhầm. Mở màn đỏ nhưng **chưa gửi gì**." |
| 2 | Cụ A | Chạm nút trắng | "Đã gửi. Nhân viên đang được báo.", nút "Hủy, tôi bấm nhầm" (5 giây), rồi câu hỏi "Bạn đang ở đâu?" | "SOS gửi **ngay**, không chờ vị trí; cụ không nói được vẫn gọi được người." |
| 3 | Cụ A | Chạm **một** trong 6 ô (Phòng tôi, Nhà vệ sinh, Hành lang…); bỏ qua cũng được | Nơi đã chọn hiện kèm nút "Chọn lại nơi" | "Tầng tự lấy theo tầng giường, chỉ một chạm. Cụ ở tầng khác thì bấm 'Tôi ở tầng khác'." |
| 4 | Điều dưỡng | Chờ tối đa 10 giây: hộp **KHẨN CẤP** → **Xem ngay** | Màn cảnh báo (nhãn "Chờ tiếp nhận"): Vũ Văn Hải, Phòng 301 · Tầng 3, một dòng "Cụ đang ở: …", thẻ vị trí GPS (chưa có thì ghi "Chưa có vị trí GPS từ máy cụ") | "Điều dưỡng phụ trách, người phụ trách ca, trưởng tầng, bác sĩ trực và nhân viên chăm sóc tầng giường được báo **cùng lúc**." |
| 5 | Điều dưỡng | Ở thẻ GPS bấm **Chỉ đường** | Bản đồ trong app, điểm đánh dấu và vòng sai số | "Bản đồ ngay trong app, không nhảy sang ứng dụng khác." |
| 6 | Điều dưỡng | **Chỉ đường từ chỗ tôi** | Đường đi, "Cách bạn … km, đi ô tô khoảng … phút". Có nút "Mở Google Maps" | "Vẽ đường và thời gian ước tính; ai cần dẫn đường giọng nói thì mở Google Maps." Bấm mũi tên quay lại |
| 7 | Điều dưỡng | **Tiếp nhận** | Nhãn đổi từ "Chờ tiếp nhận" sang "Lý Thị Mai đã nhận"; cụ A thấy "Lý Thị Mai đang đến."; hiện câu **"Tình trạng của cụ?"** với hai nút | "Cụ biết có người đang tới." |
| 8 | Điều dưỡng | (tùy chọn) chữ nhỏ **Ghi mốc đã tới nơi** | Cụ A thấy "đã tới" | "Mốc tới nơi để đo thời gian phản ứng; không bắt buộc, ca nhanh bỏ qua được." |
| 9 | Điều dưỡng | **Cụ cần xử lý y tế, tạo sự cố**, chọn loại (ví dụ "Khó thở, mất ý thức") | Mở sự cố Khẩn cấp, có khối **Thông tin cấp cứu**, ô **Ghi diễn biến** hiện sẵn, "Gọi cấp cứu 115" | "Chuyển cảnh báo thành sự cố; thẻ khẩn cấp có dị ứng, thuốc, nguyện vọng, người liên hệ." |
| 10 | Điều dưỡng | **Chuyển viện**: chọn **Chuyển lúc** (Ngay bây giờ hoặc Chọn giờ khác, không được ở tương lai), điền *Chuyển đến*, *Người đi cùng* (hoặc tích Không có người đi cùng), chọn *Nhân viên bàn giao*, **Xác nhận** | "Đã chuyển viện", phiếu tóm tắt, nút **Gọi người nhà** | "Ca cấp cứu chuyển ngay; có phiếu **TÓM TẮT SỨC KHỎE** gọn một trang (người cao tuổi, dị ứng, bệnh nền, nguyện vọng, tình trạng lúc chuyển), báo quản lý ký bổ sung và báo người nhà. Nếu ghi nhận chậm thì phiếu ghi cả giờ chuyển lẫn giờ lập phiếu." |
| 11 | Điều dưỡng | Sau khi chuyển viện, mở sự cố → **Chuyển sang theo dõi** | "Đã chuyển sang theo dõi". Cụ đã ở bệnh viện nên **không báo ai thêm** | "Chuyển viện chưa phải hết việc: sự cố giữ mở ở trạng thái theo dõi đến khi cụ về." |
| 12 | Trưởng tầng | Tab **Trưởng tầng** (web `localhost:5173` hoặc mobile): Người cao tuổi → Vũ Văn Hải → **Trạng thái → Ghi nhận trở về** | Cụ về "Đang lưu trú"; sự cố mở của cụ được thêm diễn biến "cụ đã về" và báo người phụ trách | "Phải có người có quyền (trưởng tầng, văn phòng) ghi nhận cụ về thì hệ thống mới biết; điều dưỡng và bác sĩ không có quyền này." |
| 13 | Bác sĩ (web) | Mở sự cố → **Đóng sự cố**, nhập kết quả, xác nhận | Sự cố "Đã đóng" | "Ca Khẩn cấp do **bác sĩ chốt**; điều dưỡng chỉ đóng được khi không có bác sĩ trực." |
| 14 | Điều dưỡng | Danh sách **Sự cố** → nút lọc **Đã đóng** → mở sự cố | Xem lại chỉ đọc, không có nút sửa | "Đóng rồi vẫn xem lại được trên điện thoại, 20 sự cố gần nhất." |

---

## 2. Các trường hợp ngoài luồng chính

| # | Tình huống | Cách làm | Sẽ thấy | Trả lời hội đồng |
|---|---|---|---|---|
| N1 | Cụ bấm nhầm | Cụ A: **SOS** → **Bấm nhầm, quay lại** (trước khi gửi); hoặc sau khi gửi, trong 5 giây bấm **Hủy, tôi bấm nhầm** | Không có cảnh báo; hủy sau khi gửi thì nhân viên nhận tin "Cụ hủy SOS, không cần tới" và cảnh báo đóng | "Gửi ngay để không chậm; bấm nhầm thì rút lại được trong vài giây, nếu chưa ai nhận." |
| N2 | Cụ chọn sai nơi | Cụ A: sau khi gửi, chọn một nơi rồi **Chọn lại nơi** | Nơi mới thay nơi cũ (tối đa 5 lần; nhân viên tới rồi thì khóa) | "Dòng cũ giữ để truy vết, dòng mới nhất là nơi hiện hành." |
| N3 | Cụ báo đang ở tầng khác tầng giường | Cụ A: **Tôi ở tầng khác** → chọn tầng → chọn chỗ | Dòng "Cụ đang ở: … · Tầng khác"; tầng đó được báo thêm; điều dưỡng vẫn chịu trách nhiệm | "Người ở gần tới giúp, người phụ trách không mất quyền kiểm soát." |
| N4 | Cụ bấm lại khi chưa ai nhận | Cụ A: gửi lại SOS | Báo lại cho nhóm nhận (khóa theo phút, không gửi lặp) | "SOS là Khẩn cấp nên **không leo thang từng cấp**, báo đồng thời; bấm lại thì báo lại." |
| N5 | Chờ lâu mà chưa ai nhận | Cụ A: gửi SOS, điều dưỡng không tiếp nhận | Không có nút gọi viện (cụ đang ở viện, nhân viên tới được). Hệ thống tự báo lại khi cụ bấm lại, SOS báo đồng thời cho cả nhóm | "Cụ không phải làm gì thêm; hệ thống lo việc báo lại." |
| N6 | Cụ vẫn bình thường (báo nhầm) | Điều dưỡng: **Cụ ổn, đóng cảnh báo** → tích **Cụ bấm nhầm** (lý do không bắt buộc) → **Đóng cảnh báo** | "Đã đóng là báo nhầm. Bác sĩ trực được báo." Bác sĩ có tin mức Nhẹ | "Không cần bác sĩ duyệt; bắt buộc ghi lý do; bác sĩ trực được báo để nắm." |
| N7 | Nhập sai khi đóng | Điều dưỡng: **Cụ ổn, đóng cảnh báo** để trống lý do và không tích bấm nhầm; hoặc nhập quá 200 ký tự (báo nhầm: 190) | Báo lỗi, không đóng | "Kiểm tra cả ở app lẫn máy chủ." |
| N8 | Form chuyển viện bỏ trống | Điều dưỡng (ở bước 11): bấm **Xác nhận** khi chưa điền | Lỗi đỏ ngay dưới từng ô; *Nhân viên bàn giao* bắt buộc | "Người bàn giao phải có để truy trách nhiệm." |
| N9 | **Cụ ngoài viện bấm SOS** (cụ B đang Tạm vắng) | Cụ B: **SOS** → nút trắng | "Chưa gửi được"; nút to nhất **Gọi người nhà: Lê Văn Cường**, rồi 115, rồi "Gọi viện" | "Ở nhà hoặc nằm bệnh viện thì nhân viên không tới được; người nhà mới đi được." |
| N10 | Người nhà nhận tin kèm vị trí | Người nhà: tab **Thông báo** → mở "Cảnh báo Khẩn cấp" → **Xem vị trí lúc bấm SOS** | Bản đồ nơi cụ B bấm, vòng sai số, **Chỉ đường từ chỗ tôi**, "Mở Google Maps" | "Vị trí gửi **một lần** lúc bấm, không theo dõi liên tục. Chỉ người liên hệ chính xem được." |
| N11 | Bác sĩ nhận tin ngoài viện | Bác sĩ (web): **Thông báo** | Tin mức Nhẹ "Người cao tuổi bấm SOS ngoài viện", không có việc cần tiếp nhận | "Để nắm và hỗ trợ người nhà khi họ gọi." |
| N12 | Người liên hệ chính **chưa có tài khoản** | Chạy `doi-trang-thai-cu.sh 9105 TEMPORARILY_ABSENT`, Cụ A bấm SOS | Cụ vẫn có nút "Gọi người nhà: Vũ Thị Hằng" (người đại diện); người nhà không nhận tin app | "Giới hạn đã biết: cần viện tạo tài khoản cho người liên hệ chính, hoặc làm kênh SMS." |
| N13 | Mất mạng khi bấm SOS | Nhờ tôi bật giả lập mất mạng, Cụ A bấm SOS | "Máy chưa kết nối mạng." kèm Gọi viện, 115, Gọi người nhà (số đã lưu sẵn trong máy) | "Không xếp hàng gửi sau (sợ báo muộn); thay vào đó cho số để gọi ngay." |
| N14 | Không cấp quyền vị trí | Nhờ tôi tắt giả lập GPS, Cụ B bấm SOS | Vẫn báo; người nhà nhận tin **không có** nút xem vị trí | "SOS không bao giờ chờ GPS hay bị chặn vì GPS." |
| N15 | Cụ đã kết thúc lưu trú hoặc đã mất | (chỉ nói) | Không báo ai, chỉ hiện số để gọi | "Không còn được chăm sóc nên không tạo cảnh báo." |
| N16 | Người nhà khác (không phải liên hệ chính) xem vị trí | (chỉ nói) | Bị từ chối 403 | "Quyền xem hẹp nhất có thể." |
| N17 | Điều dưỡng bị chặn đóng Khẩn cấp | Điều dưỡng bấm **Đóng sự cố** ở sự cố Khẩn cấp | Có bác sĩ trực (ca 332) thì chỉ bác sĩ đóng được | "Có bác sĩ trực thì bác sĩ chốt; không có thì điều dưỡng đóng để không tồn đọng." |
| N18 | **Nhân viên bấm hỗ trợ khẩn cấp** | Điều dưỡng (tab 5072): nút đỏ **Khẩn cấp** góc trên phải → chờ 5 giây (hoặc chạm lại để gửi ngay) | "Đã gửi", rồi chọn **Chuyện gì xảy ra?**, **Bạn ở đâu?**, **Cụ nào?** (ô tìm tên hoặc phòng) | "Nhân viên cần giúp thì gọi đồng nghiệp. Mức Khẩn cấp vì việc gấp." |
| N19 | Nơi khác, nhập chữ | Ở N18 chọn **Nơi khác** | Hiện ô **Ghi rõ nơi xảy ra** (3 đến 200 ký tự) và nút **Gửi nơi này** | "Cầu thang, góc sân… không có trong ô chọn thì ghi bằng chữ." |
| N20 | Người gửi cũng là điều dưỡng/bác sĩ | Mở lại cảnh báo của chính mình từ Thông báo | Có nút **Tiếp nhận** và nút **Bổ sung cụ và nơi xảy ra** | "Người có quyền xử lý thì tự tiếp nhận được, không phải chờ người khác." |
| N21 | Ghi nhận sau (việc đã xong) | Điều dưỡng: **Báo sự cố** → chọn cụ → loại → **Đã xử lý xong** → mức → ô **Kết quả xử lý** → báo người nhà → **Ghi nhận và đóng** | "Đã ghi và đóng"; sự cố vào mục Đã đóng; **không báo khẩn** cho ai | "Chỉ lưu hồ sơ. Người có quyền đóng luôn, người khác chỉ lưu để người có quyền đóng sau." |
| N22 | Cụ đang ở bệnh viện | Báo sự cố cho cụ có trạng thái "Điều trị tại bệnh viện", chọn **Đang xảy ra** | Bị từ chối: "đang ở bệnh viện, không ghi sự cố mới"; chọn **Đã xử lý xong** thì ghi nhận được | "Cụ đã ở bệnh viện thì không tạo cảnh báo mới; việc xảy ra trước đó vẫn ghi nhận được." |
| N23 | Sự cố ngã chuyển sang theo dõi (cụ còn trong viện) | Điều dưỡng ghi sự cố **Ngã**, ghi một diễn biến, **Chuyển sang theo dõi**. Bác sĩ (web): **Thông báo** → lọc **Trung bình** → dòng "Sự cố" → **Mở sự cố** | Bác sĩ nhận: "cần lập kế hoạch theo dõi sau ngã" (cả Người phụ trách ca nhận) và "sự cố chuyển sang theo dõi, xem và quyết định có lập thêm không"; sự cố có nút **Mở kế hoạch chăm sóc** | "Ngã là việc y tế nên bác sĩ quyết lập kế hoạch theo dõi; hệ thống chỉ **báo**, không tự tạo việc." |
| N24 | Nhắc gọi điện | Hộp **Nhắc gọi điện** → **Xem ngay** | Mở màn lượt nhắc gọi (người cần gọi, số điện thoại, ghi kết quả) | "Thông báo Khẩn cấp chưa xác nhận quá hạn thì hệ thống nhắc gọi điện; đây là cơ chế chung." |

---

## 3. Lệnh chuẩn bị và dọn dẹp

| Việc | Lệnh |
|---|---|
| Cụ B về lại "Tạm vắng" (cho N9) | `bash doi-trang-thai-cu.sh 9101 TEMPORARILY_ABSENT` |
| Cụ B ở lại trong viện | `bash doi-trang-thai-cu.sh 9101 IN_RESIDENCE` |
| Cụ A tạm vắng (cho N12) | `bash doi-trang-thai-cu.sh 9105 TEMPORARILY_ABSENT` |
| Cụ A về lại trong viện | `bash doi-trang-thai-cu.sh 9105 IN_RESIDENCE` |
| Dọn cảnh báo và sự cố còn mở, đưa cụ A về viện | `node reset-final.js` (cùng thư mục scratchpad) |
| Cụ A nằm bệnh viện (thử SOS cụ ở bệnh viện) | Chuyển viện từ sự cố, **không** đổi bằng lệnh DB (giường sẽ lệch); về lại bằng **Ghi nhận trở về** |
| Gỡ ca trực toàn viện thử sau buổi demo | Xóa ca số 332 trong bảng `work_shift` và `shift_staff` |

Tệp lệnh: `C:\Users\Admin\AppData\Local\Temp\claude\e156c16d34adc1dc\706dc3ae-d401-43f5-9d90-5ae2182a85ee\scratchpad\doi-trang-thai-cu.sh`

---

## 4. Ba điểm nên nói thẳng khi hội đồng hỏi

1. Gửi vị trí GPS cho người nhà khi cụ ngoài viện **trái quy định Q-373** đã chốt; đã ghi đề xuất, chờ chủ dự án duyệt.
2. Bản đồ và đường đi đang dùng dịch vụ công cộng dùng thử (OpenStreetMap, OSRM); bản chạy thật cần máy chủ riêng hoặc gói trả phí.
3. Chưa thử với điện thoại thật và người cao tuổi thật; có bảng kiểm `docs/kiem-thu-may-that-sos.md`.
