# QuickDrop iOS Companion (ReplayKit + WebRTC)

Ứng dụng iOS chạy gốc ở cấp hệ điều hành (**ReplayKit Broadcast Upload Extension**), kết nối trực tiếp vào máy chủ **`wss://drop.teivt43.tech/ws`** để:
- **Phát màn hình iPhone trực tiếp lên máy tính / Android / trình duyệt web** tại `https://drop.teivt43.tech`.
- **Không bị ngắt khi thoát app, đổi sang ứng dụng khác, chơi game hay khóa màn hình** — chỉ dừng khi bạn tự bấm dừng truyền phát trên iPhone hoặc người xem bấm Dừng.
- **Chi phí 0đ:** không cần máy Mac (dùng GitHub Actions `macos-15` miễn phí build ra file `.ipa`) và không cần tài khoản Apple Developer $99/năm (cài trực tiếp lên iPhone từ Windows qua **Sideloadly** hoặc **SideStore**).

---

## Phần 1: Build file `QuickDropIOS.ipa` miễn phí trên Windows (không cần máy Mac)

1. Tạo một repository mới trên GitHub (ví dụ: `quickdrop-ios`, có thể để **Public** để dùng GitHub Actions macOS miễn phí không giới hạn).
2. Mở PowerShell tại thư mục `C:\Users\taivo\lan-drop\ios-companion` và đẩy mã nguồn lên repo vừa tạo:
   ```powershell
   cd C:\Users\taivo\lan-drop\ios-companion
   git init
   git add .
   git commit -m "Initial QuickDrop iOS ReplayKit companion"
   git branch -M main
   git remote add origin https://github.com/<TEN_GITHUB_CUA_BAN>/quickdrop-ios.git
   git push -u origin main
   ```
3. Mở tab **Actions** trên GitHub repo đó → chọn workflow **Build QuickDrop iOS IPA** (sẽ tự chạy sau khi push, hoặc bấm **Run workflow**).
4. Chờ khoảng **3–5 phút** để GitHub tự tải WebRTC XCFramework và biên dịch xong.
5. Vào bản chạy màu xanh → kéo xuống mục **Artifacts** → tải file **`QuickDropIOS-ipa`** về máy Windows và giải nén sẽ được file **`QuickDropIOS.ipa`**.

---

## Phần 2: Cài `QuickDropIOS.ipa` lên iPhone từ máy Windows (0đ)

### Cách A (Nhanh nhất — khuyến nghị để test ngay): Dùng **Sideloadly**
1. Cài **iTunes** (bản tải trực tiếp từ website Apple, không phải Microsoft Store) và **iCloud for Windows** nếu máy chưa có driver Apple Mobile Device.
2. Tải **Sideloadly** (Windows 64-bit) tại `https://sideloadly.io` và mở lên.
3. Cắm cáp USB nối iPhone với máy tính → bấm **Tin cậy máy tính này** trên iPhone.
4. Kéo thả file **`QuickDropIOS.ipa`** vào ô IPA của Sideloadly.
5. Nhập **Apple ID** (có thể dùng Apple ID phụ) → bấm **Advanced Options** → đảm bảo tùy chọn **Remove limitation on supported devices** không cần bật, để mặc định **Normal install** → bấm **Start**.
6. Nhập mật khẩu Apple ID và mã xác thực 2 bước (2FA) khi được hỏi → chờ hiện **Done**.

> **Lưu ý về App Extension & hạn 7 ngày của Apple ID miễn phí:**
> - Sideloadly sẽ tự ký cả app chính (`QuickDropIOS`) và extension (`QuickDropBroadcast`) và tự đồng bộ App Group.
> - Với Apple ID miễn phí, chứng chỉ có hạn **7 ngày**; bạn có thể bật **Wi-Fi Refresh** trong Sideloadly (hoặc dùng **SideStore** cài trên iPhone) để tự động gia hạn mỗi 7 ngày qua Wi-Fi mà không cần cắm cáp lại.

### Cách B (Tự gia hạn không cần bật máy tính): Dùng **SideStore**
1. Cài **SideStore** lên iPhone theo hướng dẫn tại `https://sidestore.io`.
2. Gửi file `QuickDropIOS.ipa` sang iPhone (qua chính `https://drop.teivt43.tech`!).
3. Mở **SideStore** → tab **My Apps** → dấu **`+`** → chọn `QuickDropIOS.ipa`.
4. Khi SideStore hỏi *"Keep App Extensions?"* → **BẮT BUỘC chọn `Keep App Extensions`** (vì ReplayKit chạy trong extension `QuickDropBroadcast`).

---

## Phần 3: Kích hoạt quyền chạy trên iPhone (chỉ làm 1 lần đầu)

1. **Tin cậy nhà phát triển:**
   - Mở **Cài đặt (Settings)** → **Cài đặt chung (General)** → **Quản lý VPN & Thiết bị (VPN & Device Management)** → chọn email Apple ID của bạn → bấm **Tin cậy (Trust)**.
2. **Bật Chế độ nhà phát triển (Developer Mode — bắt buộc từ iOS 16+):**
   - Mở **Cài đặt** → **Quyền riêng tư & Bảo mật (Privacy & Security)** → kéo xuống dưới cùng chọn **Chế độ nhà phát triển (Developer Mode)** → bật **ON** → iPhone sẽ khởi động lại và hỏi xác nhận một lần nữa.

---

## Phần 4: Cách sử dụng hằng ngày với `https://drop.teivt43.tech`

1. **Trên máy tính (hoặc điện thoại nhận):**
   - Mở `https://drop.teivt43.tech` → chuyển sang mục **Share màn hình** → nhập một mã phòng bất kỳ (ví dụ: **`4829`**) → bấm **Vào phòng**.
2. **Trên iPhone:**
   - Mở app **QuickDrop** vừa cài.
   - Nhập đúng mã phòng **`4829`** (trùng với máy tính).
   - Bấm nút xanh **"Bắt đầu phát màn hình iPhone"**.
   - Bảng truyền phát hệ thống của iOS hiện ra (đã chọn sẵn **QuickDrop Broadcast**) → bấm **Bắt đầu truyền phát (Start Broadcast)** (đếm ngược 3-2-1).
3. **Trên máy tính:**
   - Hộp thoại chấp thuận sẽ hiện ra (*"iPhone muốn chia sẻ màn hình với bạn"*) → bấm **Chấp nhận xem** → màn hình iPhone hiện lên trực tiếp theo thời gian thực qua WebRTC P2P!
4. **Chạy nền tuyệt đối:**
   - Bạn có thể vuốt thoát app QuickDrop, mở Zalo/Game/Cài đặt, hoặc tắt màn hình: tiến trình `QuickDrop Broadcast` ở cấp hệ điều hành iOS vẫn giữ kết nối sống.
   - Khi muốn dừng: chạm vào thanh trạng thái màu đỏ / Dynamic Island ở góc trên cùng iPhone → bấm **Dừng (Stop)**.
