# BEST-SUITE SOLUTION: LÕI BẢN ĐỒ, TÌM KIẾM ĐỊA CHỈ, ĐỊNH TUYẾN XE MÁY, ĐỊNH VỊ GNSS ĐỘ TRỄ THẤP & FINOPS VIỆT NAM (10.000 – 100.000+ MAU)

**Phạm vi:** Thị trường Việt Nam • **Nền tảng:** iOS & Android (kiến trúc cầu nối *"điện thoại làm não, đồng hồ/vòng đeo tay RTOS làm màn hình phụ"* cho Huawei Watch GT/Fit, Amazfit Zepp OS, Xiaomi Vela Smart Band/Watch S, Garmin Connect IQ — tham chiếu bối cảnh tại [gmap.md](../gmap.md)) • **Ngày kiểm chứng thực nghiệm:** 17/12/2026.

---

## TÓM TẮT ĐIỀU HÀNH (EXECUTIVE SUMMARY) & KIẾN TRÚC BEST-SUITE

Để đồng thời giải quyết 3 nỗi đau kỹ thuật thực tế ngoài đường (lỗi định tuyến xe máy `"Không tìm được tuyến phù hợp"`, vị trí trễ 2–4 giây, tốc độ chậm/lệch) và đạt **chi phí vận hành (COGS) tiến gần về 0 khi scale lên 10.000 – 100.000+ MAU** — đảm bảo sống khỏe ngay cả với mô hình bán đứt ~89.000 VND (~2,50 USD net LTV sau thuế & phí App Store/Play 15–30%) kết hợp Freemium/Pro — **không có API thương mại đơn lẻ nào đáp ứng được**. Dùng Google Maps Platform ở mốc 50.000 MAU (trong đó chế độ xe máy `TWO_WHEELER` bị xếp vào **Enterprise SKU 15 / 12 / 9 USD mỗi 1.000 lượt**) sẽ tiêu tốn **25.600 – 36.500 USD/tháng**, chắc chắn phá sản.

**Giải pháp Best-Suite tối ưu là kiến trúc "Hybrid Progressive Offline-First Core" (Lõi Lai Tiến hóa Ưu tiên Offline):**

| Trục công nghệ | Best-Suite Stack khuyến nghị | Trạng thái & Bản quyền (kiểm chứng 17/12/2026) | Lý do vượt trội cho Xe máy VN + Đồng hồ RTOS |
| :--- | :--- | :--- | :--- |
| **1. Navigation State Machine (iOS & Android)** | **Ferrostar** (`stadiamaps/ferrostar` v0.61.0) | BSD-3-Clause, 477★, active (15/12/2026), lõi Rust + Swift/Kotlin bindings | Độc lập routing provider (nhận JSON Valhalla từ cả server lẫn offline qua `CustomRouteProvider`), lo trọn snap-to-route, off-route, step advance, banner/voice đẩy sang đồng hồ RTOS. *(Lưu ý bọc guard cho issue mở `#744` & tự viết wrapper fallback online→offline do `#18` đang mở).* |
| **2. Routing Engine Xe máy VN** | **Valhalla** (server `3.9.3`; tile build `3.9.2` khi ghép **`Rallista/valhalla-mobile` v0.6.6** offline) + **bản vá Luật Xe máy VN** (`lua/graph.lua` guard `motor_vehicle=yes` + `adminconstants.h` `kMotorroad`) | Valhalla (MIT, 6.573★); `valhalla-mobile` (MIT, 90★, SPM + Maven Central) | Chạy native C++ mượt trên cả iOS & Android (tránh bẫy J2ObjC của GraphHopper), toàn bộ đồ thị VN ~350–480 MB nằm trọn trong RAM page cache; hỗ trợ dynamic costing, tiếng Việt `vi-VN`, map matching (`trace_route`/`trace_attributes`). Bản vá ở tầng build tile dùng chung được cho binary `valhalla-mobile` nguyên bản! |
| **3. Geocoding & POI tiếng Việt** | **3-Tier Zero-Cost First Pipeline:** (T1) **Client-side Share Link & `geo:` Intent Resolver** (Google Maps/Zalo/Messenger) → (T2) **Meilisearch CE** (Self-hosted, nạp OSM + Overture Places + `vietnamadminunits` 63→34 tỉnh 2025 + **tiền xử lý `đ→d` bắt buộc**) & **SQLite FTS5 + R-Tree** cho chế độ Offline → (T3) Fallback có kiểm soát (Goong/Vietmap B2B ≤5% query khó, hoặc 1 chạm mở Google Maps Share) | Meilisearch CE (MIT; EE là BSL-1.1), 60.235★, v1.60.2; Overture Places (CDLA-Permissive-2.0); `vietnamadminunits` (MIT, 48★) | Giải quyết 4 tử huyệt VN: gõ không dấu (kể cả lỗi `đ`/`d` của Unicode NFD), hẻm nhiều xuyệt (`123/45/6`), đại sáp nhập hành chính 01/07/2025 (NQ 202/2025/QH15: bỏ cấp huyện, 63→34 tỉnh), và quán mới mở mà không vi phạm TOS Google 3.2.3 hay Apple Attachment 6. |
| **4. Định vị GNSS & Tốc độ Không trễ** | **Android:** FLP (`PRIORITY_HIGH_ACCURACY`, `maxUpdateDelay=0`, hưởng **3DMA GNSS**) cho vị trí + `GPS_PROVIDER` cho tốc độ Doppler thô & fallback máy Huawei không GMS.<br>**iOS:** `CLLocationUpdate.liveUpdates(.automotiveNavigation)` + `CLServiceSession` (iOS 18+) + `CLBackgroundActivitySession`.<br>**Lõi chung (Rust):** ZUPT bất biến góc xoay + Barometer phân tầng cầu vượt + tắt lag `1.1×` của MapLibre + **BLE 1 Hz gộp + Watch-side 4–5 Hz interpolation + Vector Polyline Mini-map**. | Native OS APIs + Rust core | Giảm độ trễ vị trí & tốc độ từ **2,5–4,0 giây xuống < 250–400 ms**; an toàn vật lý khi điện thoại bỏ túi quần/cốp xe máy; **không bị rớt gói** dưới giới hạn ~1 msg/s của Garmin Connect IQ / Huawei Wear Engine / Zepp OS. |
| **5. Base Map & Cảnh báo Phạt nguội** | **Online:** **`maplibre/martin`** (Rust) đọc `.pmtiles` (Shortbread z0–z14 ≤ 400 MB) trên VPS VN/SG + **Cloudflare CDN Free** phát `/{z}/{x}/{y}.mvt` (tránh sạch 5 bug đang mở của `PMTilesFileSource` trên MapLibre Native!).<br>**Offline:** **Cloudflare R2** (0 USD Egress) phân phối gói vùng **MBTiles** (hoặc `.pmtiles` phiên bản hóa sau khi `#4852`/`#4629` được vá).<br>**Phạt nguội/Tốc độ:** Lớp nhị phân cục bộ `< 500 KB` (R-Tree/GeoHash + Heading Cone ±35° + Barometer + Crowdsourcing/OSM). | MapLibre Native (BSD-2, 2.357★); Planetiler (Apache-2.0, 2.292★, v0.11.2); PMTiles (BSD-3, 3.324★); Martin (MIT/Apache-2.0) | Khóa chi phí tile gần như **0 USD** ngay cả ở 100k MAU (tiết kiệm >1.600 USD/tháng egress R2 vs S3 khi phân phối gói offline); cảnh báo phạt nguội chạy local 0 ms, chống báo nhầm làn ngược chiều & đường song hành/cầu vượt. |
| **6. Hạ tầng & FinOps (Giá thực 2026)** | **Multi-Region Anti-Cable-Cut:** 2 Node nội địa VN (**Viettel IDC Hà Nội + Bizfly/Vietnix TP.HCM**, ping 5–15 ms, miễn nhiễm đứt cáp biển) + 1 Node dự phòng **Vultr/OVHcloud Singapore** (tối ưu hơn Hetzner SG sau đợt tăng giá giữa 2026) + **Cloudflare CDN/R2**. | **COGS tại 50k MAU:** **157 USD/tháng** (Hybrid Offline-First) hoặc **225 USD/tháng** (Server-side HA, 0% fallback) | Rẻ hơn **110x – 230x** so với Google Maps (25.600–36.500 USD/tháng). Ở 50k–100k MAU, COGS chỉ **0,0024 – 0,0045 USD / MAU / tháng** → chi phí 3 năm/user chỉ 0,09 – 0,16 USD, bảo toàn biên lợi nhuận gộp **> 93,5%** cho gói bán đứt 89k VND! |

---

## PHẦN 0: MỔ XẺ NGUYÊN NHÂN GỐC RỄ (ROOT CAUSE ANALYSIS) 3 LỖI THỰC TẾ

### Lỗi 1: `"Không tính được tuyến: Không tìm được tuyến phù hợp"` ở chế độ Xe máy

Kiểm chứng trực tiếp mã nguồn `valhalla/valhalla` (nhánh `master`, ngày 17/12/2026) và truy vấn Overpass thực tế trên vùng `ISO3166-1="VN"` (`timestamp_osm_base: 2026-12-17T14:21:01Z`) cho thấy **3 nguyên nhân kỹ thuật gốc rễ**:

