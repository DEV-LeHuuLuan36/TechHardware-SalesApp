# TechHardware Sales App (Flutter)

Ứng dụng Flutter dành cho nhân viên sales. Kết nối đến backend
[TechHardware-Ecosystem](https://github.com/DEV-LeHuuLuan36/TechHardware-Ecosystem)
qua HTTPS. App không lưu dữ liệu sản phẩm cục bộ — mọi truy vấn đi
qua backend.

Chức năng thực sự có trong app:

- **Đăng nhập** bằng tài khoản có role `SALES`. Gọi
  `POST /api/v1/auth/login`, xác minh role qua `GET /api/v1/auth/me`.
  JWT token lưu trong `flutter_secure_storage` (mã hóa AES-256).
- **Ghi nhớ đăng nhập** — checkbox tùy chọn lưu username, không lưu
  mật khẩu. Khi mở lại app, form đăng nhập tự điền username, người
  dùng vẫn phải nhập mật khẩu.
- **Chat hỏi đáp streaming** — gọi `GET /api/v1/assistant/ask/stream`
  bằng Server-Sent Events. App parse SSE từng phần và hiển thị các
  trạng thái `queued`, `generating`, `heartbeat`, `final`, `error`.
- **Đăng xuất** — xóa token JWT, quay về màn đăng nhập.

App không có: tra cứu sản phẩm trực tiếp, đặt hàng, thanh toán,
quản lý tài liệu, quản trị. Những chức năng đó nằm ở
[TechHardware-Ecosystem](https://github.com/DEV-LeHuuLuan36/TechHardware-Ecosystem).

---

## 1. Yêu cầu môi trường

| Thành phần | Phiên bản | Ghi chú |
|---|---|---|
| Flutter SDK | 3.24.x trở lên | `flutter --version` để kiểm tra. |
| Dart SDK | 3.5.x trở lên | Đi kèm Flutter. |
| Android SDK | API 21+ | Theo `android/app/build.gradle.kts`. |
| Java | 17 | Yêu cầu build APK. |
| Android Studio | Hedgehog (2023.1) trở lên | Hoặc chỉ cần Android SDK + command line tools. |
| Backend | TechHardware-Ecosystem đang chạy | Bắt buộc, app không hoạt động độc lập. |

Kiểm tra nhanh:

```powershell
flutter --version
flutter doctor
```

`flutter doctor` phải báo Android toolchain OK trước khi build.

---

## 2. Cài đặt

### 2.1. Clone

```powershell
git clone https://github.com/DEV-LeHuuLuan36/TechHardware-SalesApp.git
cd TechHardware-SalesApp
```

### 2.2. Cài dependency

```powershell
flutter pub get
```

Lệnh này đọc `pubspec.yaml`, tải các package về máy và cập nhật
`pubspec.lock`.

### 2.3. Cấu hình API URL

Backend URL được cấu hình trong `lib/core/app_config.dart` qua
`String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000')`:

```dart
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
}
```

Mặc định trỏ về `http://10.0.2.2:8000` (alias của Android Emulator trỏ về
`127.0.0.1:8000` trên máy host). Khi chạy trên thiết bị thật hoặc build
release, truyền URL bằng cờ `--dart-define=API_BASE_URL=...`:

- **Emulator Android trên cùng máy với backend**: dùng giá trị mặc định
  `http://10.0.2.2:8000`.
- **Thiết bị thật cùng mạng LAN với backend**: dùng IP LAN của máy
  dev, ví dụ `--dart-define=API_BASE_URL=http://192.168.1.10:8000`.
- **Thiết bị thật / release build qua HTTPS (Cloudflare Tunnel hoặc domain
  chính thức)**: truyền `--dart-define=API_BASE_URL=https://api.example.com`.

App chỉ chấp nhận URL HTTPS với chứng chỉ hợp lệ cho thiết bị thật;
backend local qua HTTP chỉ dùng được khi bật `android:usesCleartextTraffic`
trong `AndroidManifest.xml` (mặc định là `false`).

Vì `apiBaseUrl` là hằng số compile-time (`const`), cần chạy lại
`flutter run` hoặc `flutter build` với `--dart-define=API_BASE_URL=...`
mỗi khi đổi URL.

---

## 3. Chạy trên thiết bị / emulator

### 3.1. Liệt kê thiết bị

```powershell
flutter devices
```

Nếu chưa có thiết bị:

- **Emulator Android**: mở Android Studio → Device Manager → tạo
  AVD rồi Start.
- **Thiết bị thật**: bật USB debugging trong Developer Options, kết
  nối qua USB, chạy `adb devices` để xác nhận.

### 3.2. Chạy debug

```powershell
flutter run
```

Lệnh build debug, cài lên thiết bị / emulator đầu tiên trong danh
sách `flutter devices`, và bật hot reload. Để chỉ định thiết bị:

```powershell
flutter run -d <device-id>
```

Lần đầu chạy mất vài phút để build. Sau đó hot reload gần như tức
thì khi sửa Dart code.

### 3.3. Đăng nhập thử

Khi app mở, màn hình đăng nhập yêu cầu:

- **Username**
- **Password**

Dùng một tài khoản sales đã seed từ
[TechHardware-Ecosystem](https://github.com/DEV-LeHuuLuan36/TechHardware-Ecosystem)
(ví dụ `sales` / `Sales@2026` ở môi trường dev). Tài khoản không
phải role `SALES` bị từ chối ngay sau khi đăng nhập thành công.

---

## 4. Build APK release

Khi build release, truyền URL backend thực tế qua `--dart-define=API_BASE_URL=...`:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://api.example.com
```

APK nằm ở `build/app/outputs/flutter-apk/app-release.apk`. Build
này dùng debug signing key — chỉ phù hợp để phát cho nhóm dev /
nhân viên nội bộ thử. Để phát hành, cấu hình signing key riêng
trong `android/app/build.gradle.kts` (xem comment `TODO` trong
file).

Các biến Dart-define có thể truyền cho build:

```powershell
flutter build apk --release `
  --dart-define=API_BASE_URL=https://api.example.com `
  --dart-define=SSE_IDLE_TIMEOUT_SECONDS=120 `
  --dart-define=SSE_TOTAL_TIMEOUT_SECONDS=600
```

Các biến này ghi đè timeout SSE mặc định (90 giây idle, 300 giây
tổng).

Có thể tách APK theo ABI để giảm kích thước:

```powershell
flutter build apk --release --split-per-abi
```

Output nằm ở `build/app/outputs/flutter-apk/app-<abi>-release.apk`.

---

## 5. Cài / cập nhật APK bằng adb

Trước tiên xác nhận thiết bị đang kết nối:

```powershell
adb devices
```

### 5.1. Cập nhật không xóa dữ liệu

Dùng `install -r` (reinstall, giữ dữ liệu):

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

Cờ `-r` giữ nguyên dữ liệu người dùng (token đã lưu, ghi nhớ
đăng nhập, cài đặt). Dùng cách này cho mọi lần cập nhật trừ khi
có lý do phải xóa sạch.

### 5.2. Cài mới lần đầu

Nếu thiết bị chưa từng cài app, có thể dùng:

```powershell
adb install build\app\outputs\flutter-apk\app-release.apk
```

### 5.3. Khi nâng version lớn cần reset dữ liệu

Nếu thay đổi schema `flutter_secure_storage` hoặc cần xóa mọi
trạng thái local, gỡ rồi cài lại:

```powershell
adb uninstall vn.techhardware.sales
adb install build\app\outputs\flutter-apk\app-release.apk
```

**Cảnh báo**: `adb uninstall` xóa toàn bộ dữ liệu local của app,
gồm token JWT đã lưu. Người dùng phải đăng nhập lại. Không dùng
lệnh này như bước bắt buộc khi cập nhật thông thường.

---

## 6. Phụ thuộc backend

App gọi ba endpoint:

| Endpoint | Mục đích |
|---|---|
| `POST /api/v1/auth/login` | Đăng nhập, trả JWT. |
| `GET /api/v1/auth/me` | Xác minh token + lấy role. |
| `GET /api/v1/assistant/ask/stream` | Chat streaming (SSE). |
| `GET /api/v1/health` | Kiểm tra kết nối. |

Đường dẫn tập trung ở `lib/core/api_paths.dart`. Base URL ở
`lib/core/app_config.dart`.

Khi backend thay đổi schema phản hồi, app sẽ trả lỗi mà không
tự phát hiện. Cập nhật contract ở
[TechHardware-Ecosystem/contracts](https://github.com/DEV-LeHuuLuan36/TechHardware-Ecosystem/tree/main/contracts)
và đồng bộ code Flutter tương ứng.

---

## 7. Lỗi kết nối / đăng nhập thường gặp

**App báo không kết nối được máy chủ.**

- Mở trình duyệt trên thiết bị, thử truy cập URL backend. Nếu
  trình duyệt cũng không vào được, vấn đề ở mạng / backend.
- `localhost` / `127.0.0.1` trên điện thoại **không trỏ về máy
  chạy backend**. Trên emulator dùng `10.0.2.2`. Trên thiết bị
  thật dùng IP LAN hoặc URL tunnel.
- Nếu dùng HTTP (không HTTPS) trên thiết bị thật, Android sẽ chặn
  vì `usesCleartextTraffic="false"`. Đổi sang HTTPS hoặc bật
  cleartext chỉ cho môi trường dev.

**Đăng nhập trả lỗi 401.**

- Sai username / password. Kiểm tra lại hoặc đặt lại qua Admin Web.
- Token cũ hết hạn. Đăng xuất rồi đăng nhập lại.

**Đăng nhập thành công nhưng bị từ chối ngay.**

- Tài khoản không có role `SALES`. App chỉ chấp nhận role SALES.

**Chat không phản hồi.**

- Backend có thể đang xử lý tác vụ nặng hoặc Ollama chưa sẵn sàng.
  App hiển thị `queued` hoặc `heartbeat` khi đang chờ.
- Kiểm tra log backend (`scripts/start_backend.ps1` redirect ra
  `uvicorn.out.log` nếu dùng cách chạy đó).
- Nếu quá thời gian SSE idle / total (mặc định 90s / 300s), app
  ngắt kết nối. Có thể build lại với
  `--dart-define=SSE_IDLE_TIMEOUT_SECONDS=...` để tăng.

**Tunnel bị chặn (403 TUNNEL_FORBIDDEN).**

- Backend chạy với `TUNNEL_ENFORCE=1` chỉ chấp nhận request đến
  qua URL tunnel công khai, không chấp nhận request local. Đăng
  nhập từ thiết bị phải đi qua tunnel.

---

## 8. Cấu trúc thư mục

```
lib/
├── main.dart                 Entry point + router
├── core/                     Hằng số cấu hình
│   ├── app_config.dart       Base URL backend
│   └── api_paths.dart        Tập trung đường dẫn API
├── models/                   Model dữ liệu
│   └── auth_user.dart
├── services/                 Business logic + IO
│   ├── auth_service.dart     /auth/login, /auth/me
│   ├── chat_service.dart     /assistant/ask/stream
│   ├── sse_parser.dart       Parse SSE → Stream
│   ├── remember_login_service.dart
│   └── secure_store.dart     Wrapper flutter_secure_storage
├── screens/                  UI chính
│   ├── login_screen.dart
│   └── chat_screen.dart
├── widgets/                  Component tái sử dụng
│   └── password_field.dart
└── theme/                    Design tokens, theme
android/                      Android project
ios/                          iOS project (chưa build)
```

---

## 9. Trạng thái iOS

Repo có cấu trúc mã nguồn iOS (thư mục `ios/` được tạo bởi
Flutter create). **Chưa build và chưa chạy thử trên thiết bị iOS
để xác nhận.** Một số giả định sau cần kiểm chứng trước khi phát
hành trên iOS:

- Cấu hình signing key trong Xcode.
- Info.plist đầy đủ quyền cần thiết.
- App Transport Security chấp nhận backend URL.
- Chứng nhận App Store nếu phát hành qua App Store.

Không nên coi iOS là đã hỗ trợ đầy đủ chỉ dựa trên việc thư mục
`ios/` tồn tại.
