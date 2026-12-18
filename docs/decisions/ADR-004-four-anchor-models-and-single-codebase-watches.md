# ADR-004: Chiến lược 4 Anchor Model Chuẩn Vàng & Single-Codebase `watches/`

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không)* • **Risk Tier:** `R2`

## Bối cảnh
Phát triển dàn trải 38+ model đồng hồ cùng lúc hoặc code trước trên mẫu flagship thừa RAM (`Watch S4/S5`, `GT 6 Pro`, `Balance 2`, `FR 265`) sẽ gây nổ OOM, vỡ layout và sót lỗi SDK khi port xuống các mẫu đại trà (`Band 9/9 Pro`, `Fit 5`, `Bip 6`, `FR 165`), đồng thời làm đội chi phí mua phần cứng test.

## Quyết định
1. **Chốt 4 Anchor Model (1 Mẫu Neo / Hãng — Ngân sách Bench tối thiểu ~11,9 triệu VNĐ / 5 đồng hồ cho cả 2 đợt):**
   - **Xiaomi Vela (`v1.0`):** **`Smart Band 9`** (`192×490`, Anchor #1) **+ bắt buộc kèm `Smart Band 9 Pro`** (`336×480`, `1,71×` pixel trên cùng `16 MB PSRAM`, `DPR=2.1` — vực gãy OOM không thể giả lập).
   - **Huawei Lite Wearable (`v1.0`):** **`Watch Fit 5`** (`408×480`, HOS 5/6 Lite — 1 máy đủ build 12 mẫu Lite; tùy chọn QA thêm `GT 5`).
   - **Amazfit Zepp OS 5.0 (`v1.1`):** **`Bip 6`** (`390×450`, `R=86`, API 4.2, 2 nút, khóa JS heap `≤ 1,5–2 MB` bảo vệ lô `v1.0 32 MB`; tùy chọn QA thêm `Active 2 Round`).
   - **Garmin Connect IQ (`v1.1`):** **`Forerunner 165`** (`390×390` AMOLED, `768 KB`, 5 nút+touch — 1 máy duy nhất là đủ, thay `FR 265` tiết kiệm ~4,8 triệu VNĐ).
2. **Kiến trúc Single-Codebase `watches/` (`shared/` + `targets/`):**
   - `watches/xiaomi-vela/`: 1 codebase dùng `conditional-compilation-webpack-plugin` + `cross-env` + `--enable-jsc`, `deviceTypeList: ["watch"]`, xuất 3 `.rpk` (`designWidth: 192 / 336 / 466`).
   - `watches/huawei-lite-js/`: build bằng **DevEco Studio 3.1 (`compatible: 6`)** xuất 1 `.app` chứa **2 thin entry HAP** (`"408*480"` & `"466*466"`) dùng chung `100%` `shared/` ES5.1 + lõi biên dịch 2 đích `watches/huawei-shared-core/` (`M15`, 0 SDK import) cho tương lai `v1.2` ArkTS.
   - `watches/amazfit-zeppos/`: 1 `.zab` (`4 targets`), Direct BLE `mstConnect` chạy **100% trong Foreground Page** + **`pauseDropWristScreenOff({ duration: 0 })`**.
   - `watches/garmin-monkeyc/`: 1 `.iq` (`monkey.jungle` `excludeAnnotations`), peak RAM `< 380–420 KB` & `onUpdate() < 80k` ops (`guard has :gyro`, cấm map phím giữa Venu 3).

## Hệ quả & Ràng buộc Bất biến
- Toàn bộ các bẫy SDK trên được mã hóa thành luật tĩnh **HARD FAIL** trong `WatchSafetyTokenScanGate`.
- Điện thoại Bench bắt buộc có **iPhone RAM 4–6 GB** (tái hiện sớm iOS Jetsam) + 1 Android GMS + 1 Android nội địa CN.
