# Báo cáo Nghiệm thu PoC-D1 (`M0-U2`) — Dữ liệu OSM VN, `Valhalla-VN` 3.9.2 & `Meilisearch CE`

**Mã Unit:** `M0-U2` • **Mức rủi ro:** `R3` • **Ngày đo thật (Vòng 2):** `18/12/2026` • **Trạng thái:** **PASS (`8/8` cổng `--verify`)**
**Môi trường thực tế:** Docker Engine `29.10.1` (`linux/x86_64`, giới hạn `4 GiB` RAM), `ghcr.io/valhalla/valhalla:3.9.2`, `getmeili/meilisearch:v1.60.2`, `pyosmium 4.4.0`.
**Nguồn OSM thật:** `geo2day.com/asia/vietnam.pbf` (`17/12/2026`, `369.2 MiB`, `3,155,399` routable ways, `30,911,639` nodes, `6,400,978` graph edges, `5,526,732` graph nodes; mọi chỉ số xuất trực tiếp tại `debug_output/poc-d1/poc_d1_results.json`).

---

## 1. Thống kê OSM Việt Nam & Bộ Vá An toàn Xe máy (`vn_pbf_tools.py` ↔ `vn_motorway_patch.lua`)

Đo trực tiếp từ [vn_pbf_tools.py](../../scripts/poc_d1/vn_pbf_tools.py) (`vn_pbf_tools_sha256 = 9d1ff4498976204310157488c33a25f58458a2ef843d61793b18d93a9b2a34d3`, khớp 100% với bộ tile đã build và `patch_stats.json`):

| Hạng mục thẻ OSM Việt Nam | Số lượng đo thật | Hành động vá đã thực thi trên `vietnam-patched.osm.pbf` |
| :--- | ---: | :--- |
| `highway=motorway` + `motorway_link` | **`11,441`** (`8,008` + `3,433`) | Chặn cứng **`11,182`** đoạn (`motorcycle=no, moped=no, mofa=no`, xóa thẻ hướng `:forward/:backward/:conditional`) |
| Cao tốc/lối dẫn **thiếu `motorcycle=no`** | **`7,588`** (`66.3%`) | Nguyên nhân gốc khiến Valhalla mặc định dẫn xe máy lên cao tốc |
| Bẫy `motor_vehicle=yes` (không có `motorcycle=no/yes`) | **`328`** | Đã khóa cứng cùng toàn bộ `motorway`/`motorway_link` không có làn xe máy hợp lệ |
| `motorroad=yes` | **`390`** | Chặn **`375`** đoạn không có làn xe máy hợp lệ |
| Hầm & cầu cạn cấm xe máy (`Hải Vân, Đèo Cả, Cù Mông, Cổ Mã, Vành đai 2/3`) | **`25`** (hard-blocked) | Chặn tuyệt đối cả nhánh `trunk_link`/`primary_link`, bất chấp thẻ `motorcycle=yes` gắn nhầm |
| Đường thường có `motorcycle=no\|private` | **`2,083`** (`moped_synced_no`) | Đồng bộ `moped=no` trừ khi có `moped=yes` tường minh (đóng kín lỗ hổng bypass qua `motor_scooter`) |
| `highway=service` / `living_street` / `path+moto=yes` | `868,450` / `4,442` / `222` | Hạ tầng hẻm/ngõ VN cực dày; xử lý qua 3-Tier Anti-442 (`costing: motorcycle` thuần) |
| `barrier=bollard\|block` / `motorcycle_barrier\|cycle_barrier` | `308` (`11` moto=no) / `46` | Mở **`198`** cọc chắn ô tô (chỉ khi `access`/`motor_vehicle`/`motorcycle` đều không cấm); khóa cứng **`46`** barrier xe máy |
| `highway=speed_camera` trên OSM VN | **`43`** | Khẳng định bắt buộc xây lớp cảnh báo phạt nguội cộng đồng VN |

