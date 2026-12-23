<div align="center">

<img src="docs/images/icon.png" width="112" alt="Biểu tượng Lochanger">

# Lochanger

**Giả lập GPS trên iPhone, làm ngay trên iPhone.**

[![Phiên bản](https://img.shields.io/github/v/release/bolaconnect/Lochanger?label=release&color=C9256F)](https://github.com/bolaconnect/Lochanger/releases/latest)
[![Build](https://github.com/bolaconnect/Lochanger/actions/workflows/build.yml/badge.svg)](https://github.com/bolaconnect/Lochanger/actions/workflows/build.yml)
![Từ iOS 17.4](https://img.shields.io/badge/iOS-17.4%2B-0A6CFF)
![Tiếng Anh và tiếng Việt](https://img.shields.io/badge/languages-EN%20%7C%20VI-555)

[English](README.md) | **Tiếng Việt**

### [Tải IPA mới nhất](https://github.com/bolaconnect/Lochanger/releases/latest/download/Lochanger.ipa)

</div>

<p align="center">
  <img src="docs/images/set-vi.png" width="24%" alt="Bản đồ có vị trí thật màu xanh, vị trí giả lập màu hồng và đường chấm nối hai điểm">
  <img src="docs/images/route-vi.png" width="24%" alt="Tuyến đường trên bản đồ, tiến độ và thanh tốc độ">
  <img src="docs/images/joystick-vi.png" width="24%" alt="Cần điều khiển nằm cạnh phần chỉnh tốc độ">
  <img src="docs/images/favorites-vi.png" width="24%" alt="Địa điểm yêu thích chia nhóm Nhà, Công việc, Du lịch và sắp xếp được">
</p>
<p align="center"><sub>Hình minh họa giao diện app với bản đồ tưởng tượng.</sub></p>

Lochanger thay đổi vị trí mà iOS báo cho các app. App dùng đúng kênh dành cho nhà phát triển mà Simulate Location của Xcode dùng, nên không cần jailbreak, và cài xong là không cần máy tính nữa.

## Làm được gì

| | |
| --- | --- |
| **Đặt vị trí** | Chạm vào bản đồ, tìm kiếm, dán tọa độ hoặc link Google Maps |
| **Đi theo tuyến** | Theo đường thật: đi bộ, xe đạp, xe máy, ô tô, từ 1 đến 120 km/h. Tới nơi thì dừng, quay đầu hoặc đi lại từ đầu |
| **Đi tự do** | Kéo joystick, vừa đi vừa chỉnh tốc độ |
| **Lưu địa điểm** | Yêu thích chia nhóm và sắp xếp được, nơi vừa dùng, sao lưu ra file |
| **Tự động** | Hẹn giờ, lịch hằng ngày, lệnh cho Phím tắt và Siri |
| **Dùng GPX** | Mở file GPX làm tuyến đường, hoặc xuất tuyến hiện tại |
| **Không nhầm lẫn** | Màu xanh luôn là vị trí thật. Màu hồng luôn là vị trí giả lập |

## Hỗ trợ phiên bản iOS nào

| iOS | Ghép đôi | Disk image nhà phát triển | Giao diện | Tình trạng |
| --- | --- | --- | --- | --- |
| **27** | Ngay trên iPhone | Tự động | Kính lỏng | Đã dùng trên máy thật |
| **26.4 đến 26.x** | File tạo trên máy tính | Tự động | Kính lỏng | Chưa thử |
| **26.0 đến 26.3** | File tạo trên máy tính | Tự động, định dạng cũ | Kính lỏng | Chưa thử |
| **17.4 đến 18.x** | File tạo trên máy tính | Tự động, định dạng cũ | Thẻ nền mờ | Chưa thử |
| **17.3 trở xuống** | Không hỗ trợ | | | Không cài được |

Nếu bạn dùng bản ghi "Chưa thử", hãy [báo lại](https://github.com/bolaconnect/Lochanger/issues) kết quả giúp nhé.

### Ghép đôi trên bản dưới iOS 27

Các bản này không tự ghép đôi trên máy được, nên cần máy tính một lần:

1. Bật Chế độ nhà phát triển trong Cài đặt > Quyền riêng tư & Bảo mật, rồi nối iPhone với máy tính.
2. Tạo file **RPPairing** bằng [iLoader](https://iloader.app). File loại Lockdown không dùng được.
3. Gửi file sang iPhone. Trong Lochanger, mở Cài đặt > Kết nối rồi bấm **Nhập pairing file có sẵn**.

Đổi mật mã iPhone thì file cũ hết tác dụng, khi đó tạo file mới.

## Cài đặt

Bạn cần bật **Chế độ nhà phát triển**, và công cụ ký như ESign với chứng chỉ có quyền **Network Extension**.

1. **Ký và cài.** Tải `Lochanger.ipa`, giữ extension `TunnelProv`, rồi ký và cài.
2. **Cho phép truy cập.** Bật Wi-Fi, mở Lochanger, cho phép Mạng cục bộ và Vị trí.
3. **Ghép đôi một lần.** Trên iOS 27, bấm **Ghép đôi trên máy này**. Sau đó mở Cài đặt > Quyền riêng tư & Bảo mật > Chế độ nhà phát triển để ghép với Lochanger. Bản cũ hơn thì [nhập pairing file](#ghép-đôi-trên-bản-dưới-ios-27).
4. **Cho phép VPN.** Quay lại app và chấp nhận cấu hình VPN.
5. **Dùng thôi.** Khi trạng thái là **Sẵn sàng**, chọn một nơi rồi bấm **Đặt ở đây**.

<details>
<summary><b>Đổi bundle ID, hoặc chứng chỉ không có quyền Network Extension?</b></summary>

- Nếu đổi bundle ID thì extension phải là `<bundle ID app>.tunnel`.
- Nếu không có quyền này, tắt **Dùng VPN có sẵn trong Lochanger** ở Cài đặt > Kết nối và dùng LocalDevVPN.

</details>

### Khi dùng 4G/5G

iOS thường từ chối kết nối khi đang bật dữ liệu di động. Phím tắt làm sẵn xử lý việc này: mỗi lần bạn mở Lochanger, nó tắt rồi bật lại dữ liệu di động, và app kết nối đúng lúc đó.

**[Lấy phím tắt](https://www.icloud.com/shortcuts/63e29fc87a8a431f88afae80ffa63b1c)** và giữ nguyên tên. Kiểm tra dòng đầu có ghi Lochanger, Được mở.

## Cách hoạt động

```mermaid
flowchart LR
    A[Lochanger] -->|VPN nội bộ| B[Dịch vụ nhà phát triển của iOS]
    B -->|vị trí giả lập| C[Hệ thống định vị iOS]
    C --> D[Bản đồ và các app khác]
```

VPN không đi ra khỏi iPhone. Nó chỉ chuyển gói tin gửi tới một địa chỉ nội bộ quay lại chính máy đó. App chỉ lên mạng để tải bản đồ, tìm kiếm và tìm đường bằng Apple Maps, hỏi GitHub xem có bản mới không, và tải, xin chữ ký cho disk image nhà phát triển của Apple khi cần.

## Xử lý lỗi

| Vấn đề | Cách làm |
| --- | --- |
| iOS đang chặn kết nối | Thêm phím tắt ở trên, hoặc bật chế độ máy bay vài giây rồi tắt |
| VPN không bật | Kiểm tra chứng chỉ có quyền Network Extension |
| Khởi động lại máy xong không dùng được | Kết nối một lần lúc có Internet để app mount lại disk image |
| Đổi mật mã xong không kết nối được | Ghép đôi lại, hoặc nhập pairing file mới |
| Lỗi khác | Mở Cài đặt > Kết nối > Nhật ký kết nối và đính kèm vào [issue](https://github.com/bolaconnect/Lochanger/issues) |

Muốn dừng, bấm **Về GPS thật** hoặc vuốt tắt app. Vuốt tắt cũng tắt luôn VPN của app.

> [!IMPORTANT]
> iOS có đánh dấu vị trí giả lập nên các app có thể phát hiện, và một số dịch vụ có thể hạn chế tài khoản. Hãy dùng Lochanger để thử nghiệm, trên máy của chính bạn.

> [!WARNING]
> Pairing file cho quyền truy cập sâu vào iPhone. Đừng chia sẻ hoặc đính kèm vào issue.

Cách build và thêm ngôn ngữ mới: xem [README tiếng Anh](README.md#build).

Phát triển bởi [bolaconnect](https://github.com/bolaconnect), dựa trên thư viện [idevice](https://github.com/jkcoxson/idevice) của Jackson Coxson (MIT).
