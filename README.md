# ViTri

App giả lập GPS chạy ngay trên iPhone, qua kênh Simulate Location mà Xcode dùng. Dành cho iOS 27. Bản đầu tiên chỉ lo kết nối và đặt vị trí.

## Tải về

Bản mới nhất: https://github.com/bolaconnect/Emulater-GPS/releases/latest

Link tải thẳng: https://github.com/bolaconnect/Emulater-GPS/releases/latest/download/ViTri.ipa

## Build bằng GitHub Actions

1. Tạo repo mới trên GitHub, nhánh `main`. Repo công khai thì không tốn phút build. Repo riêng tư cũng được, nhưng máy Mac trừ hạn mức nhanh hơn.
2. Giải nén, rồi đưa toàn bộ nội dung trong thư mục `ViTri` lên gốc repo, gồm cả thư mục `.github`.
3. Vào tab Actions > Build IPA và chờ chạy xong. Lần đầu lâu hơn vì phải build thư viện.
4. Tải `ViTri-ipa` ở cuối trang lần chạy và giải nén để lấy `ViTri.ipa`.

Nếu build lỗi, tải `build-log` và gửi lại file đó.

## Ký bằng ESign

- Giữ extension `TunnelProv`, đừng gỡ plugin.
- Đổi bundle ID thì extension phải là `<bundle ID app>.tunnel`.
- Chứng chỉ phải có quyền Network Extension. Nếu không có, tắt "Dùng VPN có sẵn trong app" và dùng LocalDevVPN.

## Dùng lần đầu

1. Bật Wi-Fi, mở ViTri, cho phép Mạng cục bộ và Vị trí.
2. Bấm "Ghép đôi trên máy này", rồi vào Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển để ghép với ViTri.
3. Quay lại app, cho phép thêm cấu hình VPN và chờ trạng thái "Sẵn sàng".
4. Chạm vào bản đồ hoặc tìm địa điểm, rồi bấm "Đặt vị trí ở đây". Trạng thái phải đổi thành "Đang giả lập".

Nếu app báo iOS đang chặn kết nối, bật chế độ máy bay vài giây rồi tắt. App tự nối lại.

## Phím tắt

Tìm "ViTri" trong app Phím tắt. Có hai lệnh: "Đặt vị trí" (chọn trong yêu thích) và "Về GPS thật". Cả hai sẽ mở app.

Vuốt tắt ViTri trong đa nhiệm là dừng giả lập và tắt luôn VPN của ViTri.

Pairing file cho quyền truy cập sâu vào iPhone. Đừng đưa file này lên GitHub.
