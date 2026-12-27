# WMOS App · 1.18

WMOS là trình mở và sắp xếp ứng dụng trên Mac. Bạn có thể gọi WMOS bằng phím tắt hoặc đưa con trỏ vào góc nóng, gõ vài chữ trong tên ứng dụng rồi nhấn Return để mở.

## Tìm và mở ứng dụng

- Duyệt theo danh mục hoặc chuyển trang bằng chuột và bàn di. Chọn chế độ cửa sổ hoặc toàn màn hình và màn hình dùng để mở WMOS.
- Thêm thư mục chứa ứng dụng vào danh sách tìm kiếm. Ẩn các ứng dụng ít dùng khỏi lưới và chọn có hiện chúng khi tìm kiếm hay không.
- Đặt thời điểm trở về trang đầu, bật mở khi đăng nhập hoặc bấm vào vùng trống để đóng bảng.

## Sắp xếp không gian làm việc

Kéo các ứng dụng thường dùng về trang đầu, chọn nhiều biểu tượng để di chuyển cùng lúc hoặc gom chúng vào thư mục. Bạn có thể đổi tiêu chí sắp xếp, đảo thứ tự và lấp ô trống sau khi di chuyển ứng dụng.

Tùy chỉnh số hàng và cột, ẩn tên dưới biểu tượng hoặc điều chỉnh độ trong suốt của Liquid Glass. Khi dùng toàn màn hình, bạn có thể chọn hình nền hệ thống, làm mờ nền và ẩn Dock.

## Quản lý ứng dụng và bố cục

- Xuất bố cục trước khi sắp xếp lại, nhập bản đã lưu hoặc khôi phục bố cục khi cần.
- Để gỡ ứng dụng, mở menu của biểu tượng rồi chọn **Gỡ cài đặt**. Xem các tệp liên quan trước khi chuyển vào Thùng rác. macOS có thể yêu cầu xác thực với vị trí được bảo vệ.

[**Tải WMOS-1.18.dmg**](https://github.com/Dongthanhdat3/WMOSApp/releases/download/v1.18/WMOS-1.18.dmg) · macOS 26 trở lên · Apple Silicon

## Cài đặt

Mở DMG và kéo WMOS vào Applications. Bản này ký cục bộ, chưa được Apple công chứng. macOS có thể yêu cầu cấp lại quyền khi thay bản.

## Biên dịch từ mã nguồn

Dùng bộ công cụ Swift có SDK macOS 26 trở lên. Chạy `./build.sh` để tạo `WMOS.app`. Nếu đã cài `dmgbuild`, chạy `./build.sh --dmg` để đóng gói.

## Kiểm tra bản tải xuống

Chạy `shasum -a 256 WMOS-1.18.dmg` trong thư mục chứa tệp và so sánh với giá trị dưới đây.

```
b4eec41b9886806ce0f0242a51b4540c8681d9db6640cfc32606d85a38be6255
```
