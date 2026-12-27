# Caller Guard - Chặn Cuộc Gọi

Ứng dụng iOS giúp **chặn cuộc gọi rác** (theo số điện thoại, đầu số, nhập nhiều số) và **gắn nhãn nhận diện người gọi (Caller ID)** trực tiếp trên iPhone thông qua Apple CallKit (`Call Directory Extension`), hoạt động **100% ngoại tuyến** và không thu thập dữ liệu người dùng.

## Tính năng chính

- **Chặn cuộc gọi & Gắn nhãn Caller ID**:
  - Chặn **1 số điện thoại**, chặn **theo đầu số** (tối đa 1.000.000 số/quy tắc), hoặc **nhập hàng loạt** nhiều số cùng lúc.
  - Gắn nhãn cảnh báo cuộc gọi đến (VD: *Quảng cáo*, *Shipper*, *Tài chính*, *Spam*) mà không cần chặn hẳn.
  - Ghi chú, chỉnh sửa, tìm kiếm, chống trùng và bật/tắt tạm thời từng quy tắc.
- **Tối ưu hiệu năng iOS**:
  - **Nạp tăng dần (Incremental Loading)** cho cả danh sách chặn và danh sách gắn nhãn Caller ID theo khoảng số `[start, end]`, không nạp mảng lớn vào RAM.
  - Tự động chuẩn hoá số nội địa theo **mã quốc gia mặc định** (mặc định Việt Nam `+84`, hỗ trợ đổi sang `+1`, `+81`, `+82`, `+44`, `+61`, `+65`, `+66`).
- **Tiện ích & Cài đặt**:
  - Song ngữ **Tiếng Việt / English** và giao diện **Theo hệ thống / Sáng / Tối** đổi tức thì.
  - **Sao lưu & Khôi phục** danh sách quy tắc dưới dạng file JSON (`CallerGuard-Backup.json`).
  - Pop-up nhắc và mở thẳng **Cài đặt ▸ Ứng dụng ▸ Điện thoại ▸ Chặn cuộc gọi & Nhận dạng** khi phần mở rộng chưa được bật.

## Cấu trúc dự án

```text
CallerGuard/
├── CallerGuard/
│   ├── MyApp.swift                   # Entry point & Splash Screen
│   ├── ContentView.swift             # BlockedView, AddBlockView, SettingsView
│   ├── BlockStore.swift              # AppSettings, BlockStore, JSON Backup
│   ├── Localizable.xcstrings         # Đa ngôn ngữ (vi / en)
│   └── Assets.xcassets               # AppIcon & LaunchIcon
├── CallDirectoryExtension/
│   ├── CallDirectoryHandler.swift    # CXCallDirectoryProvider (incremental sync)
│   ├── Info.plist
│   └── CallDirectory.entitlements
├── CallerGuard.entitlements
└── CallerGuard.xcodeproj
```

## Yêu cầu & Cài đặt

- **Xcode** (iOS 17.0+)
- **iPhone thật** (Call Directory Extension không hoạt động trên iOS Simulator)

### Các bước chạy trên iPhone thật

1. Mở `CallerGuard.xcodeproj` trong Xcode.
2. Kiểm tra **Signing & Capabilities** ở cả 2 target (`CallerGuard` và `CallDirectory`):
   - Chọn **Team** của bạn.
   - Đảm bảo cả 2 target dùng chung App Group `group.com.qcaller.shared` (nếu đổi tên App Group hoặc Bundle ID, hãy cập nhật tương ứng trong `BlockStore.swift` và `CallDirectoryHandler.swift`).
3. Chọn thiết bị iPhone thật và bấm **Run (`⌘R`)**.
4. Trên iPhone, vào **Cài đặt ▸ Ứng dụng ▸ Điện thoại ▸ Chặn cuộc gọi & Nhận dạng** và bật **Caller Guard**.

## Quyền riêng tư

Mọi quy tắc chặn và gắn nhãn đều được lưu cục bộ trong App Group trên thiết bị. Ứng dụng không kết nối mạng, không đọc danh bạ hay lịch sử cuộc gọi, và không thu thập bất kỳ dữ liệu cá nhân nào.

## Giấy phép

Phát hành theo giấy phép [MIT License](LICENSE).
