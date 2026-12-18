# ADR-002: Lõi Dẫn đường Việt Nam (`Valhalla-VN` + `Ferrostar` + 34 Tỉnh R2 + Local Decree 168)

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không)* • **Risk Tier:** `R3`

## Bối cảnh
Gọi Google Maps API trả phí (`TWO_WHEELER`) tốn `6.200–68.000 USD/tháng` (ở 10k–100k MAU), phá sản mô hình gói bán đứt 89.000 VND. Đồng thời dữ liệu OSM Việt Nam gốc có 4 lỗi nghiêm trọng cho xe máy: lọt cao tốc (`615` đoạn `motor_vehicle=yes`), lỗi `442` trong hẻm nhỏ, tuyến zig-zag (`QL.4D` Lào Cai) và địa giới hành chính mới `63 → 34` tỉnh (01/07/2025).

## Quyết định
1. **Routing Engine:** **`Valhalla-VN` (3.9.2/3.9.3)** tự host (VN Active-Active Primary + SG Failover) + **`Ferrostar v0.61`** + **`Rallista/valhalla-mobile`** Offline (tự fallback `< 200 ms` khi `5xx/429/Timeout/-1011`). Áp đủ 4 bản vá VN (Lua/admin/blacklist/speeds), `maneuver_penalty: 12`, `alternates: 2` + Anti-ZigZag Ranker + 3-Tier Anti-442 (`35m→150m→400m` + `WalkLastMile`).
2. **Tìm kiếm 3 Tầng (`0 USD`-First):** Share Link (`/maps/dir/...` + GPX/KML + `geo:`) → **`Meilisearch CE` / `SQLite FTS5`** (xử lý `đ→d` & 63→34 tỉnh, debounce `300–350 ms`, CGNAT-safe) → tùy chọn ≤ 5% B2B fallback.
3. **Bản đồ & Offline 34 Tỉnh:** `MapLibre Native` + `maplibre/martin` + **Cloudflare CDN Free / R2 (`0 USD` egress)** phát **34 gói tỉnh (`15–45 MB`) + ô tĩnh `0.25°` Valhalla** (`0` CPU động).
4. **Cảnh báo Nghị định 168:** Tệp nhị phân R-Tree cục bộ `< 500 KB` (`0 ms` offline), lọc 3 lớp, kiểm tra chẵn/lẻ `P.131b/c` & khung giờ cấm hoàn toàn trên máy + Personal Pin có hiệu lực ngay.

## Hệ quả & Ràng buộc Bất biến
- **FinOps:** `75 USD/tháng` (10k MAU) → `157–225 USD` (50k) → `238–368 USD` (100k), giữ biên lợi nhuận gộp **> 93,5%**.
- **Cấm:** Tuyệt đối không lưu trữ/cache kết quả geocoding Google Maps (vi phạm TOS); tách sạch lỗi mạng/server khỏi `442`; kế hoạch fork CMake `valhalla-mobile` nội bộ theo dõi tại `D-005` (`v1.2`).