**Cơ chế thực thi & Kiểm chứng `F-01` (Cao tốc Cao Bồ – Mai Sơn `120 km/h`):**
- **Cơ chế áp vá:** Image `ghcr.io/valhalla/valhalla:3.9.2` biên dịch tĩnh `lua/graph.lua` trong binary C++, nên PoC-D1 thực thi trực tiếp bằng PBF pre-patch ([vn_pbf_tools.py](../../scripts/poc_d1/vn_pbf_tools.py)) và đồng bộ 100% luật vào đặc tả Lua ([vn_motorway_patch.lua](../../scripts/poc_d1/vn_motorway_patch.lua)) cho custom build `M2`.
- **Trạng thái [vn_default_speeds.json](../../scripts/poc_d1/vn_default_speeds.json) (minh bạch):** Đã truyền vào `--mjolnir-default-speeds-config` và Valhalla parse sạch (`Enabled default speeds assignment from config`), nhưng `valhalla_assign_speeds` ghi nhận **`0 / 12,949,298` cạnh được cập nhật tốc độ** vì bản extract `geo2day` cắt mất quan hệ biên giới quốc gia `admin_level=2 (ISO3166-1=VN)`. Đã ghi vào `DEBT.md` (`D-007`) để xử lý bằng Geofabrik full PBF ở `M2`.
- **Kiểm chứng trực tiếp `F-01` trên tile đã biên dịch:** Bản vá mới chặn toàn bộ **20 đoạn Cao tốc Cao Bồ – Mai Sơn (`CT.01`, `maxspeed=120`, gắn nhầm `motorcycle=yes` trên OSM gốc)** — truy vấn `/locate` trực tiếp trên `way 474768322` (`Cao tốc Cao Bồ - Mai Sơn`) và `way 474768314` (`Cầu Cao Bồ`) trả về **`access = {'car': True, 'motorcycle': False, 'moped': False}`** (lưu tại `f01_direct_locate_proof` trong `poc_d1_results.json`).

---

## 2. So sánh Baseline `Valhalla 3.9.2` vs Patched `Valhalla-VN` (50 Tuyến Khó VN)

Bộ benchmark [vn_50_routes.json](../../tests/poc_d1/vn_50_routes.json) được chấm bằng [poc_d1_eval.py](../../scripts/poc_d1/poc_d1_eval.py) với hàm `_check_motorway_edges` **fail-closed** (bắt buộc HTTP `200`, `edges > 0`, kiểm đồng thời `motorway`, `banned_tunnel`, `banned_elevated`, truyền đủ `costing_options` và khóa allowlist theo `way_id` đã audit):

| Cấu hình (`Valhalla 3.9.2`) | Tuyến PASS | Lỗi Valhalla `442` | Tuyến vi phạm cao tốc/hầm | Anti-ZigZag (`reranked`) | `min_traced` | `P50` | `P95` |
| :--- | :---: | :---: | :---: | :---: | ---: | ---: | ---: |
| **Baseline `motorcycle`** *(ghi Vòng 1, trước mở rộng `R13`)* | `47 / 50` | **`1`** (`R07`, HTTP `400/442`) | **`2`** (`R15`, `R19`) | *N/A* (không gọi `alternates`) | *N/A* | `99.7 ms` | `310.7 ms` |
| **Baseline `motor_scooter`** *(ghi Vòng 1)* | `50 / 50` | `0` | `0` | *N/A* | *N/A* | `62.8 ms` | `278.6 ms` |
| **Patched `Valhalla-VN` (Vòng 2, `motorcycle` thuần)** | **`50 / 50`** | **`0`** | **`0`** | **`0` lỗi (`7` tuyến reranked)** | **`25` cạnh** | **`54.4 ms`** | **`300.4 ms`** |

