<div align="center">

<img src="DuckChessLive/Assets.xcassets/DuckLogo.imageset/duck_logo@3x.png" alt="duckchess logo" width="96" />

# duckchess — iOS Live Analyzer (`v2.3`)

**Trợ lý phân tích cờ vua trực tiếp theo thời gian thực trên iPhone & iPad (iOS 15.0 – iOS 18+)**

![Platform](https://img.shields.io/badge/Platform-iOS%2015.0--18%2B-000000?style=flat-square&logo=apple&logoColor=white)
![Language](https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white)
![Engine](https://img.shields.io/badge/Engine-Stockfish%20WASM%20Nitro%20JIT-black?style=flat-square)
![Release](https://img.shields.io/badge/Version-v2.3-D9FF61?style=flat-square)

</div>

> [!NOTE]
> **Phạm vi sử dụng:** Học tập, phân tích thế cờ, luyện khai cuộc và rèn tư duy chiến thuật. Không sử dụng để gian lận trong các ván đấu trực tuyến có xếp hạng.
> - Phiên bản dành cho **Windows PC**: [duckconvitt/duckchess](https://github.com/duckconvitt/duckchess)
> - Phiên bản dành cho **Android**: [duckconvitt/duckchess-android](https://github.com/duckconvitt/duckchess-android)
> - Phiên bản **Web Phân Tích & Học Viện AI**: [duckconvitt/duckchess-web](https://github.com/duckconvitt/duckchess-web)

---

## Tải về & Cài đặt nhanh (`DuckChessLive.ipa`)

1. Tải trực tiếp file **[`DuckChessLive.ipa` (Bản mới nhất `v2.3`)](https://github.com/duckconvitt/duckchess-ios/releases/latest/download/DuckChessLive.ipa)** hoặc xem đầy đủ tại mục **[Releases](https://github.com/duckconvitt/duckchess-ios/releases)**.
2. Cài đặt lên iPhone / iPad (`iOS 15.0+`, gói siêu nhẹ `~1.8 MB`, tương thích hoàn toàn tài khoản **Apple ID miễn phí**):
   - **Cách cài từ máy tính (Khuyên dùng)**: Mở **[Sideloadly](https://sideloadly.io/)** hoặc **AltStore / SideStore** → cắm cáp iPhone → kéo file `DuckChessLive.ipa` vào → nhập Apple ID và bấm **Start**.
   - **Cách cài trực tiếp trên máy**: Hỗ trợ cài thẳng qua **TrollStore, ESign, Feather, Scarlet**.
   - Sau khi cài lần đầu: Vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → bấm **Tin cậy (Trust)** *(trên iOS 16+ bật thêm **Quyền riêng tư & Bảo mật → Chế độ nhà phát triển / Developer Mode**)*.
3. **Mở app & Chơi trực tiếp**:
   - Mở **duckchess** → chọn nhanh **Chess.com** hoặc **Lichess** (hoặc nhập URL HTTPS bất kỳ trong `⚙`) để chơi và nhận gợi ý trực tiếp ngay trên màn hình dọc mà không cần bật quay màn hình hệ thống.
   - Hỗ trợ bật cửa sổ nổi **PiP (Picture-in-Picture)** để xem bàn cờ thu nhỏ và gợi ý nước đi tiện lợi.
4. **Mẹo để nhận diện mượt 100%**: Ưu tiên để **bàn cờ & quân cờ mặc định** và đóng gọn bảng cài đặt `⚙` để không che bàn cờ.

---

## Điểm mới & Tính năng nổi bật (`v2.3`)

| Nhóm tính năng | Chi tiết |
| :--- | :--- |
| **1. Web Cờ Trực Tiếp Bảo Mật & Cửa Sổ Nổi PiP (`v2.3`)** | • Tích hợp trình duyệt cờ trực tiếp (`WKWebView`) khóa cứng chuẩn **`HTTPS` (`ATS Strict`)**, không can thiệp mã JS vào trang cờ, tự động **tạm dừng chụp pixel RAM** khi ở trang `/login` hoặc đăng nhập Google/Apple OAuth, kèm nút **`🔒 Xoá phiên đăng nhập Web`** 1 chạm.<br>• Hỗ trợ cửa sổ nổi **Picture-in-Picture (PiP)** và tự động báo banner **`🔔 Đã có bản mới`** ngay trong app khi có bản phát hành mới trên GitHub. |
| **2. 100% Tự động — Chuẩn Cả Bên Đen & Tàn Cuộc** | • Tự động định vị bàn cờ 8×8 trên màn hình dọc, tự bám lại khi cuộn trang web và chuẩn hoá nhận diện chiều quân **Đen / Trắng** ngay cả khi đồng bộ giữa ván.<br>• Khử nhiễu vương miện Vua, dấu chấm gợi ý nước đi & viền đỏ chiếu tướng ở tàn cuộc ít quân khi 2 Vua áp sát nhau. |
| **3. Sửa Triệt Để Lichess & Hiển Thị Quân Phong Cấp** | • Nhận diện chuẩn highlight xanh ô-liu & nhập thành trên **Lichess**, triệt tiêu lỗi kẹt *"Chờ đối thủ"* sau nước ăn quân hoặc khi đang giữ/kéo quân.<br>• Hiển thị rõ huy hiệu quân Phong cấp (**`=Q`, `=N`, `=R`, `=B` — Phong Hậu/Mã/Xe/Tượng**) ngay góc ô cờ và trên thanh nổi. |
| **4. Tối Ưu Hiệu Năng iPhone & Chuẩn Hoá Thanh ELO** | • Động cơ **Stockfish WASM** chạy cô lập hoàn toàn qua custom scheme nội bộ `duckengine://` kết hợp **LRU Cache 64 thế cờ (`0ms`)** siêu mượt, tiết kiệm pin và RAM.<br>• Chuẩn hoá thanh kéo **Realtime ELO** (`1320 → Tối đa`). |
| **5. Thanh nổi gọn nhẹ & 45+ Khai cuộc (`⚙`)** | • Hiển thị **Mũi tên gợi ý** (`!!` Thiên tài, `★` Tốt nhất, `✓` Khá, Premove) và thanh **Adaptive Eval Bar**.<br>• Tích hợp **45+ Khai cuộc Trắng / Đen** (gồm **Alien Gambit** bắt buộc thí Mã 1 mũi tên, **London System**, **Dog Gambit**, **Bongcloud**, **Stafford**...).<br>• Bấm **`−`** để thu gọn hoàn toàn về huy hiệu **logo `duckchess` nổi**. |

---

## Tự build từ mã nguồn

Yêu cầu: **macOS 14+**, **Xcode 16+** và **[XcodeGen](https://github.com/yonaskolb/XcodeGen)**.

```bash
# Sinh project Xcode bản Universal (tương thích Sideloadly / AltStore / Apple ID miễn phí)
xcodegen generate --spec project-free.yml

# Biên dịch gói Release arm64 cho iOS
xcodebuild -project DuckChessLive.xcodeproj \
  -scheme DuckChessLive \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build
```
