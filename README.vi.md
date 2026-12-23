# Lochanger

[English](README.md) | **Tiếng Việt**

Lochanger giả lập vị trí GPS ngay trên iPhone. App dùng đúng kênh dành cho nhà phát triển mà Simulate Location của Xcode dùng, không cần jailbreak và không cần máy tính sau khi cài.

**[Tải IPA mới nhất](https://github.com/bolaconnect/Emulater-GPS/releases/latest/download/Lochanger.ipa)** hoặc xem [tất cả phiên bản](https://github.com/bolaconnect/Emulater-GPS/releases).

## Tính năng

- Đặt vị trí từ bản đồ, tìm kiếm, tọa độ hoặc link Google Maps
- Đi theo đường thật với tốc độ tùy chọn, hoặc đi tự do bằng joystick
- Yêu thích có chia nhóm, nơi vừa dùng, nhập và xuất GPX
- Hẹn giờ, lịch hằng ngày và lệnh cho app Phím tắt
- Phân biệt rõ vị trí thật và vị trí giả lập
- Tiếng Anh và tiếng Việt

## Yêu cầu

- iOS 27 để ghép đôi ngay trên máy. Từ iOS 26.4 có thể nhập file RPPairing có sẵn
- Đã bật Chế độ nhà phát triển
- Công cụ ký như ESign và chứng chỉ có quyền Network Extension. Nếu không có quyền này, tắt "Dùng VPN có sẵn trong Lochanger" và dùng LocalDevVPN

## Cài đặt

1. Tải `Lochanger.ipa` rồi ký. Giữ extension `TunnelProv`.
2. Nếu đổi bundle ID thì extension phải là `<bundle ID app>.tunnel`.
3. Cài app, bật Wi-Fi, cho phép Mạng cục bộ và Vị trí.
4. Bấm **Ghép đôi trên máy này**, rồi mở Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển để ghép với Lochanger.
5. Quay lại app và cho phép cấu hình VPN. Khi trạng thái là **Sẵn sàng**, chọn một nơi rồi bấm **Đặt ở đây**.

## Xử lý lỗi

| Vấn đề | Cách làm |
| --- | --- |
| iOS đang chặn kết nối | Bật chế độ máy bay vài giây rồi tắt. Thường gặp khi dùng 4G/5G |
| VPN không bật | Kiểm tra chứng chỉ có quyền Network Extension |
| Không mount được disk image | Kết nối Internet rồi thử lại. Sau khi khởi động lại máy phải mount lại |
| Lỗi khác | Chạm vào ô trạng thái, mở **Nhật ký kết nối** và đính kèm khi báo lỗi |

iOS có đánh dấu vị trí giả lập nên các app có thể phát hiện, và một số dịch vụ có thể hạn chế tài khoản. Hãy dùng Lochanger để thử nghiệm và trên máy của chính bạn.

Pairing file cho quyền truy cập sâu vào iPhone. Đừng chia sẻ hoặc đính kèm khi báo lỗi.

Cách build và thêm ngôn ngữ mới: xem [README tiếng Anh](README.md#build).

Phát triển bởi [bolaconnect](https://github.com/bolaconnect).
