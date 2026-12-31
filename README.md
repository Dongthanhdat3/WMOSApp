# Sixtwo Launch 1.25

Trình mở và sắp xếp ứng dụng cho macOS.

macOS 26 trở lên · Apple Silicon

Tìm ứng dụng bằng bàn phím, chuyển trang bằng chuột hoặc bàn di, kéo thả để sắp xếp và gom ứng dụng vào thư mục.

Để gỡ một ứng dụng, mở menu của chính ứng dụng đó và chọn **Gỡ cài đặt**. Kiểm tra các tệp liên quan trước khi chuyển vào Thùng rác. macOS có thể yêu cầu xác thực cho các vị trí được bảo vệ.

## Cài đặt

Mở DMG, nhấp đúp biểu tượng ứng dụng trên phím sáng ở giữa. Bộ cài sẽ đóng bản đang chạy, cài Sixtwo Launch vào Applications rồi mở ứng dụng. Bản này ký cục bộ, chưa được Apple công chứng. macOS có thể yêu cầu cấp lại quyền khi thay bản.

## Biên dịch từ mã nguồn

Dùng bộ công cụ Swift có SDK macOS 26 trở lên. Chạy `./build.sh` để tạo `Sixtwo Launch.app`. Cài `dmgbuild==2.0.0` trong môi trường Python rồi chạy `./build.sh --dmg` để đóng gói.

Chạy `cd SixtwoArtwork && swift Hardware.swift /tmp/SixtwoIcons` để xuất lại bộ icon từ ảnh gốc.
