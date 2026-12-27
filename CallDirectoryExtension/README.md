# CallDirectory Extension (`Caller Guard`)

Target `CallDirectory` đã được cấu hình sẵn trong `CallerGuard.xcodeproj` và tự động nhúng vào `CallerGuard.app/PlugIns/CallDirectory.appex`.

## Cấu hình hiện tại
- **Bundle ID**: `com.qcaller.app.CallDirectory` (phải trùng với `callDirectoryExtensionID` trong `CallerGuard/BlockStore.swift`).
- **App Group**: `group.com.qcaller.shared` (chia sẻ dữ liệu với app chính `CallerGuard`).
- **Đồng bộ tăng dần (Incremental)**:
  - Hỗ trợ cả **Chặn cuộc gọi** (`addBlockingEntry` / `removeBlockingEntry`) và **Gắn nhãn Caller ID** (`addIdentificationEntry` / `removeIdentificationEntry`).
  - Xử lý theo khoảng số `[start, end]` để tiết kiệm bộ nhớ trong giới hạn của iOS Extension.
  - Giới hạn đầu số: tối đa 6 chữ số còn thiếu (1.000.000 số) cho Chặn và 5 chữ số còn thiếu (100.000 số) cho Gắn nhãn.

## Kích hoạt trên iPhone thật
1. Cài app bằng Xcode (`⌘R`) lên iPhone thật (không hỗ trợ trên Simulator).
2. Mở **Cài đặt ▸ Ứng dụng ▸ Điện thoại ▸ Chặn cuộc gọi & Nhận dạng** và bật **Caller Guard**.