**Đối chiếu các tuyến trọng điểm (Vòng 2):**
- **`R15` (Long Biên → Hải Phòng):** Baseline `motorcycle` dính **24 nhãn cạnh motorway** (`4` nhãn `CT.01/CT.37/QL.1` + `20` nhãn Cao tốc **CT.04 Hà Nội – Hải Phòng**). **Patched Vòng 2** đi QL.5 (`118.47 km`, `131.9 phút`, `1,027` cạnh traced, **`0` vi phạm**).
- **`R19` (Đà Nẵng → Tam Kỳ):** Baseline `motorcycle` dính **54 nhãn cạnh Cao tốc CT.01 Đà Nẵng – Quảng Ngãi & Hầm Núi Eo**. **Patched Vòng 2** đi QL.1A (`72.13 km`, `77.6 phút`, `550` cạnh traced, `rerank=True`, **`0` vi phạm**).
- **`R07` (Hẻm 3 xuyệt Lê Văn Sỹ Q3 → Sân bay Tân Sơn Nhất):** Baseline lỗi Valhalla `442` (HTTP `400`). **Patched Vòng 2** loại bỏ hoàn toàn bypass `motor_scooter`, dùng **`costing: motorcycle` thuần** ở Tier 3 (`radius=600m`, `minimum_reachability=200`, `search_filter: min_road_class=residential`) → **PASS (`4.38 km`, `5.4 phút`, `104` cạnh traced, `0` vi phạm)**.
- **`R11` (An Phú → Long Thành):** **PASS (`41.88 km`, `56.2 phút`, `656` cạnh traced, `0` cạnh motorway, `0` đường dẫn)**.
- **`R13` (Phú Lý → Tam Điệp — hành lang CT.01 & Cao Bồ – Mai Sơn `120 km/h`):** **PASS (`55.71 km`, `64.0 phút`, `440` cạnh traced, `rerank=True`, `0` vi phạm)**.
- **Anti-ZigZag Ranker** (ràng buộc cứng `time <= 1.05 × fastest_time`, ưu tiên ít khúc rẽ nhất) đã kích hoạt chọn tuyến tối ưu hơn trên **`7` tuyến thật**: `R06, R09, R13, R17, R19, R24, R33`. Các tuyến `R01`, `R02`, `R04`, `R20` (qua Đèo Hải Vân, tránh Hầm), `R25` (tránh Vành đai 3 trên cao) đều **PASS (`tier=1`)**.

---

## 3. Đo Thực tế 34 Gói Tỉnh Mới (Nghị quyết 202/2025/QH15) & `SQLite FTS5`

Toàn bộ `734` tile Valhalla-VN (`1.1 GiB` raw, **`423.34 MB` gzip** toàn quốc) + `SQLite FTS5` (`366,054` bản ghi) được đo trực tiếp qua `run_poc_d1.py --tiles-dir --poi-jsonl` vào `province_packs.json`:
- **National Backbone `L0+L1` (tải 1 lần dùng chung):** `176.35 MB` raw → **`65.59 MB` gzip**.
- **Gói `L2 0.25°` theo tỉnh (khuyên dùng cùng Backbone):** Nhỏ nhất **`4.71 MB`** (`Cao Bằng`), trung vị **`23.80 MB`**, lớn nhất **`63.11 MB`** (`Phú Thọ` do bbox chữ nhật chồng tile Hà Nội).
- **Standalone `L2+L1+L0` gộp từng tỉnh:** Nhỏ nhất **`7.92 MB`**, trung vị **`37.19 MB`**, lớn nhất **`79.28 MB`** (`13/34` tỉnh vượt ngưỡng `45 MB` → ghi nợ `D-007` cắt đa giác & tắt `bicycle/pedestrian` ở `M2`).
- **Offline `SQLite FTS5` toàn quốc (`366,054` docs):** `51.36 MB` raw → **`14.40 MB` gzip** (trung bình **`0.42 MB` / tỉnh**).

