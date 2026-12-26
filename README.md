# WMOS App

Trình mở và sắp xếp ứng dụng cho macOS.

[**Tải WMOS-1.18.dmg**](https://github.com/Dongthanhdat3/WMOSApp/releases/download/v1.18/WMOS-1.18.dmg) · macOS 26 trở lên · Apple Silicon

Tìm ứng dụng bằng bàn phím, chuyển trang bằng chuột hoặc bàn di, kéo thả để sắp xếp và gom ứng dụng vào thư mục.

Để gỡ một ứng dụng, mở menu của chính ứng dụng đó và chọn **Gỡ cài đặt**. Kiểm tra các tệp liên quan trước khi chuyển vào Thùng rác. macOS có thể yêu cầu xác thực cho các vị trí được bảo vệ.

## Cài đặt

Mở DMG và kéo WMOS vào Applications. Bản này ký cục bộ, chưa được Apple công chứng. macOS có thể yêu cầu cấp lại quyền khi thay bản.

## Biên dịch từ mã nguồn

Dùng bộ công cụ Swift có SDK macOS 26 trở lên. Chạy `./build.sh` để tạo `WMOS.app`. Nếu đã cài `dmgbuild`, chạy `./build.sh --dmg` để đóng gói.

## Kiểm tra bản tải xuống

Chạy `shasum -a 256 WMOS-1.18.dmg` trong thư mục chứa tệp và so sánh với giá trị dưới đây.

```
b4eec41b9886806ce0f0242a51b4540c8681d9db6640cfc32606d85a38be6255
```
