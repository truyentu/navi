# docs/structure/module-layout.md — Bản đồ Bố cục Monorepo & Quy tắc Cách ly

**Trạng thái:** `[TARGET]` (khung thư mục code tạo dần từ `M0` → `M1`; hiện tại `[CURRENT]` chỉ có `docs/`, `AGENTS.md`, `CURRENT_STATE.md`, `DEBT.md`, `shared_status/`, `gmap.md`) • **Cập nhật:** 18/12/2026

## 1. Bố cục Tầng Thư mục (`Modular Monorepo` — Ranh giới Cứng như Multi-Repo)
```text
navi2/
├── AGENTS.md / CURRENT_STATE.md / DEBT.md   # Quản trị sống (trần <=60L / 150L / 150L)
├── contracts/       [M01 • Tầng 0 • AG-0]   # Zero-dependency, đóng băng CONTRACTS_SHA256.txt
├── sim-mock/        [AG-0]                  # Mock tất định: phone / core / api cho 5 worker
├── core-rust/       [M02..M08 • AG-2]       # SDK Producer → XCFramework + AAR + CORE_SDK_SHA256.txt
├── profiles/        [M05 • AG-2]            # 38+ DeviceProfile JSON bất biến (không if-model trong core)
├── backend/         [M09 • AG-1]            # Valhalla-VN, 34 tỉnh R2, Meilisearch CE, Martin, Auth API
├── mobile-ios/      [M10 • AG-3]            # SwiftUI Thin Shell (chỉ tiêu thụ NaviCore.xcframework)
├── mobile-android/  [M11 • AG-4]            # Jetpack Compose Thin Shell (chỉ tiêu thụ navi-core.aar)
├── adapters/        [M10/M11/M14]           # Transport tách rời từng hãng+OS — CẤM import chéo!
├── watches/         [M12..M15 • AG-5]       # Single-codebase shared/ + targets/ + WATCH_ARTIFACTS_SHA256.txt
├── shared_status/   [AG-0..AG-5]            # Báo cáo riêng từng lane (<=100L/file, 0 merge conflict)
├── scripts/         [AG-0]                  # gate_local.py --strict, lock_rules.py, setup_worktrees.ps1
├── tests/           [AG-0]                  # 5 bộ golden-traces + 38+ Virtual Watch Simulators
├── docs/            [AG-0]                  # DUY NHẤT 1 cây tài liệu (điểm vào: docs/00_INDEX.md)
└── debug_output/    [gitignored]            # Toàn bộ log, probe, scratch (cấm rác ở root!)
```

## 2. Đồ thị Phụ thuộc DAG (`modules.json`) & Quy tắc Vertical Feature Slice
- **Nguyên tắc 1 chiều (Acyclic DAG):**
  - `M01 (Contracts)` không phụ thuộc bất kỳ module nào (`depends_on: []`).
  - `M02..M07` chỉ phụ thuộc `M01` (và nội bộ lõi Rust theo chiều `M05 → M06/M07`). `M08 (UniFfiSdk)` là cổng xuất duy nhất cho `M10 (iOS)` & `M11 (Android)`.
  - `M12 (Xiaomi Vela)` độc lập hoàn toàn với `M13 (Huawei Lite)` và `M14 (v1.1/v1.2)`.
  - `M13 (Huawei Lite JS)` và `M14 (Huawei NEXT ArkTS)` **tuyệt đối cấm import lẫn nhau** — chỉ cùng nhận mã sinh tĩnh từ `M15 (WatchHuaweiSharedCore)` vốn có `0` import SDK.
- **Tổ chức theo Vertical Feature Slice:** Trong `mobile-ios/`, `mobile-android/` và `backend/`, gom file theo tính năng (`features/routing/`, `features/search/`, `features/watch_dashboard/`, `features/ride_journal/`, `features/diagnostics/`) thay vì nhét hàng chục màn hình vào 1 thư mục `views/` khổng lồ.

## 3. Khả năng Tách Outsource / Multi-Repo trong 5 Phút (Chống God Project)
- Vì `mobile-ios` / `mobile-android` chỉ phụ thuộc **nhị phân đã băm `CORE_SDK_SHA256.txt`** + `contracts/`, và mỗi nhánh `watches/<vendor>` chỉ cần **`contracts/uwp-nav-v1/` + `sim-mock/navi-mock-phone/`**, bất kỳ lúc nào cần thuê ngoài 1 hãng đồng hồ hoặc tách repo độc lập đều cắt ra trong **5 phút** mà **0% rò rỉ mã lõi Rust/BLE V2** và **0% phải gỡ rối dependency**.
