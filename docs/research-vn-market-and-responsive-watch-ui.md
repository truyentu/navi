# NGHIÊN CỨU THỊ TRƯỜNG GIAO THÔNG VIỆT NAM, KHẢO SÁT MÀN HÌNH 38 MODEL ĐỒNG HỒ & KIẾN TRÚC RESPONSIVE WATCH UI

**Phạm vi:** Thị trường Việt Nam (Xe máy & Ô tô dưới bối cảnh **Nghị định 168/2024/NĐ-CP & Camera AI phạt nguội 2025–2026**) • **Thiết bị khảo sát:** Toàn bộ **38 model** mục tiêu (**15 Huawei, 14 Amazfit, 9 Xiaomi — đã bổ sung Smart Band 9 Pro & Smart Band 10 Pro `M2552B1`**) + tham chiếu **Garmin Connect IQ** & **Wear OS (v1.2)** • **Tài liệu liên quan:** [gmap.md](../gmap.md), [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md), [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md) • **Ngày khảo sát & xác minh:** 17/12/2026.

---

## PHẦN 1: PHÂN TÍCH THỊ TRƯỜNG & BỘ FULL TÍNH NĂNG PHÙ HỢP GIAO THÔNG VIỆT NAM

### 1.1. Khoảng trống Thị trường & Động lực Trả tiền tại Việt Nam (2025–2026)

| Sản phẩm hiện có | Điểm mạnh | Khoảng trống / Nỗi đau chưa giải quyết |
| :--- | :--- | :--- |
| **Google Maps** | Tìm quán/hẻm và dữ liệu kẹt xe live mạnh nhất. | Không có cảnh báo tốc độ giới hạn, không báo camera phạt nguội AI; hay dẫn vào hẻm cụt/nhỏ; **không hỗ trợ đồng hồ RTOS trên iPhone**. |
| **Vietmap Live / ICAR GSpeed** | Kho biển báo tốc độ, khu dân cư, cấm vượt và camera phạt nguội dày đặc. | Thiết kế ưu tiên **ô tô** (CarPlay/Android Auto), phí thuê bao cao; **không có app tối ưu cho cổ tay người đi xe máy** chạy đồng hồ RTOS. |
| **G Navigation** | Đi đầu đưa bản đồ và dẫn đường lên Huawei/Amazfit/Xiaomi trên cả iOS & Android. | Còn các lỗi trải nghiệm lõi (lỗi không tính được tuyến xe máy, trễ vị trí/tốc độ, tụt mượt sau cập nhật đa model, thiếu chế độ Radar chạy tự do kiểu GSpeed). |

> **Đòn bẩy tâm lý lớn nhất từ 01/01/2025 (Nghị định 168/2024/NĐ-CP + Camera AI phạt nguội):**
> - **Xe máy vượt đèn đỏ / đi ngược chiều:** Phạt **4.000.000 – 6.000.000 đồng** + **trừ 4 điểm GPLX**.
> - **Xe máy chạy quá tốc độ:** Vượt `5–<10 km/h` phạt `400k–600k`; `10–<20 km/h` phạt `800k–1 triệu`; **trên `20 km/h` phạt `6.000.000 – 8.000.000 đồng` + trừ 4 điểm GPLX**.
> - **Quy định khu dân cư (TT 31/2019/TT-BGTVT):** Đường đôi / 1 chiều ≥ 2 làn tối đa **60 km/h**; đường 2 chiều / 1 chiều 1 làn tối đa **50 km/h**.
> - Chỉ cần ứng dụng giúp người lái tránh được **1 lần phạt nguội** đã hoàn vốn gấp 50 lần giá gói cơ bản.

### 1.2. Bộ Full Tính năng (6 Trụ cột — Sản phẩm Hoàn chỉnh, Kiểm soát Kiến trúc Chặt)

#### Trụ cột 1: Dẫn đường Thông minh Chuẩn Giao thông Việt Nam
1. **3 Hồ sơ phương tiện tối ưu riêng + Chống đường vòng/zig-zag & Chống Reroute bướng bỉnh:**
   - **Xe máy (Mặc định):** Chặn tuyệt đối 100% cao tốc & cầu/hầm cấm xe máy (`Valhalla-VN` guard); mở hẻm VN hợp lệ; **2–3 tuyến thay thế (`alternates: 2`)** kèm bộ sắp xếp bảo đảm **Thẻ #1 luôn là tuyến nhanh nhất & ít zig-zag nhất** (tránh lỗi chọn tuyến zig-zag chậm hơn như `QL.4D` Lào Cai); công tắc **"Ưu tiên đường lớn"** + **1 chạm ghim điểm qua (`Via-Point`)**; **Heading-Aware Reroute** tôn trọng hướng đi tắt của người lái thay vì bướng bỉnh bắt quay đầu về tuyến cũ; tự động build lại OSM mỗi tuần/2 tuần tránh dữ liệu cũ.
   - **Ô tô:** Tránh hẻm nhỏ, giữ cao tốc/đường bộ, nhắc trạm thu phí và khung giới hạn tốc độ ô tô.
   - **Đi bộ / Xe đạp** (kiêm tự động chuyển chế độ *"Gửi xe & đi bộ đoạn cuối"* nếu đích nằm sâu trong hẻm cấm xe).
2. **Đa điểm dừng & Tối ưu thứ tự (Multi-Stop / Shipper Mode):** Thêm 10–20 điểm giao nhận, tự sắp xếp tuyến tối ưu; trên đồng hồ có nút 1 chạm *"Đã xong → Điểm tiếp theo"*.
3. **Bản đồ & Định tuyến Offline Đa cấp (Theo từng Tỉnh `15–45 MB` / Chọn Vùng tự do / 3 Miền):**
   - Khai thác lưới ô tĩnh `0.25°` của Valhalla trên Cloudflare R2 (`0 USD` egress): người dùng tải **từng Tỉnh/TP (34 tỉnh mới, VD: Khánh Hoà ~`27 MB` tải trong 5 giây 4G)**, **kéo chọn vùng tự do trên bản đồ (Custom Bounding Box)**, hoặc tải gộp **3 Miền / Toàn Việt Nam**.
   - **Chuyển mạch ngầm `< 200 ms` Online → Offline:** Chạy hầm Thủ Thiêm/Kim Liên, mất 4G, hoặc khi server bận (`5xx/timeout`) tự chuyển ngay sang `valhalla-mobile` + `SQLite FTS5` trên máy — không bao giờ gián đoạn.
4. **Khởi chạy nhanh từ cổ tay:** Chạm 1 nút trên đồng hồ để dẫn đường về **Nhà / Cơ quan / Điểm gần đây** mà không cần lấy điện thoại khỏi túi.

