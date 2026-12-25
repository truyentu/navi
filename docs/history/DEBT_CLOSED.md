# DEBT_CLOSED.md — Lịch sử Nợ Kỹ thuật Đã Đóng (`Archive`)

**Trạng thái:** `[ARCHIVE]` • **Cập nhật:** 26/12/2026  
*(Các mục `D-XXX` sau khi đạt Exit Condition tại `DEBT.md` sẽ được chuyển nguyên dòng sang bảng này kèm ngày đóng và bằng chứng.)*

| ID | Ngày đóng | Mô tả tóm tắt | Bằng chứng Đóng |
| :--- | :---: | :--- | :--- |
| **`D-006`** | 18/12/2026 | Workflow `.github/workflows/ios-build.yml` trên runner GitHub Actions `macos-15` cho `mobile-ios` & `NaviCore.xcframework` (`M1-G1.1`). | Commit `dc5fa48`, R2 dual review PASS, `111/111` pytest & `gate_local --strict` `9/9` PASS; GitHub Actions Run `50296321908` (`macos-15`) PASS `2/2` job (`Xcode 16.4`, `Swift 6.1.2`, `iPhone 16` Simulator, `SwiftStub` `arm64-apple-ios17.0-simulator` link + smoke `7/7` valid UWP & `3/3` invalid envelope; `rust-ios-xcframework` `13s` PASS) và Run `50296321894` (`ubuntu-latest`) PASS. *(Ghi chú Wave 2: nối bước đóng gói `NaviCore.xcframework` thật khi `AG-2` hoàn tất `M1-C4`.)* |
| **`D-014`** | 26/12/2026 | Race Wave 1 trên CI Linux: `WatchAutoYieldTimer` đọc clock cũ khiến `BleV2FallbackAdapter` ghi đè lùi `idleSinceMs` và nhả phiên BLE trước 30s; 11 điểm tạo `WatchTransportCoordinator` trong 4 file test chưa tiêm clock/scope giả (`W2-A1` (b)). | Commit `05b0746` + `29fe849`, merge `cca1dd3`; soát chéo R2 vai spec COMPLIANT & vai code APPROVED (agent thường, máy không cài `brand-*-reviewer`); `155/155` test Android PASS; test hồi quy đỏ với adapter cũ, xanh với adapter mới; `gate_local --strict` `9/9` PASS; `android-build` PASS `2/2` job trên lane (`51832288420`) và `main` (`51834272194`). Chủ dự án chấp nhận ngoại lệ 7 file/unit. |