| Tỉnh/Thành (1–17) | Tiles | Standalone gz | L2-only gz | Tỉnh/Thành (18–34) | Tiles | Standalone gz | L2-only gz |
| :--- | ---: | ---: | ---: | :--- | ---: | ---: | ---: |
| An Giang | 42 | 17.52 MB | 8.83 MB | Khanh Hoa | 31 | 12.07 MB | 8.08 MB |
| Bac Ninh | 22 | 61.91 MB | 45.21 MB | Lai Chau | 44 | 9.55 MB | 6.82 MB |
| Ca Mau | 27 | 11.51 MB | 9.29 MB | Lam Dong | 92 | 48.91 MB | 37.02 MB |
| Can Tho | 41 | 37.22 MB | 23.69 MB | Lang Son | 30 | 35.97 MB | 22.16 MB |
| Cao Bang | 30 | 7.92 MB | 4.71 MB | Lao Cai | 58 | 50.17 MB | 30.30 MB |
| Da Nang | 49 | 21.20 MB | 14.67 MB | Nghe An | 51 | 33.32 MB | 22.08 MB |
| Dak Lak | 70 | 29.31 MB | 19.42 MB | Ninh Binh | 23 | 39.44 MB | 25.67 MB |
| Dien Bien | 49 | 10.76 MB | 7.89 MB | Phu Tho | 35 | 79.28 MB | 63.11 MB |
| Dong Nai | 45 | 58.88 MB | 44.25 MB | Quang Ngai | 68 | 37.16 MB | 23.13 MB |
| Dong Thap | 27 | 28.79 MB | 17.65 MB | Quang Ninh | 40 | 44.09 MB | 29.75 MB |
| Gia Lai | 70 | 36.46 MB | 23.90 MB | Quang Tri | 46 | 23.37 MB | 11.05 MB |
| Ha Noi | 21 | 75.32 MB | 54.70 MB | Son La | 74 | 54.86 MB | 32.38 MB |
| Ha Tinh | 30 | 28.29 MB | 16.95 MB | Tay Ninh | 39 | 54.19 MB | 40.76 MB |
| Hai Phong | 25 | 53.18 MB | 38.86 MB | Thai Nguyen | 36 | 56.75 MB | 37.67 MB |
| Ho Chi Minh | 40 | 66.47 MB | 52.26 MB | Thanh Hoa | 52 | 38.92 MB | 24.50 MB |
| Hue | 26 | 15.01 MB | 9.78 MB | Tuyen Quang | 51 | 45.08 MB | 27.40 MB |
| Hung Yen | 21 | 68.56 MB | 47.94 MB | Vinh Long | 30 | 32.19 MB | 18.66 MB |

---

## 4. Benchmark `Meilisearch CE v1.60.2` trên 500 Truy vấn Độc nhất (Chấm Chặt Tên + Tỉnh)

