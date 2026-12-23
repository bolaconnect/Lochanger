// Lõi kết nối của ViTri. Bọc thư viện idevice (MIT) bằng các hàm có giới hạn thời gian.
#ifndef VT_ENGINE_H
#define VT_ENGINE_H
#include <stddef.h>
#include <stdint.h>

#define VT_OK 0
#define VT_ERR (-1)
#define VT_TIMEOUT (-2) // phiên bị treo: phải bỏ phiên này và tạo phiên mới

typedef struct vt_session vt_session;
typedef struct vt_pairing vt_pairing;
typedef void (*vt_pin_cb)(const char *pin, void *ctx);

void vt_init(void);

// Thử mở TCP tới ip:port.
int vt_probe(const char *ip, uint16_t port, int timeout_ms, char *err, size_t errlen);
// 1 nếu địa chỉ IPv4 này đang thuộc về chính máy.
int vt_is_local_ip(const char *ip);

// Mỗi phiên chỉ được gọi tuần tự từ một luồng.
vt_session *vt_session_create(void);
void vt_session_release(vt_session *s);
int vt_open_tunnel(vt_session *s, const char *pairing_path, const char *host, const char *ip,
                   uint16_t port, int timeout_ms, char *err, size_t errlen);
int vt_ddi_installed(vt_session *s, int *installed, int timeout_ms, char *err, size_t errlen);
int vt_ddi_install(vt_session *s, const char *dir, int timeout_ms, char *err, size_t errlen);
int vt_open_location(vt_session *s, int timeout_ms, char *err, size_t errlen);
int vt_set_location(vt_session *s, double lat, double lon, int timeout_ms, char *err, size_t errlen);
int vt_clear_location(vt_session *s, int timeout_ms, char *err, size_t errlen);

// Ghép đôi ngay trên máy (iOS 27 trở lên).
vt_pairing *vt_pair_prepare(const char *name, char *service_id, size_t service_id_len,
                            uint16_t *port, char *err, size_t errlen);
const uint8_t *vt_pair_txt(vt_pairing *p, size_t *len);
int vt_pair_run(vt_pairing *p, const char *save_path, vt_pin_cb cb, void *ctx, char *err, size_t errlen);
void vt_pair_cancel(vt_pairing *p);
void vt_pair_free(vt_pairing *p);
int vt_pairing_file_valid(const char *path, char *err, size_t errlen);
#endif