#### Trụ cột 2: Chế độ "Chạy Tự Do" — **GSpeed trên Cổ Tay (`Radar Tách Bạch` Mặc định + `Sport Cockpit` Tùy chọn)**
- **Bối cảnh thực tế:** 80% thời gian hằng ngày người Việt đi trên cung đường quen (đi làm, đi ăn) nên không bật tìm đường, nhưng vẫn rất cần tránh **camera đèn đỏ AI, biển khu dân cư 50/60 km/h & biển cấm rẽ/cấm vượt** — kể cả khi **đeo cổ tay, gắn ghi-đông xe máy hoặc đeo thẳng lên vô-lăng ô tô**.
- **Bố cục chuẩn do cộng đồng bình chọn (Mặc định = `Radar Tách Bạch` #1):**
  - **Trung tâm:** Biển giới hạn tốc độ viền đỏ cực đại (`50`) + tốc độ thực GPS Doppler màu xanh Cyan to rõ ngay dưới (`11 km/h`).
  - **Cụm pill trái:** Ngữ cảnh đoạn đường (**Biển Khu dân cư** + **Cấm rẽ / Cấm vượt** từ `zone_flags`).
  - **Cụm pill phải:** Cảnh báo **Camera phạt nguội + khoảng cách (`150 m`)**.
  - *(Giữ thêm kiểu **`Sport Cockpit`** vòng cung thể thao làm giao diện tùy chọn phụ cho người thích đồng hồ tua máy).*
- **Cơ chế:** Điện thoại nằm yên trong túi quần, hỗ trợ **xoay góc đồng nhất `0° / 90° / 180° / 270°`** (cổ tay trái/phải/ngang) y hệt chế độ Bản đồ; tự động **tắt/hạ sáng màn hình tiết kiệm pin** khi chạy bình thường, chỉ **đánh thức + rung + chớp đỏ** khi cách Camera AI/phạt nguội 300m hoặc vượt tốc độ cho phép (`+0 / +3 / +5 km/h`).

#### Trụ cột 3: Hệ thống Cảnh báo "Đặc sản Giao thông VN" (Nghị định 168)
1. **4 tầng cảnh báo theo mức độ rủi ro:**
   - 🔴 **Camera đèn đỏ / Camera AI giao lộ** (mức phạt 4–6 triệu — ưu tiên #1).
   - 🟠 **Camera tốc độ / Biển khu dân cư (50/60)** & **Báo quá tốc độ** (lọc chống báo giả 3 lớp: bán kính động + góc hướng ±35° & bám tuyến ≤ 20m + Barometer phân tầng cầu vượt).
   - 🟡 **Đường một chiều / Cấm rẽ & Cấm ô tô theo khung giờ cao điểm / Cấm dừng–đỗ ngày chẵn – lẻ (`P.131b/c`) / Giao cắt đường sắt:** Đối chiếu trực tiếp với **ngày dương lịch (chẵn/lẻ) và giờ hiện tại trên máy (`0 ms` cục bộ)** ngay tại màn hình xem trước tuyến (Route Preview) để nhắc rõ trước khi xuất phát (VD: *"⚠️ Hôm nay ngày lẻ: Cấm đỗ bên lẻ đường X"*).
   - 🔵 **Cảnh báo Ngập nước mùa mưa & Tắc đường (Flooding & Traffic Jam Alert — `0 USD` API ngoài):**
     - **v1.0:** Điểm ngập lịch sử + báo cáo cộng đồng 1 chạm (Waze-style: **Ngập nước / Kẹt xe / Tai nạn**, tự hủy sau `30–45 phút`) + Hybrid Google Maps Mirror cho nhu cầu kẹt xe live.
     - **v1.2+ (khi đạt `≥ 15k–30k MAU`):** Kích hoạt **Self-Generating Probe Traffic** — tổng hợp tốc độ ẩn danh (opt-in) từ chính cộng đồng xe chạy app theo từng đoạn đường (`way_id`): khi `≥ 3–5` xe cùng tụt `< 8 km/h` trên đường chính tự động bật cảnh báo tắc đường không tốn chi phí mua Traffic API thương mại!
2. **Kiểm tra Quy định Giao thông Tuyến 100% Cục bộ (`0 ms`) + Đóng góp cộng đồng vòng kín + Personal Pin tức thì:**
   - Quét toàn bộ biển tốc độ, camera phạt nguội và quy định giao thông dọc tuyến **chạy hoàn toàn cục bộ trên điện thoại (`< 500 KB` binary + OSM `maxspeed`, `0` gọi API mạng)** — triệt tiêu hoàn toàn cảnh báo *"Chưa kiểm tra được quy định giao thông của tuyến. Hãy kiểm tra kết nối và thử lại"*.
   - Chạm 1 nút trên đồng hồ hoặc điện thoại để ghim tọa độ camera mới / biển khu dân cư `50/60` / điểm ngập → **có hiệu lực ngay lập tức cho chính người dùng đó (Personal Pin)** và đẩy vào hàng chờ kiểm duyệt cộng đồng (≥ 2–3 người đi qua xác nhận → cập nhật delta tuần cho toàn bộ user).
   - **Phân biệt rõ độ tin cậy trên UI biển báo (`state_flags.b7`):** Biển báo đã xác minh hiển thị **viền đỏ đậm**; tốc độ tham khảo mặc định theo Thông tư 31/2019/TT-BGTVT (quốc lộ tỉnh chưa đủ dữ liệu biển) hiển thị **viền xám mờ** — tuyệt đối không báo sai kiểu tự tin giả.
3. **Tra cứu Phạt nguội theo Biển số (trên Phone App):** Nhập biển số xe máy/ô tô nhận nhắc nhở định kỳ từ cổng dữ liệu công khai.

#### Trụ cột 4: Nhập địa chỉ & Tiện ích Đô thị 1 Chạm
1. **Share Link 1 chạm (Điểm đơn + Cả Lộ trình Đa điểm) & Nhập GPX/KML:** Nhận cả pin đơn lẫn **lộ trình nhiều điểm qua (`/maps/dir/...`)** từ Google Maps, Apple Maps, **Zalo (`geo:` Intent Android / Share Extension + Clipboard banner iOS)** và Messenger, cộng thêm nhập `.gpx`/`.kml` cho nhóm đi phượt.
2. **Tìm kiếm thông minh tiếng Việt:** Không dấu kể cả `đ→d`, hẻm nhiều xuyệt (`123/45/6`), hiểu song song **địa giới cũ (63 tỉnh) & địa giới mới sau sáp nhập 01/07/2025 (34 tỉnh, bỏ cấp huyện)**, có nút *"Tìm mở rộng"*.
3. **Tìm nhanh POI thiết yếu dọc tuyến (Detour-aware — không bắt quay đầu):** Cây xăng (Petrolimex/PVOIL), **Trạm sạc / Trạm đổi pin xe máy điện** (VinFast / Selex / Dat Bike), tiệm sửa/vá xe, bãi giữ xe, ATM, nhà thuốc/bệnh viện.

#### Trụ cột 5: "Trợ lý Cổ tay", 4 Kiểu Giao diện & Hybrid Google Maps Mirror + Radar
1. **4 Kiểu Giao diện Đồng hồ + Xoay Đồng nhất + Hybrid Google Maps Mirror:**
   - **Device Dashboard & Live Watch Preview trên Phone App:** Hiển thị trực quan **% Pin đồng hồ, Dung lượng trống (MB), Số ứng dụng đã cài, Phiên bản Watch App + nút Cập nhật 1 chạm 100% Offline** (từ `.rpk` đóng gói sẵn, không cần mạng/đăng nhập lại), nút **`Gỡ ứng dụng khỏi đồng hồ` 1 chạm** và nút **`Trả kết nối cho Mi Fitness`** (tạo niềm tin tuyệt đối, không khóa chân người dùng).
   - **4 Kiểu hiển thị + Tùy chỉnh Chữ & Màu (`Watch Appearance` khóa trong `clamp()` Safe-Area):** **`[ Bản đồ trực quan (Mặc định) | Mũi tên tối giản | 3D Lane HUD | Radar Tách Bạch / Sport Cockpit ]`**, kèm thanh chỉnh **Cỡ chữ Giờ đồng hồ (`≥ 24–28 px` mặc định, chọn `Vừa / Lớn / Cực lớn` — chống chữ giờ quá bé khi lái xe)**, **Cỡ & màu Tên đường**, **Màu nét tuyến đường (`Xanh dương/Xanh lá/Vàng/Cam/Tím`)**, **Biểu tượng xe (`Mũi tên/Xe máy/Ô tô/Xe thể thao`)**, Độ phóng to (`Gần/Vừa/Xa`), Khoảng cách rung (`100/200/300m`) và **Xoay toàn cục (`0°/90°/180°/270°`)** đồng nhất cho cả 4 kiểu!
   - **Hybrid Google Maps Mirror + Decree 168 Radar (Android), Bộ lọc Chống Kích hoạt Nhầm & Anti-Confusion Guard:**
     - Mặc định **`Google Maps Mirror` = TẮT (Opt-In)** kèm công tắc 1 chạm ngay trên Thẻ Thiết bị; chỉ kích hoạt khi thông báo Google Maps mang **`FLAG_ONGOING_EVENT` + `CATEGORY_NAVIGATION` + nút thoát điều hướng thực (`"Exit navigation" / "Thoát"`)** — **bỏ qua 100% thông báo xem trước tuyến (Glanceable Route Preview)** khi người dùng chưa bấm Bắt đầu!
     - Khi đang dẫn đường thật, hệ thống **tự động trộn đồng bộ Tốc độ GPS Doppler + Cảnh báo Camera phạt nguội cục bộ (`0 ms`) + Rung cử chỉ** lên mặt đồng hồ (đặc biệt ăn khớp với giao diện `3D Lane HUD`), đồng thời gắn badge rõ **`Nguồn: Google Maps + Radar Phạt nguội`** — nếu user bấm sang *"Bản đồ trực quan"* thì giải thích 1 dòng & cung cấp nút 1 chạm chuyển sang Bản đồ trực quan qua Share Link.
   - **Thanh 3 nút chuyển nhanh ngay trên mặt đồng hồ (`[🗺️ Bản đồ | ↱ Mũi tên / 3D | ☰ Bước rẽ]`):** Giúp user mới đổi chế độ chỉ bằng 1 chạm (tự ẩn khi xe đi nhanh hoặc bật Rain Lock).
   - **Chủ đề Bản đồ Ngày/Đêm Tự động (Auto Day/Night Map Theme):** Ban ngày hỗ trợ nền bản đồ sáng tương phản cao (đường tuyến xanh đậm `4–6 px` bật rõ chống lóa nắng 12h trưa); ban đêm tự chuyển **OLED True Black `#000000`** chống chói và tiết kiệm pin.
2. **Tạm thoát đồng hồ không hủy hành trình (`Detach ≠ End Trip`) + Trang phụ Điều khiển Nhạc (`Swiper`):**
   - Vuốt thoát / bấm Back trên đồng hồ **không bao giờ hủy chuyến đi trên điện thoại**; mở lại app đồng hồ tự đồng bộ lại bản đồ trong `< 300 ms`.
   - Vuốt sang Trang phụ 2 trên đồng hồ có sẵn thanh **Điều khiển Nhạc (`⏮ ⏯ ⏭ 🔊+/-`)** (hỗ trợ 100% mọi app nhạc Android qua `AudioManager`; Apple Music trên iOS; còn Spotify/YouTube iOS user vuốt thoát tạm sang trình nhạc gốc đồng hồ rồi quay lại không mất chuyến) + nút Ghim phạt nguội + giữ 2s Kết thúc chuyến.
3. **Báo tên người gọi & Lặp rung Zalo / Messenger / Telegram / Viber (`0x06 CallAlert` — Thay thế hoàn toàn `CallBridge`):**
   - Bắt thông báo cuộc gọi đến `< 200 ms` bằng bộ lọc **`Strict Incoming-Only Call Classifier`** (yêu cầu đồng thời 2 nút `Nghe` & `Từ chối`, chặn tuyệt đối cuộc gọi đi `"Đang gọi"` / `usesChronometer`), ưu tiên P0 và **lặp rung mạnh mỗi 1,5 giây** với **Banner gọn 35–40% đỉnh màn hình** trên đồng hồ RTOS (và dạng **Popup Banner / Native `CallStyle` Notification** trên **Wear OS — Samsung Galaxy Watch 4–7 / Ultra** ở `v1.2` để giữ nguyên 100% cử chỉ búng tay / lắc cổ tay gốc!).
4. **Nhật ký Hành trình (`Ride Journal` kiểu Strava — `0 USD` Server COGS) & Lưu vị trí đậu xe:**
   - Lưu hành trình **100% cục bộ trong SQLite trên máy** (Opt-in tôn trọng quyền riêng tư, xóa/tự dọn `30/90 ngày` tùy ý): vệt tuyến bản đồ, quãng đường (km), thời gian đi/dừng, tốc độ trung bình & tối đa (Doppler), biểu đồ tốc độ, số camera phạt nguội đã qua, ước tính chi phí xăng/điện (kWh) cho tài xế, **xuất GPX 1 chạm & Thẻ ảnh Chia sẻ Hành trình** (tạo lan truyền tự nhiên trong hội phượt/shipper!).
   - Tự động ghim tọa độ dừng xe cuối cùng (**Parked Vehicle Pin**) dẫn đi bộ quay lại chỗ gửi xe.
5. **Thẻ QR nhanh trên cổ tay & Ranh giới Âm lịch VN:** Lưu mã QR thanh toán / thẻ gửi xe truy cập nhanh. *(Với nhu cầu xem Âm lịch VN của cộng đồng: chỉ hiển thị gọn **1 dòng ngày Âm lịch tính offline `0 KB`** ngay trên màn hình Chờ Idle của Watch App; **KHÔNG** nhồi tính năng cài đặt Watchface bên thứ ba vào app v1.0 để giữ gọn phạm vi & tránh rủi ro Apple `2.5.2`, tách dự án Mặt đồng hồ Âm lịch vào backlog vệ tinh `v1.3+`).*
6. **Live Activity (Dynamic Island iOS) + Giọng nói tiếng Việt (TTS)** qua tai nghe Bluetooth mũ bảo hiểm.

#### Trụ cột 6: Trung tâm Ổn định, Pin Thông minh & Tự Chẩn Đoán (Trust & Power Center)
- **Smart AMOLED Sleep, `Auto Eco` & Wrist-Wake (4 Chế độ Pin đặt ngay trên Thẻ Thiết bị ở màn hình chính — giải quyết nỗi đau tụt 10% pin Mi Band, Bip 6 & tránh hiểu nhầm lỗi khi Map tự đổi sang chữ):**
  1. *Luôn sáng* (gắn ghi-đông / vô-lăng ô tô / đi phố ngắn; trên Zepp OS gọi đủ 3 lệnh `setPageBrightTime({ brightTime }) + pauseDropWristScreenOff({ duration: 0 }) + setWakeUpRelaunch({ relaunch: true })` — **lưu ý truyền object `{ duration: 0 }`, KHÔNG truyền boolean `true`**, và giải phóng bằng `resetDropWristScreenOff()` khi thoát, tự hạ sáng nhẹ khi thẳng `> 2 km`).
  2. **`Auto Eco (Map ↔ HUD Thông minh)`:** Đoạn thẳng dài `> 800 m` tự chuyển sang HUD mũi tên siêu tiết kiệm pin kèm **pill minh bạch `🍃 Eco • Map bật khi sắp rẽ`** (`zone_flags.b6 = 1`, chạm vào mở lại bản đồ ngay); tự bật lại bản đồ khi vào `< 500 m` trước ngã rẽ/vòng xuyến!
  3. *Dim Sleep (Tối 75–80%)*: tự hạ độ sáng sau 8–10s đi thẳng, tiết kiệm ~60–70% pin màn hình.
  4. *True-Black OLED Sleep*: phủ nền đen `#000000` tắt đèn OLED + hạ độ sáng tối thiểu nhưng giữ app sống foreground — tiết kiệm **~80–90% pin màn hình**, hiện 1 dòng hướng dẫn 1 giây lần đầu (*"Tiết kiệm pin — Lắc tay để sáng"*), và tự đánh thức `< 150 ms` khi **lắc/ngửa cổ tay** (`subscribeAccelerometer`), khi **rung/sắp rẽ `< 200m` / có Camera AI `< 300m`** (`wake_screen_now`), hoặc khi chạm màn hình.
- **Im lặng Tuyệt đối Khi Nhàn rỗi (`Zero-Spam Idle Silence` + `Auto-Yield BLE`):** Khi không dẫn đường / không bật Free-Ride / không có cuộc gọi Zalo: **`0` gói `sendMessage`/`ping`/`launchWearApp`** chạy nền (không bao giờ tự giật sáng mặt đồng hồ Huawei GT/Fit mỗi 5–10 phút giữa đêm!) và tự nhả phiên BLE V2 sau 30s để **Mi Fitness đồng bộ sức khỏe bình thường**; bổ sung hướng dẫn xử lý nhanh màn hình Huawei treo chữ cam `Updating` trong Diagnostics Wizard.
- **OEM-Aware Diagnostics Wizard 1 chạm & Self-Healing Auto-Reconnect:** Kiểm tra 5 đèn xanh (*GPS nền → BLE / Quyền Thiết bị lân cận → Bỏ tối ưu pin, Autostart & **Associated Launch (ColorOS Oppo Find X8/X9, OriginOS, HyperOS)** cho CẢ app dẫn đường lẫn app hãng đồng hồ `com.xiaomi.wearable` / `com.mi.health` / Huawei Health / Zepp → Phiên bản Watch App tương thích → Ping đồng hồ*), tự động nối lại backoff `1s→2s→4s→8s` khi rớt BLE giữa đường + nút **"Dọn phiên & Kết nối lại sạch" 1 chạm** (không bao giờ phải gỡ app cài lại).
- **Watchdog 2 ngưỡng (5s báo chậm / 10s rung mất kết nối) + `Anti-Black-Screen Watch Guard`:** Phát cảnh báo loa/tai nghe điện thoại nếu đứt kết nối `> 20s`; trên đồng hồ, nếu `> 5s` không có frame bản đồ hợp lệ hoặc giải mã lỗi thì tự bung **Mũi tên lớn toàn màn hình** + pill chẩn đoán (không bao giờ để 75% màn hình đen trống như lỗi Amazfit Balance).
- **Ma trận Tùy chỉnh Rung Chi tiết (`Haptic Settings Matrix` — thiết kế riêng cho tài xế Xanh SM/Grab/Be):** Công tắc tổng **`Tắt rung hoàn toàn`** + **3 Preset** (`Đầy đủ` / `Tài xế: Chỉ Camera phạt nguội & Rẽ < 50m` / `Chỉ Phạt nguội`) + 4 công tắc độc lập (`Rẽ | Camera | Quá tốc độ | Cuộc gọi Zalo`) + **Cường độ (`Nhẹ / Vừa / Mạnh`)** + **Cooldown `≥ 15s`** chống rung dồn tê cổ tay.
- **Công tắc tùy chỉnh thực tế VN:** Tốc độ GPS thực (chuẩn CSGT) vs Bù +5% công-tơ-mét; Bỏ dấu ASCII cho máy nội địa CN; **Rain Lock (khóa cảm ứng khi đi mưa)**; **Xoay toàn cục `0° / 90° / 180° / 270°`**.

### 1.3. Chuẩn Trải nghiệm Dùng thử, Điện thoại Nội địa CN (Non-GMS) & Chống Lộ Mã Lỗi (Billing & Trust Resilience)
*(Rút trực tiếp từ 3 lỗi trải nghiệm nghiêm trọng trên thị trường Việt Nam: chặn Trial vì Screen Time IAP trên iPhone, chặn Trial vì Google Play Integrity trên máy xách tay nội địa CN như Vivo X200 Pro OriginOS, và hiển thị mã chuỗi thô `MICRO_PAYMENTS_RESTRICTED_TITLE` / `RPK_PREPARE_TIMEOUT`).*
1. **Dùng thử 7 ngày Không phụ thuộc IAP (Frictionless Non-IAP Trial):**
   - Tuyệt đối **KHÔNG** buộc dùng thử 7 ngày phải kích hoạt qua Apple StoreKit / Google Play Subscription! Quản lý Trial / gói Freemium trực tiếp trên máy chủ tài khoản nội bộ (Account + Device ID) → người dùng iPhone bật Screen Time / hạn chế mua hàng (`SKError.paymentNotAllowed`) hoặc người dùng chưa gắn thẻ vẫn trải nghiệm mượt 100% tính năng trong 7 ngày.
2. **Thanh toán 100% Đúng Chính sách Store & Phân phối Tách bạch cho Máy Nội địa CN / Non-GMS:**
   - **TUYỆT ĐỐI CẤM nút *"Nhập mã quà tặng / mã kích hoạt"* mua qua chuyển khoản** trong bản phát hành trên **Apple App Store** (vi phạm Guideline `3.1.1`) và **Google Play Store tại Việt Nam** (vi phạm *Payments Policy* vì Việt Nam không nằm trong chương trình *User Choice Billing*) — tránh rủi ro bị gỡ app / khóa vĩnh viễn tài khoản Developer!
   - **Bản App Store (iOS) & Google Play (Android GMS):** Cung cấp đầy đủ gói mua gốc qua Apple IAP & Google Play Billing (hỗ trợ sẵn MoMo, ZaloPay, ShopeePay, ATM nội địa, trừ tiền nhà mạng tại VN) + **đồng bộ tài khoản đa nền tảng hợp pháp theo Apple Guideline `3.1.3(b)`** (không đặt link hay gợi ý chuyển khoản/mua web trong app; mã khuyến mãi miễn phí nếu có chỉ phát qua Apple Offer/Promo Codes & Google Play Promo Codes chính chủ).
   - **Chống treo `"Đang tải giá từ Google Play..."` & Hỗ trợ Máy Nội địa CN / Non-GMS (Vivo OriginOS, Xiaomi CN, Oppo CN, Huawei):**
     - Không khóa Trial / đăng nhập bằng **Google Play Integrity** (dùng tài khoản/OTP + soft Hardware Keystore attestation).
     - Đặt **timeout `8 giây` + nút Thử lại + hướng dẫn 2 bước làm mới cache Play Store** nếu người dùng vừa đổi vùng CH Play.
     - Tự phát hiện máy thiếu Play Services (`isGooglePlayServicesAvailable != SUCCESS`) trong `1 giây` để hướng dẫn cài **bản phân phối riêng trên Huawei AppGallery (AppGallery IAP) hoặc Direct APK trên Website chính thức** (bản APK ngoài CH Play nằm ngoài ràng buộc Google Play Billing → hỗ trợ **VietQR / thanh toán nội địa hợp pháp**, xuất hóa đơn thuế đầy đủ!).
3. **Cổng Kiểm định Bản địa hóa, Phân loại Lỗi & Chống Khóa Tìm kiếm trên CI (`CI Localization & Resilience Gate`):**
   - Cấm tuyệt đối chuỗi key/lỗi hệ thống thô (`MICRO_PAYMENTS_RESTRICTED_TITLE`, `RPK_PREPARE_TIMEOUT`, `NSURLErrorDomain -1011`, mã lỗi SDK số...) xuất hiện trước mắt người dùng; tách bạch hoàn toàn lỗi mạng/server (`5xx / 429 / Timeout` → tự fallback Offline `< 200 ms`) khỏi lỗi không có đường (`442`).
   - Bảo vệ tìm kiếm không bị khóa oan (client debounce `300–350 ms` + LRU cache 24h + rate-limit thân thiện **CGNAT 4G Việt Nam** theo token thiết bị thay vì ban cứng IPv4 + tự rơi về `SQLite FTS5` Offline khi `429/5xx`).
   - Script kiểm định tự động trong CI kiểm tra 100% mã lỗi enum của Rust Core, Swift, Kotlin và Watch đều có ánh xạ tiếng Việt rõ ràng kèm **hướng dẫn hành động từng bước** (ví dụ khi thực sự bấm mua Pro mà iPhone bật hạn chế IAP: *"iPhone đang khóa mua hàng trong ứng dụng → Mở Cài đặt → Thời gian sử dụng → Bật giới hạn → Mua hàng iTunes & App Store → Chọn Cho phép"*).
4. **Onboarding Không Rào cản (`Zero-Blocker Offline Onboarding`) & Không Lỗi Cụt Đường (`Zero Dead-End Auth`):**
   - Nhúng tóm tắt Điều khoản & Chính sách **100% Offline trong app** — ô tích *"Đồng ý chính sách"* **không bao giờ chờ mạng/WebView**; vùng bấm tối thiểu **`48×48 dp` (`44×44 pt` iOS)** tách sạch khỏi link chữ, bọc `ScrollView` và kiểm thử CI bắt buộc ở **Chế độ Máy bay + Cỡ chữ hệ thống `200%`** (triệt tiêu lỗi 35 user không tích được chính sách!).
   - Mọi tính năng Cloud dùng **Refresh Token tự gia hạn ngầm**; nếu phiên thực sự hết hạn, luôn đặt nút CTA **`Đăng nhập lại ngay`** trực tiếp trên thẻ thông báo (riêng cài/cập nhật `.rpk` đồng hồ chạy 100% Offline, không bao giờ đòi đăng nhập!).

---

## PHẦN 2: KHẢO SÁT KÍCH CỠ & ĐỘ PHÂN GIẢI TOÀN BỘ 38 MODEL MỤC TIÊU

### 2.1. Bảng Thông số Màn hình Chi tiết từng Model (Đã xác minh 17/12/2026)

#### A. HUAWEI (15 Model — 12 Lite Wearable + 3 Full HarmonyOS)

| # | Model trong ảnh | Phiên bản kích thước | Đường chéo (inch) | Độ phân giải thực `W × H` (px) | Tỉ lệ `W/H` | PPI | Hình dáng | Lưu ý SDK & Màn hình |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :---: | :--- |
| 1 | **WATCH GT 4** | 46mm / 41mm | 1.43" / 1.32" | **`466 × 466`** | 1.00 | 326 / 352 | Round | Lite Wearable (`circle`, `466*466`) |
| 2 | **WATCH GT 5** | 46mm / 41mm | 1.43" / 1.32" | **`466 × 466`** | 1.00 | 326 / 352 | Round | Lite Wearable (`circle`, `466*466`) |
| 3 | **WATCH GT 5 Pro** | 46mm / 42mm | 1.43" / 1.32" | **`466 × 466`** | 1.00 | 326 / 352 | Round | Lite Wearable (`circle`, `466*466`) |
| 4 | **WATCH GT 6** | 46mm / 41mm | 1.47" / 1.32" | **`466 × 466`** | 1.00 | 317 / 352 | Round | Lite Wearable (`circle`, `466*466`) |
| 5 | **WATCH GT 6 Pro** | 46mm | 1.47" | **`466 × 466`** | 1.00 | 317 | Round | Lite Wearable (`circle`, `466*466`) |
| 6 | **WATCH GT 7** | 46mm / 41mm | 1.47" / 1.32" | **`466 × 466`** | 1.00 | 317 / 352 | Round | 3.000 nits, HarmonyOS 6.1 (`466*466`) |
| 7 | **WATCH GT 7 Pro** | 46mm | 1.47" | **`466 × 466`** | 1.00 | 317 | Round | Cùng chuẩn màn hình `466 × 466` |
| 8 | **WATCH FIT 3** | 1 cỡ | 1.82" | **`408 × 480`** | 0.85 | 347 | Rect | Lite Wearable (`rect`, `distroFilter` khai **`"408*480"`**) |
| 9 | **WATCH FIT 4** | 1 cỡ | 1.82" | **`408 × 480`** | 0.85 | 347 | Rect | Lite Wearable (`rect`, **`"408*480"`**) |
| 10 | **WATCH FIT 4 Pro** | 1 cỡ | 1.82" | **`408 × 480`** | 0.85 | 347 | Rect | Lite Wearable (`rect`, **`"408*480"`**) |
| 11 | **WATCH FIT 5** | 1 cỡ | 1.82" | **`408 × 480`** | 0.85 | 347 | Rect | Lite Wearable (`rect`, **`"408*480"`**) |
| 12 | **WATCH FIT 5 Pro** | 1 cỡ | 1.92" | **`408 × 480`** | 0.85 | 328 | Rect | 3.000 nits; giữ nguyên **`408 × 480`** (`"408*480"`)! |
| 13 | **WATCH 5** *(Sắp có)* | 46mm / 42mm | 1.50" / 1.38" | **`466 × 466`** | 1.00 | 310 / 338 | Round | Full HarmonyOS NEXT (ArkTS `vp`) |
| 14 | **WATCH 6** *(Sắp có)* | 46mm / 42mm | 1.50" / 1.38" | **`466 × 466`** | 1.00 | 310 / 338 | Round | Full HarmonyOS NEXT (ArkTS `vp`) |
| 15 | **WATCH 6 Pro** *(Sắp có)* | 46mm | 1.50" | **`466 × 466`** | 1.00 | 310 | Round | Full HarmonyOS NEXT (ArkTS `vp`) |

> **Phát hiện cực đẹp ở Huawei:** Toàn bộ **15/15 model Huawei** chỉ có đúng **2 độ phân giải duy nhất**: **`466 × 466`** (10 mẫu Round) và **`408 × 480`** (5 mẫu Fit Rect)! *(Đã xác minh trực tiếp trên `developer.huawei.com`: `distroFilter.screenWindow` dùng thứ tự `width*height` = **`"408*480"`** cho dòng Fit và `"466*466"` cho dòng GT; build Lite Wearable bằng **DevEco Studio 3.1 + `apiVersion.compatible: 6`** để tránh lỗi `Error 40/47` của DevEco 6.x.)*

---

#### B. AMAZFIT (14 Model — 100% Zepp OS 5.0 / API 4.2–4.4)

| # | Model trong ảnh | Biến thể | Đường chéo (inch) | Độ phân giải `W × H` (px) | Tỉ lệ `W/H` | Hình dáng | Bo góc / API |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 16 | **Active 2** | Round / Square | 1.32" / 1.75" | **`466 × 466`** / **`390 × 450`** | 1.00 / 0.87 | Round / Rect | API 4.2 • Square `R=86 px` |
| 17 | **Active 3 Premium** | 1 cỡ | 1.32" | **`466 × 466`** | 1.00 | Round | API 4.2 |
| 18 | **Active Max** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.2 |
| 19 | **Balance 2** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.2 |
| 20 | **Balance 2 XT** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.2+ *(cùng họ Balance 2)* |
| 21 | **Balance 3** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.4 |
| 22 | **Balance Ultra** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.4 |
| 23 | **Bip 6** | 1 cỡ | 1.97" | **`390 × 450`** | 0.87 | Rect | API 4.2 • `R=86 px` |
| 24 | **Bip Max** | 1 cỡ | 2.07" | **`432 × 514`** | 0.84 | Rect | API 4.4 • `R=106 px` |
| 25 | **Cheetah 2 Pro** | 1 cỡ | 1.32" | **`466 × 466`** | 1.00 | Round | API 4.3 |
| 26 | **Cheetah 2 Ultra** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.3 |
| 27 | **T-Rex 3 Pro** | 44mm / 48mm | 1.32" / 1.50" | **`466 × 466`** / **`480 × 480`** | 1.00 | Round | API 4.2 (4 phím cứng) |
| 28 | **T-Rex Ultra 2** | 1 cỡ | 1.50" | **`480 × 480`** | 1.00 | Round | API 4.2 (4 phím cứng) |
| 29 | **T-Rex Dual Solar** | 1 cỡ | 1.32" | **`466 × 466`** | 1.00 | Round | API 4.2+ |

> **Phát hiện ở Amazfit:** 14 model chỉ quy về **4 độ phân giải**: Round **`466 × 466`** và **`480 × 480`** (chỉ lệch nhau **3%!**), Rect **`390 × 450`** (`W/H = 0.87`) và **`432 × 514`** (`W/H = 0.84`).

---

#### C. XIAOMI (9 Model — 100% Xiaomi Vela `.rpk`, đã bổ sung Smart Band 9 Pro & Smart Band 10 Pro theo nhu cầu thực tế VN)

| # | Model mục tiêu | Biến thể | Đường chéo (inch) | Độ phân giải `W × H` (px) | Tỉ lệ `W/H` | Hình dáng | Lưu ý |
| :-: | :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| 30 | **Smart Band 9** | 1 cỡ | 1.62" | **`192 × 490`** | 0.39 | **Capsule** | Hẹp nhất trong danh sách (`top/bot inset ≥ 48px`; gói `capsule.rpk`) |
| 31 | **Smart Band 10** | 1 cỡ | 1.72" | **`212 × 520`** | 0.41 | **Capsule** | 1.500 nits (`top/bot inset ≥ 53px`; gói `capsule.rpk`) |
| 32 | **Smart Band 11** | 1 cỡ | 1.72" | **`212 × 520`** | 0.41 | **Capsule** | 2.000 nits (`capsule.rpk`; bản Band 11 Active TFT `172×320` không nằm trong list chuẩn) |
| 33 | **Redmi Watch 6** | 1 cỡ | 2.07" | **`432 × 514`** | 0.84 | **Rect** | Trùng khớp độ phân giải với Amazfit Bip Max (`watch.rpk`) |
| 34 | **Watch S4** | 47mm / 41mm | 1.43" / 1.32" | **`466 × 466`** | 1.00 | **Round** | Trùng khớp chuẩn Round Huawei/Amazfit (`watch.rpk`) |
| 35 | **Watch S5** | 46mm / 41mm | 1.48" / 1.32" | **`480 × 480`** / **`466 × 466`** | 1.00 | **Round** | Model Vela duy nhất có BLE & Haptic đa xung native (`watch.rpk`) |
| 36 | **Smart Band 8 Pro** | *(Chỉ Android)* | 1.74" | **`336 × 480`** | 0.70 | **Rect (thuôn)** | Thuôn hơn Watch Fit (`0.70` vs `0.85`), dùng gói siêu nhẹ **`band-pro.rpk`** |
| 37 | **Smart Band 9 Pro** | **iOS & Android** | 1.74" | **`336 × 480`** | 0.70 | **Rect (thuôn)** | 336 PPI, 60 Hz, 1.200 nits, HyperOS 2 / Vela; **bắt buộc dùng gói riêng `band-pro.rpk` + `Vela Safe-Boot`** chống OOM reboot lúc bấm mở! |
| 38 | **Smart Band 10 Pro** *(M2552B1)* | **iOS & Android** | 1.74" | **`336 × 480`** | 0.70 | **Rect (thuôn)** | 336 PPI, 60 Hz, 2.000 nits peak (1.500 nits HBM); chạy BLE V2 ổn định trên **cả iOS & Android** (`cobanov/freeband`; dùng **`band-pro.rpk`**) |

*(Tham chiếu thêm **Garmin Connect IQ** cho v1.1: Round AMOLED phổ biến `416 × 416` [Venu 2/3S, FR 265, Fenix 7S/8 43mm], `454 × 454` [Venu 3, FR 965, Fenix 8 47/51mm], `390 × 390` [FR 165, Vivoactive 5]; Round MIP `240–280 px`; Rect `320 × 360` [Venu Sq 2]; Monochrome `176 × 176` [Instinct 2]; và **Wear OS** cho v1.2: Samsung Galaxy Watch 4/5/6/7 Round `432–480 px`).*

---

### 2.2. Tổng kết Gom cụm Độ phân giải (38 Model → Vẫn chỉ 7 Độ phân giải & 3 Khuôn Gốc + 1 Khuôn Xoay ngang!)

Nhìn vào toàn bộ 38 model sau khi khảo sát (kể cả khi bổ sung Smart Band 9 Pro & Smart Band 10 Pro), mức độ phân mảnh thực tế **vẫn không tăng thêm bất kỳ độ phân giải mới nào**:

| Khuôn Responsive (Layout Archetype) | Số model phủ được | Tập độ phân giải thực tế | Độ chênh tỉ lệ khung hình | Kết luận thiết kế |
| :--- | :---: | :--- | :---: | :--- |
| **1. `ROUND` (Mặt tròn)** | **23 / 38** *(60,5%)* | `466 × 466` (15 máy) • `480 × 480` (8 máy) | **`1.00`** *(chênh đúng 3%!)* | **1 layout Round duy nhất** scale tuyến tính từ chuẩn `466px` — gần như pixel-perfect trên cả 23 mẫu! |
| **2. `RECT` (Chữ nhật bo góc)** | **12 / 38** *(31,6%)* | `408 × 480` (5) • `390 × 450` (2) • `432 × 514` (2) • `336 × 480` (3: Band 8 Pro, Band 9 Pro & Band 10 Pro) | **`0.84 – 0.87`** *(3 mẫu Band Pro `0.70`)* | **1 layout Rect Split-View duy nhất** dùng trục dọc `%` + `cornerSafeInset` tự co theo bán kính bo góc `R`! |
| **3. `CAPSULE` (Viên nhộng hẹp)** | **3 / 38** *(7,9%)* | `192 × 490` (1) • `212 × 520` (2) | **`0.39 – 0.41`** *(chênh ~10%)* | **1 layout Capsule Vertical Stack duy nhất** scale từ chuẩn `212px`, tự tính `top/bottomInset = 0.25 × W`! |

---

## PHẦN 3: KIẾN TRÚC "RESPONSIVE WATCH UI" — 1 THIẾT KẾ CHẠY MỌI MÀN HÌNH (NHƯ WEB RESPONSIVE)

Để đạt đúng triết lý **"1 thiết kế Responsive — tương thích toàn bộ 36+ model cũ lẫn model mới ra mắt năm 2027 mà không phải sửa code tay"**, không thể dùng tọa độ pixel cứng (`x: 120, y: 210`). Hệ thống UI đồng hồ phải được tổ chức theo **4 cơ chế giống hệt Responsive Web (Breakpoints + Fluid Units + Safe-Area Math + Design Tokens)**:

### 3.1. Cơ chế 1: Breakpoints theo Hình học & Tỉ lệ (KHÔNG viết `if (model == "GT 5")`)

Tại lúc Watch App khởi chạy, hàm `resolveArchetype(W, H, shape)` phân loại tự động bất kỳ đồng hồ nào (kể cả model chưa từng ra mắt!):

```text
aspect = W / H
if (orientation == "landscape_mount" && shape != "circle") -> ARCHETYPE_LANDSCAPE_MOUNT  // 490×192, 520×212, 480×408, 514×432
else if (shape == "circle" || shape == "round")            -> ARCHETYPE_ROUND
else if (shape == "pill-shaped" || aspect < 0.60)          -> ARCHETYPE_CAPSULE
else if (aspect < 0.78)                                    -> ARCHETYPE_RECT_NARROW      // Band 8 Pro, Band 9 Pro & Band 10 Pro (0.70)
else                                                       -> ARCHETYPE_RECT             // Fit 3-5, Bip 6/Max, RW6
```

#### Chế độ Xoay Toàn cục (`0° / 90° / 180° / 270°`) — Cổ tay Cầm lái, Ghi-đông Xe máy & Vô-lăng Ô tô (`ARCHETYPE_LANDSCAPE_MOUNT`)
*Kịch bản thực tế cực được yêu thích tại Việt Nam: người đi xe máy **xoay ngang 90° ngay trên cổ tay trái lúc cầm tay lái** (cẳng tay đặt ngang tự nhiên), hoặc gắn cố định Xiaomi Smart Band 9/10/11 (`490×192` / `520×212`) lên ghi-đông xe máy / **vô-lăng ô tô**, hay xoay ngang các mẫu màn chữ nhật (`Band 10 Pro / Band 8 Pro 480×336`, `Watch Fit 480×408`, `Redmi Watch 6 514×432`).*
- **Nguyên tắc Xoay ở Tầng Gốc (Root-Layer Uniform Rotation):** Cờ xoay `0° / 90° / 180° / 270°` được đặt ở tầng container gốc của Watch App nên **áp dụng đồng bộ cho CẢ 4 kiểu giao diện (`Bản đồ trực quan`, `Mũi tên tối giản`, `3D Lane HUD`, `Sport Cockpit`)** — không bao giờ xảy ra lỗi xoay được Bản đồ nhưng không xoay được Sport Cockpit!
- **Bố cục 3 cột trên Capsule ngang (`42% Trái | 32% Giữa | 26% Phải`):**
  - **Cột Trái (`42%` — nền ĐẶC hoàn toàn `#0A111D` / `#0F172A`, KHÔNG phủ gradient mờ đè lên chữ bản đồ bên dưới, chừa bo bán nguyệt `capInset`):** Mũi tên lớn + Khoảng cách cực đậm (`8.2 km` / `1.3 km` / `140 m`) + Tên đường + ETA rõ nét tuyệt đối.
  - **Cột Giữa (`32%` — Ô Partial Map Viewport `148×172 px`):** Gửi 1 khung ảnh đầu tiên, đóng băng `0 B/s` nếu đoạn thẳng `> 800 m` (chống OOM/reboot 150 km), mở cập nhật `3–5s` khi vào vùng `< 500 m` trước ngã rẽ.
  - **Cột Phải (`26%` — khóa chặt `capInset` đầu bán nguyệt phải để không cắt chữ/biển số):** Biển giới hạn tốc độ (viền đỏ đậm xác minh / viền xám nét đứt tham khảo TT 31) + vòng tròn tốc độ GPS Doppler.
- **Bố cục Bản đồ rộng + Thanh đáy trên Rect ngang (`Band 10 Pro / Band 8 Pro / Watch Fit / RW6`):** Phần trên (`72%`) hiện Bản đồ trực quan rộng (hỗ trợ **Auto Day/Night Map Theme**) + cụm biển tốc độ/tốc độ thực góc trái + camera cảnh báo góc phải; phần đáy (`28%`) là thanh nền đen cố định gồm `Mũi tên + Khoảng cách + Tên đường` + **thanh 3 nút nhỏ chuyển chế độ (`[Map | Mũi tên | Bước rẽ]`)** (tự ẩn khi chạy nhanh / Rain Lock).
- **Chế độ Dọc trên Mi Band 9/10/11 (`CAPSULE`):** Mở mặc định tùy chọn **Bản đồ trực quan Partial Viewport (`176×200 px`, 1,2–2,5 KB PNG, giải mã chỉ ~110–140 KiB RAM)** bên cạnh chế độ **Mũi tên lớn tiết kiệm pin** và **`Sport Cockpit`**, chuyển đổi 1 chạm qua thanh 3 nút đáy hoặc Trang phụ 2!

### 3.2. Cơ chế 2: Hệ đơn vị Co giãn Động (`vw`, `vh`, `rem`-style Fluid Scaling + `clamp`)

Thay vì hardcode font `68px` hay icon `130px`, mọi kích thước được tính từ **1 file Design Token JSON chung (`design-tokens/watch-ui.json`)** qua hàm chuẩn hóa:

$$s = \frac{W}{W_{\text{ref}}}, \qquad \text{val}(x) = \text{clamp}\!\left(x_{\min},\; \text{round}(x \cdot s),\; x_{\max}\right)$$

* Trong đó $W_{\text{ref}}$ là chiều rộng chuẩn của từng khuôn:
  * `ROUND`: $W_{\text{ref}} = 466$ → trên `480×480` hệ số $s = 1.03$; trên Garmin `416×416` hệ số $s = 0.89$; trên Garmin `260×260` hệ số $s = 0.56$.
  * `RECT`: $W_{\text{ref}} = 408$ → trên `390×450` ($s = 0.96$), `432×514` ($s = 1.06$), `336×480` ($s = 0.82$).
  * `CAPSULE`: $W_{\text{ref}} = 212$ → trên Band 9 `192×490` ($s = 0.91$), Band 10/11 `212×520` ($s = 1.00$).
* **Tác dụng của `clamp(min, val, max)`:** Ngăn chữ bị quá nhỏ không đọc được khi đang chạy xe trên màn bé (như Band 9 hoặc Garmin 260px) và ngăn tràn viền trên màn lớn (`480×480`, `432×514`).

### 3.3. Cơ chế 3: Công thức Vùng An toàn Tự động (Safe-Area Geometry Engine)

Đây là điểm làm cho **mọi màn hình tròn, bo góc sâu hay viên nhộng không bao giờ bị cắt chữ hay mất góc**:

1. **Với `ROUND` (Đường kính $D = \min(W, H)$, bán kính $R = D/2$):**
   Tại bất kỳ vị trí dọc $y$ nào so với cạnh trên, bề rộng dây cung an toàn được tính tự động:
   $$W_{\text{safe}}(y) = 2\sqrt{\max\!\left(0,\; R^2 - (y - R)^2\right)} - 2 \cdot \text{pad}$$
   - Ví dụ trên `466×466` ($\text{pad} = 16\text{ px}$):
     - Dòng giờ + biển tốc độ ở $y = 48\text{ px}$ → `maxWidth ≈ 265 px` (căn giữa).
     - Vùng mũi tên + khoảng cách ở tâm ($y = 180..290\text{ px}$) → `maxWidth ≈ 420 px`.
     - Dòng tên đường ở $y = 355\text{ px}$ → `maxWidth ≈ 360 px`; dòng tốc độ/ETA ở $y = 412\text{ px}$ → `maxWidth ≈ 270 px`.
2. **Với `RECT` (Chiều rộng $W$, chiều cao $H$, bán kính bo góc $R_c$):**
   - Vùng sát đỉnh và sát đáy chịu ảnh hưởng góc bo tròn: $\text{cornerInset} = \lceil 0.293 \cdot R_c \rceil + 6\text{ px}$ (ví dụ Bip Max `R=106` → thụt lề ngang ở hàng trên cùng & dưới cùng `38 px`; Bip 6 `R=86` → `32 px`; Watch Fit `R≈68` → `26 px`).
   - Vùng giữa (Canvas Radar / Micro-Bitmap) dùng toàn chiều ngang `W - 12 px`.
3. **Với `CAPSULE` (Màn siêu hẹp bo bán nguyệt 2 đầu):**
   - $\text{capInset} = \lceil 0.25 \cdot W \rceil$ (`48 px` cho Band 9 `192×490`; `53 px` cho Band 10/11 `212×520`).
   - Chiều cao hữu dụng $H_{\text{safe}} = H - 2 \cdot \text{capInset}$ chia theo tỷ lệ phần trăm cố định (Top Status `12%` → Big Arrow `38%` → Distance & Progress Bar `20%` → Street Name `18%` → Speed/ETA `12%`).

### 3.4. Cơ chế 4: Thiết kế Giao diện Phản hồi (Responsive UI) trên Từng SDK Thực tế

Vì 4 hãng đồng hồ dùng 4 công nghệ UI khác nhau, ta dùng **1 kho Design Tokens + 1 bộ Icon SVG nguồn duy nhất** ở cấp Monorepo, sau đó sinh tự động cấu hình/tài nguyên cho từng SDK:

```text
design-tokens/
├── tokens.json                 # Màu ngữ nghĩa, tỉ lệ layout, font scale, clamp rules
├── icons-svg/                  # 16 mũi tên rẽ + 6 icon cảnh báo (1 bộ SVG vector nguồn)
└── build-assets.mjs            # Script tự động sinh:
                                #  • PNG chuẩn 3 size bucket (144px / 128px / 76px) + 48px alert
                                #  • File constants cho JS (Zepp/Vela/Huawei Lite), ArkTS, Monkey C
                                #  • Bitmap font VN (.fnt+.png) từ font mở OFL-1.1 cho Garmin
```

Cách triển khai Responsive chuẩn xác trong từng nền tảng (đã đối chiếu tài liệu SDK):

| Nền tảng Watch | Cách chạy "1 App Responsive cho mọi máy trong hãng" | Điểm cần lưu ý kỹ thuật |
| :--- | :--- | :--- |
| **1. Xiaomi Vela (`.rpk`)** | Hỗ trợ mạnh nhất gần giống Web: dùng **CSS Media Queries Level 4** `@media (shape: circle)`, `@media (shape: rect)`, `@media (shape: pill-shaped)` + `@media (width <= 200)` kết hợp `device.getInfo()` (`screenWidth, screenHeight, screenShape`; bắt buộc xin quyền `hapjs.permission.DEVICE_INFO`) và `manifest.json` (`deviceTypeList: ["watch"]`, `designWidth: 192 / 336 / 466`). | Dùng **1 codebase `watches/xiaomi-vela/`** với **`conditional-compilation-webpack-plugin` + `cross-env` + `--enable-jsc`** xuất tự động 3 gói `.rpk` theo bậc RAM (`capsule.rpk` cho Band 9–11, **`band-pro.rpk` cho Band 8 Pro/9 Pro/10 Pro** với `DPR=2.1` & trần Partial Viewport `≤ 220×220`, và `watch.rpk` cho S4/S5/RW6) + luật `Vela Safe-Boot < 50 ms` chống OOM reboot lúc bấm mở! |
| **2. Huawei Lite Wearable (GT 4–7 & Fit 3–5)** | **1 codebase `shared/` ES5.1** đóng gói chuẩn AppGallery thành **1 App Pack (`.app`) chứa 2 thin entry HAP** (`entry-round`: `circle` / `"466*466"` và `entry-rect`: `rect` / **`"408*480"`**) build bằng **DevEco Studio 3.1 (`apiVersion.compatible: 6`)**. Khi `onInit()`, gọi `@system.device.getInfo()` đọc `screenShape, windowWidth, windowHeight` → chạy hàm `computeLayout(W, H, shape)` gán toàn bộ `width/height/fontSize/padding` vào `data` binding. | **Không dùng CSS phức tạp hay margin âm** (Lite Wearable không hỗ trợ); tính sẵn tọa độ hộp trong JS ES5 một lần duy nhất lúc `onInit()` nên tốn ~0 ms CPU lúc đang chạy xe; cấm sinh `compileSdkVersion` / `60101024` từ DevEco 6.x (gây `Error 40/47`). |
| **3. Huawei Full HarmonyOS (Watch 5/6)** | **1 app ArkTS duy nhất** dùng đơn vị mật độ `vp` (`px2vp(display.getDefaultDisplaySync().width)`) + ArkUI `Flex` / `Stack` / `Canvas`. | Sẵn sàng mở rộng nếu Huawei ra mắt dòng Watch Fit chạy HarmonyOS NEXT trong tương lai. |
| **4. Amazfit (Zepp OS 4.2–5.0)** | **1 app `.zab` duy nhất** cho cả 14 mẫu! Trong `app.json` khai báo `targets` cho 4 nhóm (`r-480`, `r-466`, `s-390`, `s-432`), dùng `getDeviceInfo()` (`width, height, screenShape`) + hàm `px()` tự scale theo `designWidth`, tự chọn bộ style `roundLayout` hoặc `rectLayout` lúc tạo page. | Nhớ đặt `line-height ≥ 125%` cho toàn bộ text tiếng Việt (`Noto Sans`) để không bị cắt dấu mũ trên mọi độ phân giải. |
| **5. Garmin (Connect IQ)** | **1 app `.iq` duy nhất**! Trong `onLayout(dc)` đọc `dc.getWidth()`, `dc.getHeight()`, `System.getDeviceSettings().screenShape` và `totalMemory` → chạy `LayoutMetrics.compute(w, h, shape)` tính toàn bộ tọa độ theo tỷ lệ `%` rồi vẽ bằng `dc.drawText` / `dc.drawLine`. | Dùng `monkey.jungle` để chỉ nhúng bitmap font tiếng Việt 134 ký tự (`.fnt+.png`) trên máy RAM `≥ 256 KB`; máy `64–128 KB` tự bật cờ `CAP_VN_UTF8_NATIVE = 0` trong gói `0x01 Handshake` để điện thoại gửi chữ bỏ dấu. |

---

### 3.5. Nguyên lý Ngữ nghĩa Màu sắc & 5 Quy tắc Công thái học Đọc Nhanh (`< 0,8s`)

Tất cả các khuôn màn hình (`ROUND`, `RECT`, `CAPSULE`) đều dùng chung **1 bảng trạng thái màu toàn cục** để người lái xe máy liếc mắt là hiểu ngay dưới nắng 12h trưa:

| Trạng thái lái xe | Nền / Viền chủ đạo | Chữ & Icon chính | Hành vi đặc biệt trên cổ tay |
| :--- | :--- | :--- | :--- |
| **Đi bình thường (> 200m)** | `#000000` (OLED True Black) | Trắng `#FFFFFF` + Xanh Cyan `#00E5FF` | Giữ màn hình tối giản, tiết kiệm 60–70% pin AMOLED; nét vẽ tối thiểu `4–6 px` chống rung tay lái. |
| **Chuẩn bị rẽ (50m – 200m)** | Viền/Banner Vàng Hổ phách `#FFB300` | Số mét đen/trắng tương phản cao | Tự đánh thức màn hình + 1 xung rung nhẹ + thanh tiến độ thu dần theo từng mét (nội suy 4–5 Hz bằng chữ số thẳng hàng *Tabular Numerals*). |
| **Rẽ ngay (< 50m)** | Viền/Banner Xanh lá `#00E676` | Mũi tên cực đại + huy hiệu rẽ kép (`Sau: ↱`) nếu khúc rẽ kế < 100m | Rung mã hướng rẽ (Trái = 2 xung ngắn, Phải = 1 xung dài, Quay đầu = 3 xung dồn). |
| **Khẩn cấp (Camera AI / Đèn đỏ < 300m / Quá tốc độ)** | **Đỏ tươi `#FF1744`** (viền dày hoặc Overlay đỏ 45% đỉnh) | Biểu tượng Camera to + Khoảng cách + Biển giới hạn tốc độ | Chiếm quyền ưu tiên hiển thị tức thì + 2 xung rung mạnh kéo dài. |
| **Watchdog mất kết nối (> 10s)** | Đỏ đậm nhấp nháy | *"MẤT KẾT NỐI ĐIỆN THOẠI"* | Ngừng nội suy đếm mét giả + 4 xung rung cực ngắn cảnh báo. |

*(Lưu ý tối ưu chuỗi tên đường từ phía điện thoại trước khi đẩy xuống `UWP-NAV`: tự động tách bỏ mã OSM nối dấu chấm phẩy & bỏ mã xuyên Á thừa như **`CT.01; QL.1; AH1` → `CT.01`** hoặc **`QL.1A`**; đồng thời rút gọn tiền tố thừa `"Đường "` / `"Phố "` → bỏ, `"Quốc lộ "` → `"QL."`, `"Nguyễn "` → `"Ng."` khi vượt quá độ rộng hiển thị của `DeviceCapabilities.screen_w` để 100% tên đường đọc trọn gọn sạch trong 1–2 dòng trên mọi màn hình!)*

---

## PHẦN 4: TỔNG HỢP & CHUYỂN SANG MASTER DESIGN SPEC v1

Tài liệu này cùng 2 báo cáo lõi trước đó và bản **Mockup Tương tác Responsive 1:1** đã phủ kín toàn bộ nền tảng kỹ thuật, thị trường và trải nghiệm thực tế ngoài đường tại Việt Nam:
1. Lõi bản đồ, định tuyến xe máy VN, GNSS không trễ & FinOps: [research-vietnam-navigation-core-best-suite.md](research-vietnam-navigation-core-best-suite.md)
2. Giao thức 4 hãng đồng hồ RTOS, License Audit & `UWP-NAV v1` (`0x01`–`0x06`): [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md)
3. Thị trường VN, 6 trụ cột Full Tính năng, Billing/Non-GMS Resilience, Khảo sát **38 model** & Responsive Watch UI: **tài liệu này**.
4. **Master Design Spec v1 (Tài liệu Kiến trúc & Đặc tả Chốt để duyệt trước khi lập kế hoạch triển khai):** [design-spec-v1.md](design-spec-v1.md).