Nạp **`366,050`** bản ghi POI/đường đã gán tỉnh qua bước hậu xử lý Docker đối chiếu **đa giác hành chính OSM thật sau sáp nhập 2025** (`admin.sqlite`, `356,152` polygon hits, sửa `46,454` POI lệch tỉnh so với bbox) + folding `Ð/ð` (`U+00D0/U+00F0`) ở cả index & query (sẽ hợp nhất vào ETL `M2` theo `D-008`), tách tiền tố `đường/phố/hẻm/ngõ/số nhà`, index trong `130.7s` (`usedIndexSize = 429.6 MiB`). Bộ [vn_500_queries.json](../../tests/poc_d1/vn_500_queries.json) có **`500/500` truy vấn độc nhất** (`0` trùng lặp, `0` lỗi chính tả, phủ đủ 23 tỉnh sáp nhập); 4 nhóm không ghi tên tỉnh dùng GPS tie-breaker theo tâm tỉnh (`_geoPoint` sau `exactness`), còn nhóm `reform_legacy`/`reform_new` chạy **thuần văn bản không dùng GPS tie-breaker**:
- **Tổng hợp 500 truy vấn (chấm chặt đồng thời `name/street` VÀ `province_new`):** **Strict Recall@5 = `90.2%` (`451/500`)** (vượt ngưỡng `>= 85%`), **Strict Recall@1 = `86.4%` (`432/500`)**, **Name-only Recall@5 = `94.2%`**, **`P50 = 7.0 ms`**, **`P95 = 29.0 ms`**.
- **Theo nhóm (Strict / Name-only):** `multi_slash_alley` (`100q`): **`96.0%` / `100.0%`** | `vn_abbreviations` (`100q`): **`96.0%` / `97.0%`** | `d_folding` (`120q`): **`91.7%` / `100.0%`** | `user_feedback` (`20q`): **`85.0%` / `90.0%`** | `reform_legacy` 63 tỉnh cũ (`80q`, không GPS): **`82.5%` / `85.0%`** | `reform_new` 34 tỉnh mới (`80q`, không GPS): **`82.5%` / `85.0%`**.
- **Đối chiếu trung thực các ca phản hồi người dùng (`headline_queries`):**
  - **PASS chính xác cả tên lẫn tọa độ:** `Q001` (`94 Nguyen Van Kinh` → `Nguyễn Văn Kỉnh`, TP.HCM `10.7729, 106.7558`), `Q005` (`Phan Van Chuong Quan 7` → `Phan Văn Chương`, TP.HCM `10.7242, 106.7203`), `Q007` (`duong Ngo Quyen Hai Duong` → `Đường Ngô Quyền`, TP Hải Dương / Hải Phòng `20.9490, 106.3102`), `Q009` (`QL 4D Lao Cai` → `Quốc lộ 4D`, Lào Cai), `Q010` (`Cho Ben Thanh` → `Chợ Bến Thành`, TP.HCM `10.7726, 106.6993`).
  - **Các ca hạn chế minh bạch (ghi nợ `D-008` cho `M2`):** `Q006` (`Cau Tu Phu Hai Duong`) và `Q008` (`Soi Tien Lao Cai`) chưa có POI trên OSM (chấm **MISS** trung thực, không còn false-positive); `Q003/Q004` (`Hoàng Cầm Thủ Đức`) trả Top-1 `Hoàng Cầm` ở Vũng Tàu (`10.336, 107.083`, cùng tỉnh `Ho Chi Minh` sau sáp nhập) còn `Đường Hoàng Cầm QL.1K` Thủ Đức nằm trong Top-5; `Q002` (`94 Nguyễn Văn Kỉnh Thạnh Mỹ Lợi`) trả sai Top-1 do thiếu token tên phường trong OSM — cần hợp nhất Overture Places + phường/xã ở `M2`.

---

## 5. Phạm vi Chuyển tiếp `M2` (Nợ Kỹ thuật trong `DEBT.md`) & Bằng chứng Kiểm chứng (`G0-3`)
- **Nợ kỹ thuật đã đăng ký rõ trong `DEBT.md` để xin duyệt ngoại lệ `G0-3`:** `D-007` (build `Planetiler` PMTiles trên CI `>= 8 GB` RAM + cắt đa giác 34 tỉnh + Geofabrik full PBF có `admin_level=2 VN` cho `vn_default_speeds.json`) và `D-008` (hợp nhất Overture Places + phường/xã + từ điển alias VN).
- **Lệnh kiểm chứng thực thi Vòng 2:**
  - `python scripts/poc_d1/run_poc_d1.py --verify` → **`8/8 PASS`** (gồm đối chiếu `vn_pbf_tools.py` SHA-256 & 50/50 `traced_edges_count > 0`).
  - `lua5.4` parity test cho [vn_motorway_patch.lua](../../scripts/poc_d1/vn_motorway_patch.lua) → **`10/10 PASS`** (gồm UTF-8 Title Case/ALL CAPS `Hầm Đèo Cả`, `HẦM HẢI VÂN`, `Vành Đai 3 Trên Cao`, `CẦU CẠN VÀNH ĐAI 2`, `Cao Bồ - Mai Sơn 120`, `CT.29 60km/h`, `moped=no`, `bollard`).
  - `python -m pytest tests/ -q` → **`81/81 PASS`** (`73` governance + `8` PoC-D1).
  - `python scripts/gate_local.py --strict --lane=AG-0` → **`8/8 PASS`** (`0` violations).