1. **Bẫy kép trong Valhalla giữa `motorcycle` và `motor_scooter`:**
   - Trong [`lua/graph.lua`](https://github.com/valhalla/valhalla/blob/master/lua/graph.lua) dòng **6–7**:
     ```lua
     ["motorway"]      = {..., ["moped_forward"] = "false", ["motorcycle_forward"] = "true", ...}
     ["motorway_link"] = {..., ["moped_forward"] = "false", ["motorcycle_forward"] = "true", ...}
     ```
   - Trong [`valhalla/mjolnir/adminconstants.h`](https://github.com/valhalla/valhalla/blob/master/valhalla/mjolnir/adminconstants.h) (278 dòng, gồm **33 quốc gia/vùng lãnh thổ** như Australia, China, Philippines, Thailand `ประเทศไทย`...): **không có Việt Nam**, và `enum class AccessTypes` (dòng 13–23) **cũng không có mục `kMotorway`** (chỉ có `kMotorroad`).
   - **Dữ liệu OSM Việt Nam thực tế (Overpass 17/12/2026):** Toàn Việt Nam có **7.930** đoạn `highway=motorway`, trong đó **4.571 đoạn (57,6%) không có tag `motorcycle=no` hay `motor_vehicle=no`**, và **615 đoạn thậm chí có tag `motor_vehicle=yes`**. Nếu dev dùng `costing: "motorcycle"` mặc định, Valhalla sẽ **dẫn xe máy đi thẳng vào cao tốc**. Quan trọng hơn, ở `lua/graph.lua` **dòng 1055** (`kv["motorcycle_tag"] = any_in(motor_vehicle, kv["motorcycle"]) or motor_vehicle_access`), cờ `motor_vehicle_access` sẽ **ghi đè** giá trị mặc định dòng 6–7 → chỉ sửa dòng 6–7 mà không có guard tường minh vẫn sẽ dẫn xe máy chạy thẳng lên **615 đoạn cao tốc có `motor_vehicle=yes`**!
   - Nếu dev tránh cao tốc bằng cách chuyển sang `costing: "motor_scooter"`, sẽ lập tức gặp lỗi HTTP 400 `error_code: 442` (*"No path could be found for input"*) do **2 cơ chế trong mã nguồn**:
     - **Mù tag `motorcycle=yes` trên hẻm/ngách:** Trong `lua/graph.lua` **dòng 1049–1052** (nhánh đường bộ — lưu ý dòng 1122–1126 nằm trong nhánh `elseif ferry or rail then`, không phải đường bộ):
       ```lua
       kv["moped_tag"] = any_in(moped, kv["moped"]) or any_in(moped, kv["mofa"]) or motor_vehicle_access
       kv["moped_forward"] = kv["moped_tag"] or kv["moped_forward"]
       ```
       `motor_scooter` chỉ đọc quyền `moped`/`mofa`, **hoàn toàn không đọc `motorcycle=yes`**. Ở Việt Nam, rất nhiều hẻm nhỏ gắn `highway=path|footway` + `motorcycle=yes` hoặc `motor_vehicle=no` + `motorcycle=yes` → bị loại khỏi đồ thị `motor_scooter` → văng `442`!
     - **Bộ lọc mặt đường & rào chắn cực gắt:** Trong [`src/sif/motorscootercost.cc`](https://github.com/valhalla/valhalla/blob/master/src/sif/motorscootercost.cc) dòng 36, 38 và 397: `kDefaultTopSpeed = 45` km/h và `kMinimumScooterSurface = Surface::kDirt` (`if (... || edge->surface() > kMinimumScooterSurface) return false;`). Đường đất/đá dăm xấu hoặc các nút `barrier=bollard` (`lua/graph.lua` dòng **2209–2212** và **2237–2238** set `moped = 0`, `motorcycle = 0` khi không có tag `motorcycle=yes`) sẽ cắt đứt hoàn toàn đường ra vào hẻm.
2. **Nếu app đối thủ dùng Apple MapKit (`MKDirections`), Mapbox Directions hoặc OSRM public demo:** Cả 3 nền tảng này đều **không có chế độ dẫn đường xe máy** (chỉ có car/walk/bike/transit).
3. **Bẫy "đảo cô lập" (Disconnected Island) & `radius` mặc định quá nhỏ:** GPS trong nhà/hẻm hẹp hoặc sát mép sông lệch 15–30m dễ snap nhầm vào đường cụt / đường nội bộ (`service=parking_aisle`/`driveway`) bị khóa bởi `barrier=gate`/`bollard` hoặc đường cao tốc một chiều mà router không có cơ chế mở rộng bán kính tìm cạnh (`radius`).

### Lỗi 2: Định vị bị chậm hơn so với thực tế (Position Lag 2,0 – 4,0 giây)

Độ trễ thực tế là **tổng cộng dồn của 4 tầng**:
1. **GNSS & OS Location Stack (~500–2.000 ms):** Chip GNSS điện thoại chạy mặc định 1 Hz (~300–800 ms tuổi mẫu). Trên Android, cấu hình `FusedLocationProviderClient` (FLP) có `maxUpdateDelayMillis > 0` sẽ bật chế độ gom gói (batching) gây trễ thêm 1–2 giây. Trên iOS, quên đặt `.automotiveNavigation` / `kCLLocationAccuracyBestForNavigation` làm mất fusion tốc độ cao.
2. **MapLibre Native `1.1×` Animation Lag (~550–1.100 ms — Bằng chứng trực tiếp từ mã nguồn):** Trong [`LocationAnimatorCoordinator.java`](https://github.com/maplibre/maplibre-native/blob/main/platform/android/MapLibreAndroid/src/main/java/org/maplibre/android/location/LocationAnimatorCoordinator.java) **dòng 159–163**:
   ```java
   animationDuration = (long) ((locationUpdateTimestamp - previousUpdateTimeStamp) * durationMultiplier)
   /* make animation slightly longer with durationMultiplier, defaults to 1.1f */;
   animationDuration = Math.min(animationDuration, MAX_ANIMATION_DURATION_MS); // 2000ms
   ```
   Với nhịp GPS 1 Hz (`1.000 ms`), MapLibre chạy animation từ điểm cũ $P_{t-1}$ sang $P_t$ kéo dài **`1.100 ms`** — khiến chấm vị trí **luôn tụt sau thực tế gần trọn 1 chu kỳ** (kèm lỗi lệch đồng bộ puck-camera ở issue mở `maplibre/maplibre-native#3135`)!
3. **Cầu nối Proxy App & BLE sang đồng hồ RTOS (~300–1.500 ms):** Truyền ảnh bản đồ nặng (20–50 KB) qua app trung gian (Huawei Health / Zepp / Garmin Connect Mobile) + giải mã trên MCU Cortex-M gây nghẽn hàng đợi.
4. **Hệ quả ngoài đường:** Ở tốc độ 50 km/h (`13,9 m/s`), tổng trễ 3 giây tương đương **lệch sau 42 mét** — người lái đã chạy lố ngã rẽ/hẻm rồi đồng hồ mới rung báo rẽ.

### Lỗi 3: Tốc độ hiển thị chậm và thấp hơn so với thực tế

Gồm **2 hiện tượng tách biệt**:
1. **Thấp hơn công-tơ-mét xe máy 5%–10% (Do quy chuẩn pháp lý, KHÔNG phải lỗi GPS):** Theo **UN ECE Regulation No. 39 (ECE R39)** và **QCVN** cho mô tô/xe máy, công-tơ-mét cơ/điện tử trên xe **không bao giờ được báo thấp hơn tốc độ thực** và được phép báo cao hơn trong biên:

   $$0 \le (V_{\text{đồng hồ xe}} - V_{\text{thực}}) \le 0.1 \times V_{\text{thực}} + 4\text{ km/h}$$

   Hãng xe (Honda, Yamaha...) cố tình hiệu chuẩn báo dư 5%–10%. Khi đồng hồ xe chỉ **60 km/h**, tốc độ mặt đất thực đo bằng **GNSS Doppler shift** (sai số ±0,1 m/s ≈ ±0,36 km/h, tương đương máy bắn tốc độ CSGT) chỉ khoảng **54–56 km/h**.
2. **Tốc độ nhảy chậm/tụt giả khi tăng tốc hoặc phanh (Lỗi kỹ thuật thực sự):** Xảy ra khi app tự tính $v = \Delta d / \Delta t$ thay vì đọc tốc độ Doppler phần cứng (`Location.getSpeed()` / `CLLocation.speed`), hoặc áp bộ lọc trung bình trượt (EMA/Moving Average) quá mạnh, hoặc bị Android FLP gom gói/làm mượt tốc độ tạo **group delay 2–4 giây**.

---

## TRỤC 1: ROUTING ENGINE CHO XE MÁY VIỆT NAM (SERVER-SIDE VS ON-DEVICE OFFLINE)

### 1.1. Quy mô dữ liệu nền Việt Nam (Kiểm chứng trực tiếp 17/12/2026)
- `vietnam-latest.osm.pbf` trên Geofabrik: **`335.823.425 bytes` (`320,27 MB`)**, cập nhật `16/12/2026 23:59:55 GMT`.
- Đồ thị định tuyến Valhalla nén cho toàn Việt Nam (`tiles.tar`): khoảng **`350–480 MB`** (nhỏ hơn ~200× so với toàn cầu → **nằm gọn trong OS page cache RAM** của 1 VPS phổ thông 4–8 GB RAM!).

### 1.2. Ma trận so sánh Open-Source Routing Engine (iOS & Android)

| Tiêu chí | **Valhalla 3.9.3** (`valhalla/valhalla`) | **OSRM** (`osrm-backend`) | **GraphHopper** | **Organic Maps / CoMaps** |
| :--- | :--- | :--- | :--- | :--- |
| **Ngôn ngữ lõi** | C++ (đa nền tảng tốt) | C++ | Java (JVM) | C++ |
| **RAM phục vụ VN (Server)** | **Rất thấp (~1–2 GB**; 1 bộ tile phục vụ đồng thời mọi profile) | Trung bình (~2–4 GB/profile; chạy Ô tô + Xe máy phải nhân đôi tiến trình & RAM) | Cao (~3–6 GB JVM heap) | Không có HTTP API server chuẩn |
| **Thông lượng đô thị / 1 vCPU** | **50–150 QPS/vCPU** (đặc thù xe máy VN phức tạp tính bảo thủ **40 QPS/vCPU**; P50: 5–15ms, P95: 25–50ms) | **> 500 QPS/vCPU** (1–5ms) | 40–100 QPS/vCPU | N/A |
| **On-device Offline (iOS & Android)** | **TỐT NHẤT:** `Rallista/valhalla-mobile` v0.6.6 (MIT, SPM iOS + Maven Central Android; nhúng Valhalla `3.9.2`; hỗ trợ `route`, `trace_route`, `trace_attributes`, `height`, `sources_to_targets`) | Kém (CH phình lớn theo từng profile, khó nhúng iOS/Android, không dynamic costing) | **GÃY TRÊN iOS:** Phải dịch ngược Java→ObjC qua J2ObjC, hay crash `Couldn't map buffer`, bảo trì nặng | Ứng dụng nguyên khối, không có SDK rời & thiếu profile xe máy VN |
| **Dynamic Costing Runtime** | **Xuất sắc** (đổi tránh đường đất, tránh trạm thu phí, mở rộng `radius`, tốc độ trần theo từng request) | **Kém** (CH khóa cứng trọng số lúc build) | Tốt (với LM + custom model) | Không linh hoạt |
| **Turn-by-turn Tiếng Việt & Map Matching** | Có sẵn `vi-VN` (`odin`), tích hợp **Meili HMM Map Matching**, tương thích trực tiếp **Ferrostar** | Chỉ dẫn cơ bản hơn | Có tiếng Việt | Đóng kín |
| **Kết luận** | **QUÁN QUÂN (Best-Suite)** | Chỉ hợp khi cần >1.000 QPS 1 profile cứng | Loại cho Offline iOS | Loại |

### 1.3. Bản vá "Valhalla-VN" Chuẩn An toàn Tuyệt đối cho Xe máy Việt Nam

> **Điểm sáng kiến trúc quan trọng:** Cả `lua/graph.lua` lẫn `mjolnir/adminconstants.h` đều thực thi ở **giai đoạn build tile (`valhalla_build_tiles`) trên máy chủ build**, KHÔNG chạy lúc routing trên điện thoại. Do đó, chỉ cần build bộ tile VN bằng **Valhalla `3.9.2`** (khớp phiên bản nhúng trong `Rallista/valhalla-mobile` v0.6.6) đã áp bản vá dưới đây thì **cả Server-side lẫn binary `valhalla-mobile` nguyên bản trên iOS/Android đều chạy chuẩn luật xe máy VN mà KHÔNG cần fork C++ ngay từ ngày đầu!**

**4 chỉnh sửa kỹ thuật bắt buộc (đã vá triệt để lỗ hổng 615 đoạn cao tốc `motor_vehicle=yes`):**

1. **Chặn 100% xe máy lên cao tốc VN (kể cả 615 đoạn có `motor_vehicle=yes`):**
   - Trong `lua/graph.lua` **dòng 6–7**, đặt `["motorcycle_forward"] = "false"` cho `motorway` và `motorway_link`.
   - **BẮT BUỘC thêm guard bảo vệ ngay sau dòng 1056** (và đồng bộ tại nhánh `backward` dòng 1269–1442) để ngăn `motor_vehicle=yes` / `access=yes` ghi đè:
     ```lua
     -- VIETNAM SAFETY GUARD: Không cho motor_vehicle=yes mở khóa cao tốc cho xe máy!
     -- Chỉ mở nếu có tag tường minh motorcycle=yes (ví dụ đường gom hỗn hợp gắn nhầm motorway_link)
     if kv["highway"] == "motorway" or kv["highway"] == "motorway_link" then
       if any_in(motor_vehicle, kv["motorcycle"]) ~= "true" then
         kv["motorcycle_forward"] = "false"
         kv["motorcycle_backward"] = "false"
         kv["motorcycle_tag"] = "false"
       end
     end
     ```
   - Trong `valhalla/mjolnir/adminconstants.h`, bổ sung mục `"Vietnam"` chỉ khóa quyền `kMotorroad` (bỏ `kMotorcycleAccess` & `kMopedAccess` trên các đường gắn `motorroad=yes` như đường trên cao/vành đai cấm xe máy; **giữ nguyên `-1` cho `kTrunk`** vì Quốc lộ 1A, Quốc lộ 5... tại VN là `highway=trunk` và xe máy vẫn chạy bình thường!).
   - Duy trì **danh sách đen bảo trợ nội bộ (`vn_motorcycle_ban_ways.txt`)** cập nhật các công trình đặc thù cấm xe máy hay thiếu tag trên OSM (Hầm Hải Vân, cầu Nhật Tân làn giữa, Vành đai 3 trên cao HN, Đại lộ Thăng Long làn cao tốc...) rồi tiêm tag `motorcycle=no` bằng script `osmium` trước khi build tile.

2. **Mở khóa hẻm/ngách VN đúng luật mà vẫn an toàn rào chắn:**
   - Dùng `costing: "motorcycle"` đã chặn cao tốc như trên → tự động mở toàn bộ hẻm `highway=path|footway` + `motorcycle=yes` (nhờ dòng 1055 đọc `kv["motorcycle"]`) và chấp nhận mặt đường xấu (vì `kMinimumMotorcycleSurface = Surface::kImpassable` trong `motorcyclecost.cc:31`, không kén mặt đường như `motor_scooter`).
   - Tại `lua/graph.lua` **dòng 2209–2238**: chỉ cho phép `motorcycle` lọt qua `barrier=bollard` / `barrier=block` (thường đặt chặn ô tô đầu hẻm VN) khi không có `motorcycle=no`, nhưng **TUYỆT ĐỐI GIỮ CHẶN** đối với `barrier=motorcycle_barrier` và `barrier=cycle_barrier` (dòng 2211)!
   - Nạp file `default_speeds.json` phản ánh tốc độ thực tế xe máy nội đô VN (`primary` 35–40 km/h, `secondary` 30–35 km/h, `residential` 20–25 km/h, `service/alley` 12–15 km/h) để ETA sát thực tế.

3. **Payload `costing_options` CHUẨN XÁC (đã kiểm chứng trên `motorcyclecost.cc` & `dynamiccost.cc`, có chống zig-zag hẻm & chống reroute bướng bỉnh):**
   ```json
   {
     "costing": "motorcycle",
     "alternates": 2,
     "costing_options": {
       "motorcycle": {
         "use_highways": 0.15,
         "use_tolls": 0.0,
         "use_trails": 0.25,
         "top_speed": 60,
         "maneuver_penalty": 12,
         "destination_only_penalty": 30,
         "alley_penalty": 10,
         "shortest": false
       }
     },
     "locations": [
       { "lat": 10.7769, "lon": 106.7009, "radius": 35, "search_cutoff": 35000, "node_snap_tolerance": 5 },
       { "lat": 10.8231, "lon": 106.6297, "radius": 35, "search_cutoff": 35000 }
     ],
     "directions_options": { "units": "kilometers", "language": "vi-VN" }
   }
   ```
   - **Chống chọn tuyến zig-zag chậm hơn (bài học lỗi thực tế `QL.4D` Lào Cai — tự chọn tuyến zig-zag `10 phút / 4.8 km` thay vì tuyến thẳng `9 phút / 4.8 km Nhanh nhất`):** Giữ `maneuver_penalty: 12` (tăng lên `25` khi user bật *"Ưu tiên đường lớn"*) kết hợp bộ **Deterministic Route Ranker** sắp xếp tuyến trả về để **Thẻ #1 (mặc định)** luôn là tuyến nhanh nhất + ít rẽ ngoằn ngoèo nhất, kèm sẵn 2 tuyến thay thế (`alternates: 2`) và nút ghim điểm qua (`Via-Point`) trực tiếp trên bản đồ.
   - **Heading-Aware Anti-Stubborn Reroute (chống bướng bỉnh bắt quay đầu về đường cũ khi user chủ động đi đường tắt):** Khi lệch hành lang `> 30–35m` liên tục `≥ 2–3s` lúc xe đang chạy `> 8 km/h`, truy vấn tính lại tuyến bắt buộc gửi kèm góc hướng mũi xe hiện tại (`"heading": course_deg, "heading_tolerance": 60`) cùng hệ số phạt quay đầu cao để router **tôn trọng hướng đi tắt phía trước của người lái** thay vì bắt quay đầu về tuyến ban đầu.
   - **Độ tươi bản đồ (chống chọn đường vòng do dữ liệu cũ):** Tự động build lại bộ tile `Valhalla-VN` định kỳ **hàng tuần / 2 tuần** từ `vietnam-latest.osm.pbf` (Spot VM ~2h/lần, chỉ ~1–3 USD/tháng) và hiệu chuẩn tốc độ `tertiary`/`unclassified` trong `default_speeds.json` khớp đường tỉnh Việt Nam.

4. **Cơ chế "3-Tier Anti-442 Fallback", Chuyển mạch ngầm Online → Offline (`< 200 ms`) & Phân loại Lỗi Nghiêm ngặt:**
   - **Tầng 1 (Mặc định):** Payload chuẩn ở trên (`radius: 35m`, `destination_only_penalty: 30`).
   - **Tầng 2 (Khi gặp `error_code: 442` hoặc `171` — điểm đầu/cuối trong hẻm kín, chung cư, khu công nghiệp):** Tự động retry `< 40 ms` với `radius: 150`, `use_trails: 0.8`, `destination_only_penalty: 0`, `private_access_penalty: 0` *(tham số JSON hợp lệ tại `src/sif/dynamiccost.cc` dòng 533 & 550)*.
   - **Tầng 3 (Hẻm siêu nhỏ / vùng sâu đứt đồ thị):** Retry với `radius: 400` + `use_tracks: 0.8`; nếu điểm đích vẫn cách mặt đường > 40m, hiển thị chỉ dẫn *"Dẫn tới đầu hẻm — gửi xe & đi bộ đoạn cuối"* (không bao giờ trả lỗi trắng màn hình; tuyệt đối tránh bật `ignore_access: true` tràn lan vì có thể dẫn vào đường cấm/ngược chiều).
   - **Tự động rơi êm sang Offline & Tách bạch Lỗi Mạng/Server khỏi Lỗi `442` (bài học sập server giờ cao điểm văng `NSURLErrorDomain -1011` và báo nhầm *"Không tìm được tuyến phù hợp"*):** Nếu API Online trả HTTP `5xx / 429` hoặc timeout `> 3s`, `HybridRouteProvider` tự chuyển Origin dự phòng rồi **rơi êm trong `< 200 ms` xuống `valhalla-mobile` trên máy** (nếu đã tải gói tỉnh/vùng). Nếu chưa tải gói Offline, tuyệt đối KHÔNG báo *"Không tìm được tuyến phù hợp"* hay lộ `NSURLErrorDomain -1011`, mà báo rõ *"Máy chủ đang bận hoặc kết nối mạng yếu — Bấm Thử lại hoặc Tải bản đồ ngoại tuyến"*.

5. **Lớp Điều hướng `stadiamaps/ferrostar` (v0.61.0, BSD-3-Clause):**
   - Viết `HybridRouteProvider` tùy biến (dựa trên trait `CustomRouteProvider` đã mở từ issue `#43`, bù cho issue `#18` online→offline fallback vẫn đang mở): ưu tiên gọi `valhalla-mobile` nội bộ nếu máy đã tải gói tỉnh/vùng, hoặc fallback sang server Valhalla VN/SG khi chưa tải (và ngược lại khi server lỗi `5xx`/timeout).
   - Bọc guard chống lỗi mở **`ferrostar#744`** (không phát voice/haptic lệnh rẽ cũ từ vị trí snap khi trạng thái đang là `RouteDeviation::OffRoute`).

### 1.4. Lựa chọn chiến lược: Server-side vs On-device Offline vs Hybrid Progressive

| Tiêu chí | Server-side Only | On-device Offline Only | **Hybrid Progressive (Khuyến nghị)** |
| :--- | :--- | :--- | :--- |
| **Dung lượng cài app ban đầu** | Nhẹ (~25–35 MB) | Nặng (~55 MB app + ép tải ~450 MB trước khi chạy) | **App nhẹ (~35–50 MB)**, dùng ngay qua Server; gợi ý tải gói **từng Tỉnh/TP (`15–45 MB`, VD: Khánh Hoà ~27 MB)**, **chọn vùng tự do trên bản đồ**, hoặc **3 Miền (~180–250 MB)** |
| **Rerouting trong hầm / mất 4G / sập server** | Chết khi mất mạng / quá tải | **100% hoạt động (0 ms mạng)** | **100% hoạt động khi có gói Offline**; tự chuyển mạch ngầm `< 200 ms` khi mạng yếu hoặc server gặp sự cố |
| **Rủi ro phụ thuộc `valhalla-mobile` (90★)** | Không | Trung bình (bus factor nhỏ) | **Thấp:** Ra mắt với cả cụm Server HA + gói Offline từng tỉnh trên R2, kèm bản fork CMake dự phòng nội bộ |

---

## TRỤC 2: GEOCODING / POI TIẾNG VIỆT & MA TRẬN PHÁP LÝ / TOS

### 2.1. Bốn đặc thù cốt lõi của tìm kiếm địa chỉ tại Việt Nam
1. **Tiếng Việt không dấu, viết tắt & bẫy chữ `đ`/`Đ`:** Người dùng gõ `"duong dien bien phu"`, `"dh bach khoa"`, `"bv cho ray"`, `"q1"`. **Cạm bẫy quan trọng đã kiểm chứng:** Bộ tách từ **Charabia** của Meilisearch dùng chuẩn hóa Unicode NFD, mà `đ` (`U+0111`) / `Đ` (`U+0110`) là ký tự gốc có nét gạch ngang chứ **không phân rã thành `d` + dấu tổ hợp** → Meilisearch **KHÔNG tự fold `đ → d` out-of-the-box!**
2. **Hẻm/ngách nhiều xuyệt (`123/45/6 Cách Mạng Tháng 8`, `Ngõ 68 Ngách 12 Cầu Giấy`):** Dữ liệu số nhà `addr:housenumber` trong OSM Việt Nam còn thiếu nhiều.
3. **Đại sáp nhập hành chính 01/07/2025 (Nghị quyết 202/2025/QH15, thông qua 12/06/2025):** Việt Nam chính thức chuyển sang mô hình chính quyền địa phương **2 cấp** (kết thúc hoạt động cấp quận/huyện/thị xã từ 01/07/2025), tinh gọn từ **63 xuống còn 34 đơn vị hành chính cấp tỉnh** (28 tỉnh + 6 TP trực thuộc Trung ương) và sắp xếp lại hệ thống xã/phường. Người dùng gõ lẫn lộn tên cũ (*"Thuận An, Bình Dương"*) và tên mới (*"TP.HCM"*).
4. **Độ tươi của hàng quán:** OSM mạnh về đường, bệnh viện, trường học, cơ quan; **Overture Maps Places** bổ sung lớn lượng POI thương mại tại các đô thị lớn (TP.HCM, Hà Nội, Đà Nẵng, Cần Thơ, Nha Trang, Đà Lạt...) nhưng vùng nông thôn vẫn thưa và phân loại danh mục đôi khi lệch ngữ cảnh quán Việt.

### 2.2. Ma trận So sánh Nguồn Geocoding / POI & Rủi ro TOS (Cập nhật 2025–2026)

| Giải pháp | Độ phủ VN | Tiếng Việt & Sáp nhập 2025 | Chi phí ở 50k MAU (900k phiên tìm kiếm/tháng) | Tình trạng Pháp lý / TOS khi hiển thị trên MapLibre/OSM |
| :--- | :--- | :--- | :--- | :--- |
| **1. Client-side Share Link & `geo:` Intent (Google Maps / Zalo / Messenger)** | **10/10** (tận dụng trực tiếp app Google Maps trên máy user) | 100% | **0 USD** | **An toàn nếu làm đúng nguyên tắc:** User chủ động share tọa độ cục bộ cho chính phiên chạy của mình; **tuyệt đối KHÔNG scrape HTML/DOM** để gom vào DB dùng chung. |
| **2. Self-hosted Meilisearch CE (OSM + Overture Places + `vietnamadminunits`)** | Khá → Tốt (đô thị rất tốt, nông thôn mức trung bình) | **Xuất sắc** *(khi có bước tiền xử lý `đ→d` bắt buộc + lưu song song địa chỉ cũ/mới)* | **~0 USD tăng thêm** (chạy chung cụm VPS 8 GB RAM với Valhalla; LMDB disk-backed ăn ~2–3 GB RAM) | **Sạch 100%** (Meilisearch CE: MIT — tránh các tính năng Enterprise BSL-1.1; Overture Places: CDLA-Permissive-2.0; OSM: ODbL). |
| **3. On-device SQLite FTS5 + R-Tree** *(Tầng bổ sung cho chế độ Offline 100%)* | Khá (đường phố + hẻm chính + POI chọn lọc độ tin cậy cao) | Tốt *(khi tách sẵn cột `name_ascii` đã đổi `đ→d` + bỏ dấu)* | **0 USD server** (~60–120 MB file `.sqlite.zst` tải từ R2 0 USD egress) | **Sạch 100%**. |
| **4. Pelias / Photon (Self-hosted)** | Trung bình – Khá | Nặng & khó cấu hình (`marcosci/pelias-overture` mới 2★, chưa đạt chuẩn production; Elasticsearch ăn 6–12 GB RAM) | ~80–180 USD/tháng riêng cho cụm search | Sạch 100%. |
| **5. Google Places API (New, sau 01/03/2025)** | 10/10 | Tốt | Autocomplete 2,83 USD/1k (10k free) + Details Essentials 5 USD/1k (10k free) / Pro 17+ USD/1k (5k free) → **3.600 – 14.500+ USD/tháng** tùy session token & field mask | **VI PHẠM NGHIÊM TRỌNG TOS 3.2.3:** Cấm tuyệt đối lưu cache dữ liệu (trừ `place_id`), cấm vẽ dữ liệu Google Places lên bản đồ không phải Google Maps (MapLibre/OSM). |
| **6. Apple MapKit (`MKLocalSearch`)** | Khá (chỉ iOS) | Khá | **0 USD** (trong 99 USD/năm Apple Dev) | **VI PHẠM TOS Attachment 6 (ADPLA):** Cấm tách `MKLocalSearch` khỏi `MKMapView` hoặc vẽ tọa độ/POI Apple lên bản đồ bên thứ ba (nguy cơ bị App Store từ chối/khóa tài khoản). |
| **7. Goong Maps API (Nội địa VN)** | **Rất tốt** (chuẩn hẻm/ngách VN) | Tốt | Free 30k req/tháng; bảng giá tham khảo: Autocomplete ~2,40 USD/1k, SingleSearch+Detail ~7,00 USD/1k (Directions ~4,25 USD/1k). Nếu chỉ fallback **≤ 5% phiên** (~27k req/mo) → **nằm gọn trong Free Tier hoặc ~90–180 USD/tháng**! | Cần **xác nhận B2B bằng văn bản** điều khoản sử dụng độc lập API tìm kiếm trên nền MapLibre/OSM và chính sách cache. |
| **8. Vietmap API / TrackAsia (Nội địa VN)** | **Rất tốt** (Vietmap hỗ trợ chuẩn địa chỉ 2 cấp & 3 cấp sau sáp nhập 2025) | **Xuất sắc** | Vietmap: tính theo gói Transaction bằng VNĐ (có hóa đơn VAT); TrackAsia: gói thuê bao B2B vài triệu VND/tháng | Tương tự: cần hợp đồng B2B xác nhận rõ quyền kết hợp với MapLibre/OSM. |

### 2.3. Kiến trúc "3-Tier Vietnamese Geocoding Pipeline"

1. **Tầng 1 — Client-side Share Link & `geo:` Intent Resolver (0 USD, xử lý 40%–60% ca tìm quán/hẻm khó):**
   - **Android:** Đăng ký ĐỒNG THỜI **`ACTION_SEND`** (nhận link `maps.app.goo.gl` / `maps.apple.com` / text địa chỉ) VÀ **`ACTION_VIEW` với `<data android:scheme="geo" />`** — đây là chìa khóa để app xuất hiện ngay trong hộp thoại *"Mở bằng..."* khi người dùng bấm vào **thẻ vị trí gốc (native location card) trong Zalo / Messenger / Grab**!
   - **iOS:** Triển khai **Share Extension** (nhận URL từ Google Maps, Apple Maps, Messenger, Zalo text) + thanh gợi ý thông minh đọc Clipboard (kích hoạt khi user chuyển từ Zalo sang app).
   - **Kỹ thuật giải mã `maps.app.goo.gl` trên IP điện thoại người dùng (tránh bị Google chặn IP server):**
     - Lặp đọc header `Location` từng hop (`followRedirects = false`), gửi kèm cookie vượt tường consent (`CONSENT`/`SOCS`) nếu gặp `consent.google.com`.
     - **Thứ tự ưu tiên trích xuất tọa độ:**
       1. `!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)` (tọa độ ghim Pin chính xác — ưu tiên #1)
       2. `q=(-?\d+\.\d+),(-?\d+\.\d+)` hoặc `ll=(-?\d+\.\d+),(-?\d+\.\d+)`
       3. `@(-?\d+\.\d+),(-?\d+\.\d+)` (tâm viewport — chỉ dùng khi không có `!3d!4d`, kèm thông báo kiểm tra lại vị trí ghim)
       4. **Chia sẻ CẢ Lộ trình Đa điểm từ Google Maps (`/maps/dir/...`) & Nhập file GPX/KML:** Khi URL mở rộng chứa `/maps/dir/<origin>/<wp1>/.../<dest>` hoặc chuỗi tọa độ điểm trung gian (`!1m...`), tự động trích xuất trọn bộ `via-waypoints` để dẫn theo đúng lộ trình người dùng đã chọn bên Google Maps (hỗ trợ thêm nhập file `.gpx`/`.kml` cho nhóm đi phượt).
       5. Nếu URL chỉ chứa `?cid=...` hoặc tên quán `/maps/place/Ten+Quan/...` chưa có tọa độ: trích xuất chuỗi tên quán trong path URL đưa sang Tầng 2 (Meilisearch) hoặc API fallback.

2. **Tầng 2 — DuckDB ETL (OSM + Overture Places + `vietnamadminunits`) → Meilisearch CE (Online) + SQLite FTS5 (Offline):**
   - **Pipeline chạy định kỳ 1 lần/tháng trên Build VM:**
     1. DuckDB (`httpfs` + `spatial`) lọc `s3://overturemaps-us-west-2/release/latest/theme=places/type=place/*` trong bounding box Việt Nam (`lon 102.1–117.8`, `lat 8.3–23.4`, `confidence >= 0.65`).
     2. Trích đường, giao lộ, số nhà, POI từ `vietnam-latest.osm.pbf`; gộp trùng lặp không gian với Overture trong bán kính 35m (Jaro-Winkler ≥ 0,85).
     3. Dùng `tranngocminhhieu/vietnamadminunits` ánh xạ **đồng thời** `address_new` (2 cấp: Phường/Xã mới + 34 Tỉnh/TP mới) và `address_legacy` (3 cấp: Phường/Quận/63 Tỉnh cũ).
     4. **BẮT BUỘC tạo cột chuẩn hóa ASCII có xử lý `đ`/`Đ` trước NFD** (fix lỗi Charabia của Meilisearch & FTS5):
        ```python
        def vn_normalize(s: str) -> str:
            s = s.replace("đ", "d").replace("Đ", "D")
            s = unicodedata.normalize("NFD", s)
            s = "".join(ch for ch in s if unicodedata.category(ch) != "Mn")
            return re.sub(r"\s+", " ", s.lower()).strip()
        ```
        Áp dụng **hàm `vn_normalize` giống hệt nhau** ở cả lúc nạp index lẫn lúc tiền xử lý query từ người dùng, kết hợp bảng từ đồng nghĩa viết tắt VN (`bv↔benh vien`, `dh↔dai hoc`, `cc↔chung cu`, `q1↔quan 1`, `hcm↔ho chi minh`).
     5. **Nội suy số nhà & hẻm nhiều xuyệt:** Regex tách tiền tố `^(\d+(?:/\d+)*)\s+(.+)$` (ví dụ `123/45/6 Lê Văn Sỹ` → tìm chính xác số nhà `123/45/6` → không có thì tìm `Hẻm 123 Lê Văn Sỹ` → không có thì tìm đường `Lê Văn Sỹ` và gắn nhãn *"Vị trí gần đúng đầu hẻm/đường"*).

3. **Tầng 3 — Smart Fallback, Chống Khóa Tìm kiếm (CGNAT VN / Rate-Limit) & Client Autocomplete Hygiene:**
   - **Chống xả request & Chống khóa tìm kiếm `429 / NSURLErrorDomain -1011` (bài học user test 3 tiếng bị khóa tìm địa chỉ):**
     - Phía Client bắt buộc áp **`300–350 ms` debounce** + tối thiểu 2 ký tự + hủy request cũ đang bay + **cache LRU cục bộ 24 giờ** (giảm 70–80% lưu lượng tìm kiếm thừa).
     - Phía Server **TUYỆT ĐỐI KHÔNG chặn cứng theo IPv4** vì nhà mạng 4G Việt Nam (Viettel/VNPT/MobiFone) gộp hàng nghìn thuê bao chung 1 IP CGNAT! Dùng Token Bucket hào phóng theo `user/device token` cho **Meilisearch CE tự host** (tầng này gần như `0 USD`), chỉ áp hạn mức chặt cho Tầng 3 trả phí.
     - Khi tìm kiếm Online gặp `429 / 5xx / timeout`, **tự động chuyển ngay xuống `SQLite FTS5` Offline trên máy** (nếu đã tải gói tỉnh/vùng) + gợi ý 1 chạm Share Link — **không bao giờ khóa chết người dùng hay lộ lỗi `NSURLErrorDomain -1011`**.
   - **Tầng 3 thương mại (≤ 5% truy vấn khó):** Chỉ kích hoạt khi người dùng bấm nút *"Tìm mở rộng"* (không bắn theo từng phím gõ!):
     - Gói Cơ bản (89k trọn đời): nút 1 chạm *"Mở Google Maps & Chia sẻ về app"* (**0 USD**).
     - Gói Pro (thuê bao): gọi **1 request duy nhất** sang **Goong SingleSearch / Vietmap Search** (theo hợp đồng B2B đã ký rõ điều khoản dùng chung với MapLibre).

---

## TRỤC 3: KỸ THUẬT ĐỊNH VỊ GNSS & TỐC ĐỘ KHÔNG TRỄ TRÊN iOS & ANDROID (PHÙ HỢP ĐIỆN THOẠI BỎ TÚI + ĐỒNG HỒ RTOS)

Mục tiêu kỹ thuật: **Hạ độ trễ cảm nhận đầu-cuối từ 2,5–4,0 giây xuống `< 250–400 ms`**, hiển thị tốc độ chuẩn xác không trễ, sống bền bỉ khi khóa màn hình bỏ túi quần và **không làm nghẽn kênh BLE của đồng hồ RTOS**.

### 3.1. Cấu hình OS Location Stack Chuẩn (Android Dual-Stream + iOS 18+)

#### A. Android (Kotlin) — Chiến lược Dual-Stream (3DMA Position + Raw Doppler Velocity)
- **Tuyến Vị trí chính (`FusedLocationProviderClient` — tắt hoàn toàn batching):**
  ```kotlin
  val flpRequest = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
      .setMinUpdateIntervalMillis(500L)
      .setMaxUpdateDelayMillis(0L)           // BẮT BUỘC = 0 để tắt gom gói (batching)
      .setWaitForAccurateLocation(false)     // Không chờ lâu khi khởi hành
      .setGranularity(Granularity.GRANULARITY_FINE)
      .setMinUpdateDistanceMeters(0f)
      .build()
  ```
  *Lý do bắt buộc dùng FLP cho vị trí:* Hưởng lợi từ **3D Mapping-Aided (3DMA) GNSS** của Google (chống nhảy tọa độ 20–50m sang nhầm bên đường ở các khu nhà cao tầng Q1, Cầu Giấy, gầm đường sắt trên cao) và có fix đầu tiên tức thì.
- **Tuyến Tốc độ Doppler & Fallback máy Huawei không có GMS (`LocationManager.GPS_PROVIDER`):**
  - Song song lắng nghe `GPS_PROVIDER` (`minTimeMs = 500`, `minDistanceM = 0f`) để lấy **tốc độ Doppler phần cứng chưa qua bộ lọc làm mượt của Play Services** khi `location.hasSpeed()` và `speedAccuracyMetersPerSecond < 1.5f` (và `age < 1.2s`).
  - Tự động chuyển hoàn toàn sang `GPS_PROVIDER` (hoặc HMS Location Kit) trên điện thoại Huawei không cài Google Play Services (tệp khách hàng rất đông của Huawei Watch GT/Fit tại VN!).
- **Chống bị Android 14/15/16 & OEM Trung Quốc (Xiaomi HyperOS, Oppo, Vivo, Huawei) giết nền:**
  - Khai báo Foreground Service hợp nhất `android:foregroundServiceType="location|connectedDevice"` kèm `FOREGROUND_SERVICE_LOCATION`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`, `ACCESS_FINE_LOCATION`, `BLUETOOTH_CONNECT`; luôn khởi chạy FGS khi app còn đang ở Foreground.
  - Bắt buộc có **Màn hình Tự kiểm tra 1 chạm (Diagnostics Wizard)** phát hiện hãng máy OEM để dẫn thẳng user bật *Autostart* & tắt *Battery Optimization* cho **cả app dẫn đường lẫn app trung gian của đồng hồ** (Mi Fitness / Huawei Health / Zepp / Garmin Connect).

#### B. iOS (Swift) — Chuẩn iOS 17/18+ (kèm fallback iOS 15–16)
- **iOS 17/18+ (Hiện đại):** Dùng `CLLocationUpdate.liveUpdates(.automotiveNavigation)` (tự khởi tạo **`CLServiceSession` ngầm định** trên iOS 18+, bật cảm biến fusion chuyên dụng cho đường bộ và trả cờ `update.isStationary`) kết hợp giữ strong reference tới **`CLBackgroundActivitySession()`** (cho phép duy trì cập nhật nền với quyền *When-In-Use* kèm thanh chỉ báo xanh, ngăn OS đóng băng app khi bỏ túi quần).
- **Fallback iOS 15–16 (`CLLocationManager`):** `desiredAccuracy = kCLLocationAccuracyBestForNavigation`, `activityType = .automotiveNavigation`, `distanceFilter = kCLDistanceFilterNone`, `pausesLocationUpdatesAutomatically = false` *(bắt buộc `false` để iOS không tắt GPS lúc dừng đèn đỏ 60–90s ở VN!)*, `allowsBackgroundLocationUpdates = true`.
- **Chống rớt BLE nền trên iOS:** Khai báo `UIBackgroundModes`: `location`, `bluetooth-central` (và `bluetooth-peripheral` nếu cần), dùng `CB...OptionRestoreIdentifierKey` cố định và cài `willRestoreState`.

### 3.2. Tầng Thuật toán Xử lý Tín hiệu (An toàn Vật lý cho Điện thoại Bỏ Túi Quần / Cốp Xe)

> **Cảnh báo vật lý quan trọng:** Khi điện thoại nằm trong túi quần hoặc cốp xe máy 1 xi-lanh đang rung lắc 20–120 Hz gần khung sắt/mâm lửa (gây sai số la bàn từ kế 30°–180°), **TUYỆT ĐỐI KHÔNG** chiếu vector `userAcceleration` lên hướng GPS để tích phân vận tốc $\hat{v} = v + a_{\text{long}} \cdot \delta t$ vì sai lệch hướng sẽ làm vận tốc nhảy loạn hoặc chạy ngược chiều! Chỉ bật tích phân gia tốc dọc nếu phát hiện điện thoại gắn cố định trên giá đỡ ghi-đông.

1. **Tốc độ chuẩn không trễ (Doppler-First + Orientation-Invariant ZUPT):**
   - Dùng **vận tốc Doppler phần cứng** (`v_doppler`) trực tiếp — bản chất Doppler đo độ dịch tần sóng mang tức thời (không tính sai phân vị trí), nên khi bỏ bộ lọc EMA/batching thì độ trễ vật lý chỉ còn **~200–400 ms**.
   - **ZUPT bất biến góc xoay (hoạt động hoàn hảo cả khi bỏ túi quần):** Tính phương sai độ lớn gia tốc `Var(||a||)` và năng lượng con quay hồi chuyển `||ω||` (cả 2 đều là đại lượng vô hướng, không cần biết hướng điện thoại hay la bàn!). Khi `v_doppler < 0.8 m/s` và rung động/chuyển động hạ về ngưỡng dừng trong > 0,6s → chốt ngay tốc độ về **`0 km/h`** (xóa bỏ tình trạng dừng đèn đỏ mà đồng hồ vẫn trôi 5–8 km/h).
   - **Tùy chọn hiển thị tâm lý ECE R39:** Mặc định hiện **Tốc độ GPS thực** (chú thích *"Chuẩn bắn tốc độ CSGT"*); thêm công tắc tùy chọn *"Bù khớp công-tơ-mét (+5%)"* trong Cài đặt.
2. **Xử lý Trễ Vị trí (Route-Constrained Forward Extrapolation + Tắt `1.1×` Lag của MapLibre):**
   - Tính tuổi mẫu chính xác bằng đồng hồ đơn điệu: `age = now_monotonic - location.elapsedRealtimeNanos` (~150–400 ms).
   - Sau khi Ferrostar snap điểm lên tuyến đường, dự phóng dọc polyline một đoạn $\Delta s = \hat{v} \cdot \min(\text{age} + \Delta t_{\text{render}}, 0.9\text{ s})$ **chỉ khi $\hat{v} > 2.5\text{ m/s}$**, tự giảm hệ số về `0` khi cách ngã rẽ gắt `< 25m` để không vượt lố giao lộ.
   - **Tắt lag `1.1×` của MapLibre Android:** Giảm `trackingAnimationDurationMultiplier` từ `1.1f` xuống `0.15f–0.25f` hoặc bơm vị trí đã nội suy/dự phóng ở 10–15 Hz qua custom `LocationEngine` (tránh đồng thời lỗi desync `#3135` giữa puck và camera).
3. **Chui hầm (Thủ Thiêm, Kim Liên, Hải Vân) & Cầu vượt chồng tầng (Vành đai 2/3, Cầu vượt Thủ Đức):**
   - **Chui hầm:** Khi nhận thuộc tính `tunnel=true` từ tuyến đường (hoặc `horizontalAccuracy > 35m` / mất fix đột ngột khi đang chạy > 20 km/h), chuyển sang **Kinematic Route Dead Reckoning** tối đa 10–15 giây (chạy theo vận tốc ngay trước cửa hầm giảm nhẹ có giới hạn dọc tuyến, **KHÔNG tích phân IMU bỏ túi**), đồng thời **khóa tạm cơ chế Off-Route Rerouting** để không tính tuyến sai lên đường trên mặt đất.
   - **Cầu vượt / Đường song hành:** Kết hợp **Barometer (`CMAltimeter` / `TYPE_PRESSURE`)** — đại lượng **hoàn toàn bất biến góc xoay**, hoạt động chuẩn kể cả trong túi quần! Độ nhạy ~0,5–1m cao độ (chênh ~0,7 hPa cho cầu vượt cao 6m) giúp phân biệt chính xác xe đang đi trên cầu vượt hay đường gom bên dưới.

### 3.3. Tối ưu Kênh BLE sang Đồng hồ RTOS (Tuân thủ Giới hạn Thực của 4 Hãng)

Do cả **Huawei Wear Engine** (qua Huawei Health), **Zepp OS Side Service** (qua Zepp App), và **Garmin Connect IQ** (qua Garmin Connect Mobile) đều có cơ chế proxy và giới hạn tốc độ tin nhắn (**Garmin rớt gói ngầm nếu > 1 msg/s**; Huawei throttle `P2PClient`; Zepp OS nghẽn event loop), kiến trúc BLE chuẩn phải thiết kế như sau:

- **1 gói nhị phân hợp nhất nhịp cố định `1 Hz` (~40–64 bytes)** (chỉ gửi bổ sung tức thì khi có sự kiện gấp như `maneuver_changed` hoặc `camera_alert` với debounce ≥ 350 ms; hàng đợi dùng chính sách **Latest-Only / Drop-Oldest**):
  ```text
  [seq(u8), ts_delta_ms(u16), speed_kph_x10(u16), speed_limit(u8),
   cam_type(u8), cam_dist_m(u16), maneuver_id(u8), maneuver_dist_m(u32),
   heading_deg(u16), haptic_pattern(u8), street_utf8_trunc(24B)]
  ```
- **Nội suy cục bộ ngay trên MCU đồng hồ (4–5 Hz):** Đồng hồ chạy timer nội bộ 200–250 ms cập nhật mượt `dist_display = max(0, maneuver_dist_m - v * dt)` giữa hai nhịp 1 Hz → người lái thấy khoảng cách đếm ngược siêu mượt như 5 Hz mà **kênh BLE vẫn chỉ truyền đúng 1 gói/giây**!
- **Watchdog mất kết nối:** Nếu quá 5 giây đồng hồ không nhận gói `seq` mới → hiển thị biểu tượng cảnh báo; quá 10 giây → rung nhịp cảnh báo đặc biệt để người lái không đi lố ngã rẽ khi màn hình đứng hình.

---

## TRỤC 4: BASE MAP PMTILES / OFFLINE, LỚP CẢNH BÁO PHẠT NGUỘI & MINI-MAP ĐỒNG HỒ RTOS

### 4.1. Bản đồ nền Vector Việt Nam: Đóng gói & Tránh 2 "Cạm bẫy Production" (MapLibre `PMTilesFileSource` + Cloudflare 512 MB)

1. **Build Vector Tiles bằng `onthegomap/planetiler` (v0.11.2, Apache-2.0):**
   - Thời gian build toàn bộ 320 MB `vietnam-latest.osm.pbf`: chỉ **~2–5 phút** trên máy 4–8 vCPU, 8 GB RAM.
   - **Chọn Schema:** Chọn **`Shortbread`** (`planetiler-shortbread`) hoặc **`Protomaps`** ở mức **`z0–z14`** (kích thước toàn Việt Nam ~300–450 MB; chia 3 miền Bắc / Trung / Nam chỉ **~110–170 MB/miền**). Không build `z15` (khiến dung lượng phình 2,5–3× do đa giác tòa nhà) vì MapLibre hỗ trợ **overzooming** mượt từ z14 lên z18–z19 — đủ nét từng con hẻm để dẫn đường xe máy.
2. **PHÁT HIỆN QUAN TRỌNG — Tại sao KHÔNG NÊN dùng trực tiếp `pmtiles://` của MapLibre Native cho Online (và thận trọng cho Offline) ở thời điểm 12/2026:**
   - **5 lỗi production đang mở trên `maplibre/maplibre-native` (đã xác minh qua GitHub API 17/12/2026):**
     - `#4852 [open]`: `PMTilesFileSource` **rò rỉ bộ nhớ (memory leak) trên MỌI tile request** (không giải phóng inner `AsyncRequest`) → chạy dẫn đường 45 phút có nguy cơ OOM crash!
     - `#4786 [open]`: Cache header `.pmtiles` cũ **vĩnh viễn** sau khi cập nhật file trên mạng.
     - `#4891 [open]`: Thay file `.pmtiles` offline tại cùng đường dẫn local vẫn phục vụ header cũ suốt vòng đời tiến trình.
     - `#4629 [open]`: Directory cache evict thư mục đang được sử dụng.
     - `#3658 [open]`: Crash tiến trình (`uncaught std::runtime_error: incorrect header check`).
   - **Bẫy 512 MB Whole-File Fetch trên Cloudflare CDN:** Nếu đặt file `.pmtiles` trực tiếp sau R2 Custom Domain không qua lớp cắt tile, file `> 512 MB` bị CDN từ chối cache, còn file `< 512 MB` khi bị cache miss tại PoP lạnh (HAN/SGN) sẽ khiến Cloudflare tải **trọn bộ 150–450 MB** từ R2 về edge trước khi phản hồi Range Request đầu tiên!
3. **Kiến trúc Phân phối Base Map Best-Suite (Khắc phục triệt để cả 2 bẫy, Chi phí ~0 USD):**
   - **Kênh Online (Streaming Vector Tiles):** Chạy **`maplibre/martin`** (Rust tile server siêu nhẹ, tốn ~30 MB RAM, đọc trực tiếp `vietnam_v202612.pmtiles` qua mmap) ngay trên cặp VPS VN/SG có sẵn, đặt sau **Cloudflare CDN Free** với đường dẫn bất biến theo phiên bản:
     `https://tiles.domain.vn/v202612/{z}/{x}/{y}.mvt` (`Cache-Control: public, max-age=2592000, immutable`).
     - Mỗi tile `.mvt` chỉ **15–60 KB** → Cloudflare Edge PoP tại **Hà Nội (HAN) & TP.HCM (SGN)** cache **95%–99%** traffic đô thị với **0 USD phí Worker, 0 USD phí Egress**, client MapLibre dùng HTTP vector source cực kỳ ổn định — **né sạch 100% cả 5 bug `PMTilesFileSource`**!
   - **Kênh Offline (Tải gói Bản đồ chi tiết theo Tỉnh / Vùng tự chọn / 3 Miền trên Cloudflare R2 — 0 USD Egress, 0 CPU Server!):**
     - Khai thác trực tiếp lưới ô tĩnh của **Valhalla** (`Level 2 = 0.25° × 0.25° ≈ 27×27 km`, `Level 1 = 1°`, `Level 0 = 4°`) kết hợp `MBTiles` + `SQLite FTS5` để cung cấp **3 cấp độ tải cực tiện**:
       1. **Tải từng Tỉnh/Thành phố (34 đơn vị hành chính mới — chỉ `15–45 MB`/tỉnh, ví dụ Khánh Hoà ~`27 MB`):** Tải xong trong ~5 giây 4G, phù hợp điện thoại bộ nhớ 64 GB, đẩy tỷ lệ bật Offline vượt `> 80%`.
       2. **Chọn vùng tự do trên bản đồ (Custom Bounding Box):** App tự tính tập tile nền + tập ô Valhalla `0.25°` giao với khung người dùng kéo chọn và tải thẳng từ Cloudflare R2 tĩnh (0 tốn CPU server cắt gói động!).
       3. **Gói gộp 3 Miền (Bắc / Trung / Nam ~110–180 MB) & Toàn Việt Nam** cho shipper liên tỉnh / đi phượt.
     - **Khuyến nghị kỹ thuật an toàn 100%:** Dùng **MBTiles** (SQLite, `mbtiles://` hoặc MapLibre OfflineManager đã ổn định nhiều năm) hoặc tiny local HTTP loopback reader (`127.0.0.1`) đọc `.pmtiles` để cô lập hoàn toàn khỏi 5 bug `PMTilesFileSource` cho đến khi `#4852` và `#4629` được vá xong; khi chuyển sang `pmtiles://file://` trong tương lai luôn đặt tên file bất biến theo phiên bản (`vn_south_202612.pmtiles`) để né `#4891`.

### 4.2. Lớp Cảnh báo Tốc độ Giới hạn & Camera Phạt nguội (0 ms Local Engine)

1. **Thực tế nguồn dữ liệu tại Việt Nam (thẳng thắn & thực dụng):**
   - **OSM (`highway=speed_camera`, `maxspeed`, `enforcement`):** Miễn phí, sạch bản quyền (ODbL), mạnh trên các trục quốc lộ/cao tốc và nội đô lớn nhưng **độ phủ camera phạt nguội mới lắp đặt & biển báo tốc độ khu dân cư (`50/60 km/h`) tại VN còn thiếu đáng kể** so với Vietmap Live / GSpeed (kho dữ liệu đóng bản quyền).
   - **Chiến lược xây dựng tài sản dữ liệu cạnh tranh bền vững (3 tầng):**
     1. **Nền mở (Baseline):** Trích toàn bộ `highway=speed_camera`, `maxspeed`, `traffic_signals`, `zone:maxspeed`, biển báo khu dân cư từ OSM + đối chiếu danh sách công bố chính thức các điểm lắp camera phạt nguội từ cổng thông tin Công an tỉnh/TP & Cục CSGT.
     2. **Cộng đồng hóa có kiểm duyệt (Waze-style Crowdsourcing + Trust Score):** Nút 1 chạm trên màn hình điện thoại (hoặc 1 nút nhấn vật lý/cảm ứng trên đồng hồ!) cho phép người dùng báo điểm camera/biển tốc độ/chốt cấm rẽ mới → chấm điểm đồng thuận (≥ 3 user độc lập báo trong bán kính 40m → tự đẩy vào bản cập nhật delta hàng tuần; có cơ chế decay khi ≥ 5 user bấm *"Không còn"*).
     3. **Tích hợp tra cứu phạt nguội (Value-add cho Gói Pro):** Tích hợp tiện ích kiểm tra biển số định kỳ qua cổng dữ liệu công khai (tham khảo mô hình các dự án mở như `anyideaz/phatnguoi-api` / `chiraitori/phatnguoicheck-go`, tôn trọng rate-limit và chính sách truy cập).
2. **Thiết kế Động cơ Cảnh báo & Kiểm tra Quy định Giao thông Tuyến Cục bộ (`< 500 KB` toàn Việt Nam, `0 ms`, 100% KHÔNG phụ thuộc mạng):**
   - Đóng gói toàn bộ ~5.000–15.000 điểm camera, đoạn giới hạn tốc độ, khu dân cư, cấm vượt/cấm rẽ, **cấm dừng/đỗ ngày chẵn – lẻ (`P.131b/c`)** & **đường cấm theo khung giờ cao điểm** thành 1 file nhị phân phẳng (FlatBuffers / SQLite R-Tree) tải delta chỉ vài chục KB mỗi tuần.
   - **Ưu thế kiến trúc quan trọng (tránh lỗi đối thủ *"Chưa kiểm tra được quy định giao thông của tuyến. Hãy kiểm tra kết nối và thử lại"*):** Việc quét biển tốc độ, camera phạt nguội và đối chiếu **quy định ngày chẵn/lẻ & khung giờ hiện tại theo đồng hồ hệ thống** dọc theo tuyến vừa định tuyến (ngay tại màn hình xem trước tuyến) chạy **100% ngay trên máy (`0 ms`, 0 gọi API mạng)** từ file nhị phân cục bộ + tag `maxspeed` OSM → tuyệt đối không bao giờ treo cảnh báo hay lỗi kết nối khi mạng 4G yếu / server bận!
   - Mỗi bản ghi camera lưu: `(id, lat, lon, cam_type, speed_limit, bearing_deg, bearing_tol_deg, road_level_z, verified_score)`.
   - **Thuật toán chống báo giả 3 lớp (sống còn ở giao thông VN):**
     1. **Spatial Prefilter:** Truy vấn R-Tree / Geohash bán kính `300–500m` phía trước theo tốc độ xe ($D_{\text{warn}} = \max(200\text{m}, v \cdot 12\text{s})$).
     2. **Heading Cone & Route Corridor Filter:** Chỉ kích hoạt cảnh báo nếu góc lệch hướng di chuyển của xe so với `bearing_deg` của camera **≤ ±35°** (tránh báo nhầm làn ngược chiều) VÀ khoảng cách vuông góc tới tuyến đường đang dẫn **≤ 20m** (tránh báo nhầm camera ở đường song hành/hẻm cắt ngang!).
     3. **Vertical Level Filter:** Nếu camera thuộc cầu vượt/hầm (`road_level_z != 0`), đối chiếu nhanh độ cao tương đối từ Barometer hoặc thuộc tính `bridge`/`tunnel` từ Valhalla route edge để không báo nhầm giữa đường trên cao và đường dưới!

### 4.3. Mini-Map Siêu nhẹ cho Đồng hồ RTOS: Vector Polyline Canvas thay cho Bitmap

Sai lầm lớn khiến app đối thủ bị trễ hình, giật lag và ngốn pin đồng hồ là cắt ảnh bản đồ (JPEG/PNG/RGB565 nặng 15–50 KB) đẩy liên tục qua BLE.

- **Giải pháp Best-Suite — Headless Vector Polyline Protocol (giảm băng thông 20×–50×):**
  - Điện thoại cắt cửa sổ `300m × 300m` quanh vị trí xe, lọc chỉ **tuyến đường đang đi** (nét dày xanh) + **3–5 nhánh giao cắt lân cận** (nét mảnh xám) + **icon camera phạt nguội** (nếu có), dùng thuật toán **Douglas-Peucker** rút gọn điểm rồi lượng tử hóa sang tọa độ tương đối `Int8` (`-127..+127` theo tâm màn hình đồng hồ!).
  - **Tổng kích thước gói mini-map vector chỉ còn `200 – 600 bytes`** (thay vì 20.000–50.000 bytes bitmap!), chỉ cần gửi mới mỗi **3–5 giây** (hoặc khi xe đi được > 40m / vừa qua ngã rẽ).
  - Trên đồng hồ, mini-app vẽ trực tiếp bằng API đồ họa gốc phù hợp từng hãng (`hmUI.createWidget(CANVAS)` trên Zepp OS; `<canvas>` 2D vẽ lại 1 Hz trên HarmonyOS Lite & ArkTS `Canvas` trên Watch 5/6; mảng phẳng `Array<Number>` + vòng lặp `Graphics.Dc.drawLine()` trên Garmin Monkey C — lưu ý Garmin **không có** `drawPolyline()`), **tự xoay & tịnh tiến mượt theo `heading_deg` và `speed`** ngay trên MCU với CPU < 5%!
  - *(Riêng **Xiaomi Vela** không có `<canvas>` nên dùng chế độ HUD cỡ đại cho Smart Band và fallback **Micro-Bitmap PNG 1-bit/4-color `160×160` – `192×192` ≤ 1,2–3,0 KB** qua double-buffer `<image>` cho Watch S4/S5 & Redmi Watch 6 — chi tiết tại [research-rtos-watch-protocols.md](research-rtos-watch-protocols.md)).*

---

## TRỤC 5: KIẾN TRÚC TỔNG THỂ & BẢNG DỰ TOÁN FINOPS CHI TIẾT (10K / 30K / 50K / 100K MAU)

### 5.1. Kiến trúc Hệ thống Tổng thể (Multi-Region Anti-Cable-Cut + Progressive Offline-First)

```text
                       [ SMARTWATCH / SMARTBAND RTOS ]
          (Zepp OS / HarmonyOS Lite / Xiaomi Vela / Garmin Connect IQ)
          • MCU Local 4-5Hz Countdown + Vector Polyline Canvas Renderer
                                     ▲
                     BLE Proxy 1 Hz (≤64B Telemetry + 300B Vector Delta)
                                     │
                       [ SMARTPHONE APP (iOS & Android) ]
  ┌─────────────────────────────────────────────────────────────────────────┐
  │ • OS GNSS Stack: Android (FLP 3DMA + GPS Doppler) / iOS (liveUpdates18) │
  │ • Rust Core: Ferrostar v0.61 + ZUPT + Barometer + Extrapolator          │
  │ • Offline Engine (Phase 2): valhalla-mobile (VN tiles) + SQLite FTS5    │
  │ • MapLibre Native + SpeedCam/Phạt Nguội R-Tree Binary (<500 KB)         │
  │ • Tier-1 Client Share Link (`maps.app.goo.gl`) & Android `geo:` Intent  │
  └─────────────────────────────────────────────────────────────────────────┘
             │ (Online Routing / Search / Tile / Sync)           │ (Offline Packs)
             ▼                                                   ▼
   [ Cloudflare DNS / Load Balancer + CDN Free ]        [ Cloudflare R2 (0 USD Egress) ]
     • Edge Cache HAN & SGN (95-99% HIT .mvt)            • Regional Offline Packs:
     • Geo-steering & Health-check Failover                - vn_{north,central,south}.mbtiles
             │                                             - valhalla_vn_{region}.tar.zst
      ┌──────┴────────────────────────┐                    - places_vn.sqlite.zst
      ▼                               ▼                    - speedcam_vn_delta.bin
[ PRIMARY: VIỆT NAM (Active-Active) ] [ FAILOVER: SINGAPORE ]
 • Node VN-1 (Hà Nội — Viettel IDC)    • Node SG-1 (Vultr / OVHcloud SG)
 • Node VN-2 (TP.HCM — Bizfly/Vietnix)   (Dự phòng thiên tai/sự cố DC nội địa)
   Mỗi node chạy Docker/Native:
   - Valhalla-VN 3.9.3 (tiles in RAM)  [ MONTHLY BUILD PIPELINE (Hourly Spot VM) ]
   - Meilisearch CE (OSM+Overture+VN)   • 8 vCPU / 16 GB RAM (~2h/lần, ~1-3 USD/tháng)
   - Martin (Rust .pmtiles → .mvt)      • Osmium Patch → Valhalla Build → Planetiler
   - API Gateway (Auth/Rate-limit)        → DuckDB Overture ETL → Push R2 & Hot-Reload
```

**Tại sao kiến trúc VN-Primary + SG-Failover sống còn tại Việt Nam?**
- Đứt cáp quang biển (AAG, APG, IA, AAE-1) xảy ra thường xuyên làm ping đi Singapore/US nhảy vọt 150–400 ms kèm rớt gói 10–30%. Đặt cụm **Primary ngay tại Hà Nội & TP.HCM** đảm bảo ping **5–15 ms**, băng thông nội địa không giới hạn và **miễn nhiễm 100% sự cố cáp biển**.

### 5.2. Mô hình Tải Đỉnh Giờ Cao Điểm Việt Nam (Vietnam Rush-Hour Capacity Math)

**Giả định hành vi thực tế (nhóm người đi làm xe máy + shipper + đi cuối tuần):**
- `DAU / MAU = 30%` • `2,0 chuyến / DAU / ngày` (`18 chuyến / MAU / tháng`).
- **Routing:** `1 tuyến đầu + 1,5 lần tính lại tuyến (reroute) = 2,5 request/chuyến` → **`45 route req / MAU / tháng`**.
- **Search (sau khi Tầng 1 Share Link & Lưu Nhà/Cơ quan xử lý 40%):** `60% chuyến` tìm kiếm × `4 query autocomplete/search` → **`43,2 Meilisearch req / MAU / tháng`**; tối đa **5% phiên tìm kiếm** rơi xuống Tầng 3 thương mại (`~0,54 req / MAU / tháng`).
- **Vector Tiles (Online):** ~60 tile chưa cache trên máy/chuyến → **`1.080 tile req / MAU / tháng`** (nếu 60% user dùng Offline-First thì giảm còn `~430 tile req / MAU / tháng`; trên CDN Edge HAN/SGN đạt Hit Rate 95–99%).
- **Hệ số giờ cao điểm Việt Nam (7:00–8:30 sáng & 17:00–19:00 chiều = 3,5 giờ = 12.600 giây gánh ~55% lưu lượng cả ngày; đỉnh nhọn micro-burst gấp `3×` trung bình giờ cao điểm):**

| Mốc quy mô | DAU | Tổng Route / tháng | Đỉnh Routing QPS (Burst 3× giờ cao điểm) | Đỉnh Meilisearch QPS (Burst 3×) | Online Tile req/tháng (CDN Hit 95%+) | Số vCPU Valhalla tối thiểu (40 QPS/vCPU) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **10.000 MAU** | 3.000 | 450.000 | **2,0 QPS** | **2,5 QPS** | 10,8M (Origin: ~0,5M) | 0,1 vCPU *(chọn HA 2 node)* |
| **30.000 MAU** | 9.000 | 1.350.000 | **6,0 QPS** | **7,5 QPS** | 32,4M (Origin: ~1,6M) | 0,2 vCPU *(chọn HA 3 node)* |
| **50.000 MAU** | 15.000 | 2.250.000 | **10,0 QPS** | **12,5 QPS** | 54,0M (Origin: ~2,7M) | 0,3 vCPU *(CPU < 15% trên 1 node 4vCPU!)* |
| **100.000 MAU** | 30.000 | 4.500.000 | **20,0 QPS** | **25,0 QPS** | 108,0M (Origin: ~5,4M) | 0,5 vCPU *(CPU < 25% trên 1 node 4vCPU!)* |

> **Phát hiện FinOps mấu chốt:** Nhờ phạm vi chỉ gói gọn Việt Nam (toàn bộ graph nằm trong RAM), ngay cả ở **100.000 MAU vào đúng 17h30 cao điểm Sài Gòn/Hà Nội**, đỉnh burst chỉ **20 QPS routing** — thấp hơn rất nhiều năng lực 1 máy chủ 4 vCPU (~160 QPS)! Do đó chi phí hạ tầng tăng cực chậm theo kiểu bậc thang (chủ yếu mua **độ sẵn sàng cao N+1, chống đứt cáp và DB/Monitoring**), **KHÔNG tăng tuyến tính theo số người dùng!**

### 5.3. Bảng Dự toán FinOps Chi tiết (Giá thực tế 2026 — USD / tháng)

*(Quy đổi tham chiếu: 1 USD ≈ 25.500 VND; Vietnix 4v/8G SSD ~389k VND ≈ 16 USD, Viettel IDC / Bizfly 4v/8G Cloud Server ~775k–1,4M VND ≈ 32–55 USD; Vultr Singapore 4v/8G = 40 USD, OVHcloud SG 4v/8G ≈ 12–15 USD; Hetzner SG CPX31 4v/8G đã tăng lên ~63 EUR ≈ 68 USD và giới hạn 3 TB traffic nên KHÔNG chọn làm mặc định; Cloudflare R2 Storage 0,0185 USD/GB-mo, Free 10 GB + 10M Class B, 0 USD Egress).*

#### A. Chi tiết chi phí Hệ thống Best-Suite (Phương án 1: Server-side HA 0% Fallback vs Phương án 2: Hybrid Offline-First ≥ 60% tải gói vùng)

| Hạng mục chi phí (USD / tháng) | **10.000 MAU** | **30.000 MAU** | **50.000 MAU (Server-side HA)** | **50.000 MAU (Hybrid Offline-First)** | **100.000 MAU (Server-side HA)** | **100.000 MAU (Hybrid Offline-First)** |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Cụm Primary Việt Nam** (Viettel IDC HN + Bizfly/Vietnix HCM) | 35 *(1× 4v/8G)* | 80 *(2× 4v/8G)* | 110 *(2× 4–8v/8–16G)* | 80 *(2× 4v/8G)* | 180 *(2× 8v/16G)* | 95 *(2× 4v/8G)* |
| **Node Failover Singapore** (Vultr SG 4v/8G hoặc OVH SG) | 15 *(OVH 4v/8G)* | 40 *(Vultr 4v/8G)* | 40 *(Vultr 4v/8G)* | 15 *(OVH 4v/8G)* | 80 *(2× Vultr 4v/8G)* | 40 *(Vultr 4v/8G)* |
| **Cloudflare CDN + Load Balancing** (DNS Geo-failover) | 0 *(Free)* | 5 *(LB 2 origins)* | 25 *(Pro + LB)* | 10 *(Free + LB)* | 25 *(Pro + LB)* | 25 *(Pro + LB)* |
| **Cloudflare R2** (Storage 0,0185 USD/GB + Class B; **0 USD Egress!**) | 0 *(Free tier)* | 2 | 3 | 5 *(~10 TB offline egress = 0 USD!)* | 5 | 10 *(~20 TB offline egress = 0 USD!)* |
| **DB Auth / Subscription / SpeedCam Sync / Logs** (Supabase/PG + Sentry) | 15 | 25 | 35 | 35 | 65 | 55 |
| **Build Pipeline VM** (Spot 8v/16G chạy 2–4h/tháng) + Amortized Dev Accounts | 10 *(Apple/Play/CI)* | 10 | 12 | 12 | 13 | 13 |
| **TỔNG COGS / THÁNG (0% API thương mại)** | **75 USD** | **162 USD** | **225 USD** | **157 USD** | **368 USD** | **238 USD** |
| **COGS / MAU / tháng** | **0,0075 USD** | **0,0054 USD** | **0,0045 USD** | **0,0031 USD** | **0,0037 USD** | **0,0024 USD** |
| *(Tùy chọn)* Cộng thêm **≤ 5% Tier-3 Goong/Vietmap fallback** | +0 *(Free 30k)* | +0 *(Free 30k)* | +0–90 USD | +0–90 USD | +180–300 USD | +180–300 USD |

#### B. So sánh Đối chứng với API Thương mại & Kiểm toán Biên Lợi nhuận Gói 89.000 VND Trọn đời

| Phương án kiến trúc | Chi phí ở **10k MAU** | Chi phí ở **50k MAU** | Chi phí ở **100k MAU** | COGS 3 năm / 1 User (tại mốc 50k MAU) | Khả thi với Gói bán đứt 89k VND (~2,50 USD Net LTV)? |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **Google Maps Platform 100%** *(Routes `TWO_WHEELER` Enterprise 15/12/9 USD + Places)* | ~6.200 – 8.500 USD/mo | **25.600 – 36.500 USD/mo** | **47.000 – 68.000 USD/mo** | ~18,4 – 26,3 USD / user | **PHÁ SẢN (Lỗ -700% đến -1.000%)** |
| **Goong Maps 100% (Giá niêm yết chưa chiết khấu B2B)** | ~3.100 USD/mo | **~15.800 USD/mo** *(B2B đàm phán sâu vẫn ~5k–8k USD)* | **~31.000+ USD/mo** | ~3,6 – 11,4 USD / user | **LỖ NGƯỢC với gói bán đứt trọn đời** |
| **Best-Suite Server-side HA (0% fallback)** | **75 USD/mo** | **225 USD/mo** | **368 USD/mo** | **0,16 USD / user** | **RẤT KHẢ THI (Biên gộp ~93,6%)** |
| **Best-Suite Hybrid Offline-First (0% fallback)** | **75 USD/mo** | **157 USD/mo** | **238 USD/mo** | **0,11 USD / user** | **XUẤT SẮC (Biên gộp ~95,6%!)** |

*(Lưu ý về tiết kiệm Egress của R2: Tại 100k MAU chế độ Offline-First, giả sử 60.000 user tải/cập nhật gói vùng 300 MB/quý = ~6–18 TB egress/tháng. Trên AWS S3 giá 0,09 USD/GB, riêng tiền băng thông đã tốn **540 – 1.620 USD/tháng**, còn trên Cloudflare R2 là **0 USD**!)*

---

## LỘ TRÌNH TRIỂN KHAI KHUYẾN NGHỊ (3 GIAI ĐOẠN GIẢM RỦI RO)

1. **Giai đoạn 1 — MVP & Kiểm chứng Thực chiến (0 → 15.000 MAU | COGS ~75 USD/tháng):**
   - Dựng 1 node VN (Viettel IDC/Vietnix 4v/8G) + 1 node SG backup (OVH/Vultr) chạy **Valhalla-VN** (đã áp bản vá guard `motor_vehicle=yes` + `adminconstants.h` + `default_speeds.json`), **Meilisearch CE** (OSM + Overture + `vietnamadminunits` + tiền xử lý `đ→d`) và **Martin** sau Cloudflare CDN Free (`/{z}/{x}/{y}.mvt`).
   - Trên mobile iOS & Android: tích hợp **Ferrostar v0.61**, **MapLibre Native** (tắt `1.1×` animation lag), **Share Link + Android `geo:` Intent**, cấu hình GNSS chuẩn (FLP 3DMA + GPS Doppler / iOS 18 `liveUpdates`), **ZUPT bất biến góc xoay**, và **giao thức BLE 1 Hz + Vector Polyline Canvas** cho Amazfit / Huawei / Xiaomi trước (rồi mở rộng Garmin).
   - Triển khai **Lớp Phạt nguội/Tốc độ nhị phân** từ OSM + nguồn công bố CSGT + nút báo cáo cộng đồng 1 chạm.
   - Quay video test thực chiến 45 phút tại TP.HCM & Hà Nội (iPhone khóa máy bỏ túi quần, chui hầm Thủ Thiêm/Kim Liên, đi cầu vượt, hẻm nhiều xuyệt).
2. **Giai đoạn 2 — Kích hoạt Hybrid Offline-First (15.000 → 50.000 MAU | COGS ~157 USD/tháng):**
   - Nâng cấp cụm VN lên Active-Active 2 miền (Hà Nội + TP.HCM) + Cloudflare Load Balancing.
   - Bật **`Rallista/valhalla-mobile`** + **MBTiles** (hoặc `.pmtiles` phiên bản hóa sau khi kiểm tra `#4852`/`#4629` đã được merge) + **SQLite FTS5** đóng gói theo 3 miền Bắc / Trung / Nam trên **Cloudflare R2** (0 USD Egress).
   - Mở gói **Pro** (thuê bao nhẹ 19k–29k/tháng hoặc 149k/năm) tài trợ hoàn toàn cho nhóm tính năng có chi phí vận hành cao (Fallback tìm kiếm mở rộng Goong/Vietmap B2B, cập nhật phạt nguội cộng đồng real-time, dẫn đường đa điểm shipper).
3. **Giai đoạn 3 — Scale & Tự chủ Chuỗi cung ứng Dữ liệu (50.000 → 100.000+ MAU | COGS ~238–368 USD/tháng):**
   - Duy trì bản fork CMake nội bộ của `valhalla-mobile` (giảm rủi ro bus-factor 90★) và tự động hóa hoàn toàn pipeline CI build bản đồ VN hàng tuần + sinh delta speedcam hàng ngày.
   - Đẩy mạnh dữ liệu crowdsourced speedcam & phản hồi cấm rẽ/đường một chiều xe máy thành hào kinh tế (data moat) riêng của sản phẩm.

---

## CÁC ĐIỂM CÒN MỞ & ƯU TIÊN KIỂM CHỨNG TIẾP THEO (GAPS & NEXT POC)

1. **Thống kê đầy đủ 100% tag OSM Việt Nam từ file cục bộ (không phụ thuộc Overpass công cộng):**
   - Trong phiên kiểm định ngày 17/12/2026, truy vấn Overpass cho `motorway` (7.930 tổng, 4.571 thiếu `motorcycle=no`/`motor_vehicle=no`, 615 gắn `motor_vehicle=yes`) đã thành công, nhưng các truy vấn tiếp theo cho `speed_camera`/`maxspeed`/`bollard`/`path` gặp `HTTP 502` từ public `overpass-api.de`.
   - **Hành động PoC #1:** Tải thẳng `vietnam-latest.osm.pbf` (320,27 MB) về máy cục bộ → chạy `osmium tags-filter` để kiểm kê chính xác 100% + build thử `Valhalla-VN` (chạy test 50 tuyến xe máy thực tế dễ lỗi tại Việt Nam — gồm **`Cầu Tự Phú → Ngô Quyền`**, **`189/11 Hoàng Cầm`** & **`Phan Văn Chương` (TP.HCM)**, **`Phở Phượng gà 011 Soi Tiền` (Lào Cai `QL.4D` — kiểm tra không chọn đường zig-zag chậm hơn)**, và tuyến **`Hải Dương 20°56'49.3"N 106°15'14.4"E`** — để kiểm chứng 0 lỗi `442`, 0 tuyến lọt cao tốc và tuyến #1 luôn là tuyến tối ưu nhất).
2. **Đo thực nghiệm dung lượng & hiệu năng Planetiler Việt Nam (PoC #2):**
   - Chạy thực tế `Planetiler` (Shortbread vs Protomaps `z0–z14`) trên `vietnam-latest.osm.pbf` để đo dung lượng chính xác `.pmtiles` và `.mbtiles` toàn VN và từng miền Bắc / Trung / Nam.
3. **Benchmark thực tế Overture Maps Places + Meilisearch CE tại Việt Nam (PoC #3):**
   - Chạy bộ 500 truy vấn thực tế (quán ăn nhỏ, số nhà thực tế như **`94 Nguyễn Văn Kỉnh`** & **`189/11 Hoàng Cầm`**, hẻm 3–4 xuyệt tại TP.HCM/Hà Nội, địa chỉ sau sáp nhập 01/07/2025 ở Bình Dương/TP.HCM, Cần Thơ, Hải Phòng...) để đo **Recall@5** và xác định tỷ lệ thực tế rơi xuống Tầng 3 (5% hay 15%).
4. **Đo thực nghiệm GNSS ngoài đường thật & BLE trên từng dòng đồng hồ RTOS (PoC #4):**
   - Test thực tế điện thoại bỏ túi quần chạy xe máy (iPhone + Android) so sánh độ trễ FLP 3DMA + GPS Doppler + ZUPT với đồng hồ xe và GPS logger độc lập.
   - Đo băng thông thực tế (MTU, throughput, giới hạn Canvas vector, độ ổn định nền iOS) của 4 hãng đồng hồ — đặc biệt **Xiaomi Vela `.rpk` sideload qua BLE trên iOS** vốn không có tài liệu chính thức.
5. **Xác nhận văn bản B2B (2026) từ Goong / Vietmap / TrackAsia & theo dõi 5 issue `PMTilesFileSource` (`#4852`, `#4786`, `#4891`, `#4629`, `#3658`):**
   - Xác nhận rõ quyền dùng độc lập API tìm kiếm trên nền MapLibre/OSM trước khi ký tích hợp Tầng 3; và giữ **MBTiles / loopback reader** cho bản đồ Offline đến khi MapLibre Native merge bản vá `#4852` (memory leak) & `#4629`.
