# ADR-001: Shared Rust Core (`UniFFI` SDK Producer) + Thin Native SwiftUI & Jetpack Compose

- **Trạng thái:** `ACCEPTED / FROZEN` • **Ngày chốt:** 18/12/2026 • **Supersedes:** *(Không)* • **Risk Tier:** `R3`

## Bối cảnh
Ứng dụng phải chạy đồng thời **iOS & Android** với độ trễ định vị `< 250–400 ms`, xử lý thời gian thực GNSS + ZUPT + Barometer + R-Tree phạt nguội `0 ms` + nén Vector/Partial PNG + mã hóa Clean-Room Xiaomi BLE V2 (`HKDF/HMAC/AES-CCM/AES-CTR`), đồng thời gọi trực tiếp 100% SDK gốc của hệ điều hành và hãng đồng hồ (`CoreBluetooth`, `CLServiceSession`, `FLP 3DMA`, `WearEngine`, `xms-wearable`, `ConnectIQ`).

## Quyết định
1. **Dùng Shared Rust Core (`core-rust/`, `M02..M08`)** chứa toàn bộ logic lõi dẫn đường (`Ferrostar v0.61`), GNSS Fusion, SpeedCam R-Tree, bộ mã hóa/lập lịch `UWP-NAV v1`, Map Packer và Clean-Room BLE V2.
2. **Đóng gói Rust Core thành Binary SDK Producer (`M08`)** qua **`UniFFI`** khớp hợp đồng đóng băng `contracts/uniffi/navi_core.udl`, phát hành `NaviCore.xcframework` + `navi-core.aar` + `CORE_SDK_SHA256.txt`.
3. **Giao diện Mobile là Thin Native Shells:** **`SwiftUI`** (`mobile-ios/`, `M10`) và **`Jetpack Compose`** (`mobile-android/`, `M11`), dùng `MapLibre Native` cho bản đồ. Không dùng Flutter/React Native/KMP cho tầng lõi để tránh GC pause, bridge overhead và trễ SDK hãng.

## Hệ quả & Ràng buộc Bất biến
- **Lợi ích:** 1 bộ lõi Rust không GC, 0 sai lệch thuật toán giữa iOS & Android, dễ tách team/outsource nhờ ranh giới binary SDK.
- **Chi phí:** Cần runner **GitHub Actions `macos-15`** (hoặc máy Mac) để biên dịch `NaviCore.xcframework` và IPA.
- **Cấm:** Không viết logic định tuyến, ZUPT, crypto BLE V2 hay phân loại `UWP-NAV` bằng Swift/Kotlin; cấm `if model == "..."` trong `core-rust/`.
