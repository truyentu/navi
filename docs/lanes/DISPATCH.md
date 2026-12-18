# DISPATCH.md — Bảng Chỉ thị Sóng từ `AG-0` cho `AG-1..AG-5`

**Trạng thái:** `[WAVE 1 CLOSED — TAG wave-1 • CHUẨN BỊ KHỞI ĐỘNG WAVE 2 (M1-G1.3)]` • **Cập nhật:** 19/12/2026 • **Trần:** `≤ 120L`  
**Nền hiện hành:** `origin/main` @ **`tag wave-1`** ([ADR-006](../decisions/ADR-006-wave1-contracts-freeze-and-v101-cr-deferral.md), [Wave 2 Runbook](../plans/m1-wave2-integration-runbook.md)) • **Contracts:** **`contracts-v1.0.0`** *(chờ quyết định `D-009` cho `v1.0.1` ở đầu Wave 2)*.

> **Cách worker đọc nhanh:** `git fetch origin --tags && git show origin/main:docs/lanes/DISPATCH.md`

---

## 1. Kết quả Chốt Hàng đợi Merge DAG Wave 1 (`M1-G1.2` — 5/5 NÚT HOÀN TẤT)
- **`[x]` Nút #1 `lane/backend` (`AG-1`):** ĐÃ MERGE (`238fb39`, `29/29` backend test, CI `50326538597` PASS).
- **`[x]` Nút #2 `lane/core-rust` (`AG-2`):** ĐÃ MERGE (`947550b`, `68/68` cargo test, `macos-15` `50354658212` & `ci-gates` `50354658200` PASS).
- **`[x]` Nút #3 `lane/watches-v1` (`AG-5`):** ĐÃ MERGE (`9064f42`, `75/75` watch test, `WATCH_ARTIFACTS_SHA256.txt` 4 hash, CI `50354862376` PASS).
- **`[x]` Nút #4b `lane/mobile-android` (`AG-4`):** ĐÃ MERGE (`24e625b`, `153/153` Gradle test, dual-flavor `playStore` `0` external payment hits).
- **`[x]` Nút #4a `lane/mobile-ios` (`AG-3`):** ĐÃ MERGE (`9523062` từ `de33099`, `72/72` XCTest `macos-15` `50370027843` PASS, `brand-spec-reviewer` PASS & `brand-code-reviewer` **APPROVED `0/0/0`** + R3 sign-off).

---

## 2. Chỉ thị Đồng bộ Trước Khi Mở Wave 2 (`M1-G1.3`)
- **Tất cả 5 worktree (`AG-1..AG-5`) tạm giữ trạng thái nghỉ chờ kế hoạch Wave 2 chính thức từ `AG-0`.**
- Khi `AG-0` phát lệnh bắt đầu `M1-G1.3`, mỗi worker đồng bộ nhánh nền bằng lệnh (có xác nhận trước khi force-push nhánh worker):
  ```bash
  git fetch origin --tags && git rebase wave-1
  ```

## 3. Sơ đồ Phân công Dự kiến cho Wave 2 (`M1-G1.3` — Xem `DEBT.md` `D-009..D-012`)
- **`AG-0` (`main`):** Nâng cấp `.github/workflows/ios-build.yml` + Android NDK để đóng gói `NaviCore.xcframework` & `navi-core.aar` thật; chốt phương án `D-009` (`contracts-v1.0.1` hay dời `M2`).
- **`AG-2` (`lane/core-rust`):** Đóng `D-011` (`rustls` TLS cho `OnlineHttpProvider`, khóa hash `CORE_SDK_SHA256.txt`, pin `pinned_rpk_sha256` thật vào `profiles/xiaomi/*.json`).
- **`AG-3` (`lane/mobile-ios`) & `AG-4` (`lane/mobile-android`):** Thay sạch `SwiftStub`/`KotlinStub` → `NaviCore.xcframework` & `navi-core.aar`; khóa `D-010` (full 11-field profile JSON, `/v1/route` qua `NaviCoreSession::plan_route`, GNSS iOS `30.0 m`, framing `@system.interconnect`) & `D-012`.
- **`AG-5` (`lane/watches-v1`):** Chốt framing `@system.interconnect` với Mobile (`D-010`) và đóng gói watch artifact thật cho bench `PoC-H1`/`PoC-H2`.
- **`AG-1` (`lane/backend`):** Hỗ trợ kiểm thử E2E trên `backend/` thật (Valhalla + 9/9 endpoint) và chuẩn bị pipeline ETL `M2` (`D-007`/`D-008`).
