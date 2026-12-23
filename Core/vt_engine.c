#include "vt_engine.h"
#include "idevice.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static void put(char *err, size_t n, const char *msg) {
    if (err && n) snprintf(err, n, "%s", msg);
}

// Returns VT_OK if e is NULL. Otherwise copies the error text and frees it.
static int take(struct IdeviceFfiError *e, char *err, size_t n) {
    if (!e) return VT_OK;
    if (err && n)
        snprintf(err, n, "%s (code %d/%d)", e->message ? e->message : "unknown", (int)e->code, (int)e->sub_code);
    idevice_error_free(e);
    return VT_ERR;
}

void vt_init(void) {
    signal(SIGPIPE, SIG_IGN);
    idevice_set_global_timeout(6);
}

static int make_addr(const char *ip, uint16_t port, struct sockaddr_in *a) {
    memset(a, 0, sizeof *a);
#ifdef __APPLE__
    a->sin_len = sizeof *a;
#endif
    a->sin_family = AF_INET;
    a->sin_port = htons(port);
    return inet_pton(AF_INET, ip, &a->sin_addr) == 1;
}

int vt_probe(const char *ip, uint16_t port, int timeout_ms, char *err, size_t errlen) {
    struct sockaddr_in a;
    if (!make_addr(ip, port, &a)) { put(err, errlen, "invalid address"); return VT_ERR; }
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { put(err, errlen, strerror(errno)); return VT_ERR; }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
    int code = 0;
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) {
        code = errno;
        if (code == EINPROGRESS) {
            struct pollfd p = { .fd = fd, .events = POLLOUT };
            int r = poll(&p, 1, timeout_ms);
            if (r == 0) code = ETIMEDOUT;
            else if (r < 0) code = errno;
            else {
                socklen_t l = sizeof code;
                code = 0;
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &code, &l);
            }
        }
    }
    close(fd);
    if (code == 0) return VT_OK;
    if (err && errlen) snprintf(err, errlen, "%s (errno %d)", strerror(code), code);
    return VT_ERR;
}

int vt_is_local_ip(const char *ip) {
    struct in_addr want;
    if (inet_pton(AF_INET, ip, &want) != 1) return 0;
    struct ifaddrs *list = NULL;
    if (getifaddrs(&list) != 0) return 0;
    int found = 0;
    for (struct ifaddrs *i = list; i; i = i->ifa_next)
        if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET &&
            ((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr == want.s_addr) { found = 1; break; }
    freeifaddrs(list);
    return found;
}

// ---------------------------------------------------------------- session

struct vt_session {
    atomic_int refs;
    int poisoned; // touched only by the calling thread
    struct AdapterHandle *adapter;
    struct RsdHandshakeHandle *handshake;
    struct RemoteServerHandle *server;
    struct LocationSimulationHandle *loc;
};

enum op { OP_TUNNEL, OP_DDI_CHECK, OP_DDI_INSTALL, OP_LOCATION, OP_SET, OP_CLEAR };

struct job {
    atomic_int refs;
    pthread_mutex_t mu;
    pthread_cond_t cv;
    int done;
    vt_session *s;
    enum op op;
    char path[1024], ip[64], host[64];
    uint16_t port;
    double lat, lon;
    int rc, installed, form;
    char err[600];
};

static void close_handles(vt_session *s) {
    // The location channel borrows the server, so free it first.
    if (s->loc) location_simulation_free(s->loc);
    if (s->server) remote_server_free(s->server);
    if (s->handshake) rsd_handshake_free(s->handshake);
    if (s->adapter) adapter_free(s->adapter);
    s->loc = NULL; s->server = NULL; s->handshake = NULL; s->adapter = NULL;
}

vt_session *vt_session_create(void) {
    vt_session *s = calloc(1, sizeof *s);
    if (s) atomic_init(&s->refs, 1);
    return s;
}

void vt_session_release(vt_session *s) {
    if (s && atomic_fetch_sub(&s->refs, 1) == 1) { close_handles(s); free(s); }
}

static void job_release(struct job *j) {
    if (atomic_fetch_sub(&j->refs, 1) == 1) {
        pthread_mutex_destroy(&j->mu);
        pthread_cond_destroy(&j->cv);
        free(j);
    }
}

// Reads dir/name into memory. The caller frees *out.
static int slurp(const char *dir, const char *name, uint8_t **out, size_t *len) {
    char path[1200];
    snprintf(path, sizeof path, "%s/%s", dir, name);
    *out = NULL;
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    long size = -1;
    if (fseek(f, 0, SEEK_END) == 0) size = ftell(f);
    rewind(f);
    if (size > 0) *out = malloc((size_t)size);
    if (*out && fread(*out, 1, (size_t)size, f) != (size_t)size) { free(*out); *out = NULL; }
    fclose(f);
    *len = size > 0 ? (size_t)size : 0;
    return *out != NULL;
}

// Apple signs a personalized image for one chip, so its ID is needed.
static int chip_id(vt_session *s, uint64_t *id, char *err, size_t n) {
    struct LockdowndClientHandle *lockdown = NULL;
    if (take(lockdownd_connect_rsd(s->adapter, s->handshake, &lockdown), err, n)) return VT_ERR;
    plist_t value = NULL;
    int rc = take(lockdownd_get_value(lockdown, "UniqueChipID", NULL, &value), err, n);
    if (rc == VT_OK) {
        plist_get_uint_val(value, id);
        plist_free(value);
        if (*id == 0) { put(err, n, "could not read the chip ID"); rc = VT_ERR; }
    }
    lockdownd_client_free(lockdown);
    return rc;
}

static int personalized_installed(vt_session *s, int *installed, char *err, size_t n) {
    struct ImageMounterHandle *mounter = NULL;
    if (take(image_mounter_connect_rsd(s->adapter, s->handshake, &mounter), err, n)) return VT_ERR;
    uint8_t *signature = NULL;
    size_t len = 0;
    // The service answers with an error when no image is mounted.
    struct IdeviceFfiError *e = image_mounter_lookup_image(mounter, "Personalized", &signature, &len);
    *installed = e == NULL;
    if (e) idevice_error_free(e);
    if (signature) idevice_data_free(signature, len);
    image_mounter_free(mounter);
    return VT_OK;
}

static int personalized_install(vt_session *s, const char *dir, char *err, size_t n) {
    uint8_t *image = NULL, *trust = NULL, *manifest = NULL;
    size_t il = 0, tl = 0, ml = 0;
    uint64_t chip = 0;
    int rc = VT_ERR;
    struct ImageMounterHandle *mounter = NULL;
    if (!slurp(dir, "Image.dmg", &image, &il) || !slurp(dir, "Image.dmg.trustcache", &trust, &tl) ||
        !slurp(dir, "BuildManifest.plist", &manifest, &ml)) {
        put(err, n, "disk image files are missing");
    } else if (chip_id(s, &chip, err, n) == VT_OK &&
               take(image_mounter_connect_rsd(s->adapter, s->handshake, &mounter), err, n) == VT_OK) {
        rc = take(image_mounter_mount_personalized_rsd(mounter, s->adapter, s->handshake, image, il, trust, tl,
                                                       manifest, ml, NULL, chip), err, n);
        image_mounter_free(mounter);
    }
    free(image);
    free(trust);
    free(manifest);
    return rc;
}

static int do_op(struct job *j) {
    vt_session *s = j->s;
    char *err = j->err;
    size_t n = sizeof j->err;
    if (j->op != OP_TUNNEL && (!s->adapter || !s->handshake)) { put(err, n, "no tunnel yet"); return VT_ERR; }
    switch (j->op) {
    case OP_TUNNEL: {
        close_handles(s);
        struct sockaddr_in a;
        if (!make_addr(j->ip, j->port, &a)) { put(err, n, "invalid address"); return VT_ERR; }
        struct RpPairingFileHandle *pf = NULL;
        if (take(rp_pairing_file_read(j->path, &pf), err, n)) return VT_ERR;
        int rc = take(tunnel_create_rppairing((const idevice_sockaddr *)&a, sizeof a, j->host, pf, NULL, NULL,
                                              &s->adapter, &s->handshake), err, n);
        rp_pairing_file_free(pf);
        if (rc == VT_OK && (!s->adapter || !s->handshake)) { put(err, n, "empty tunnel"); rc = VT_ERR; }
        return rc;
    }
    case OP_DDI_CHECK: {
        if (j->form == VT_DDI_PERSONALIZED) return personalized_installed(s, &j->installed, err, n);
        struct InstalledCryptexC *c = NULL;
        int rc = take(cryptexd_installed_ddi(s->adapter, s->handshake, &c), err, n);
        j->installed = c != NULL;
        cryptexd_free_installed_cryptex(c);
        return rc;
    }
    case OP_DDI_INSTALL: {
        if (j->form == VT_DDI_PERSONALIZED) return personalized_install(s, j->path, err, n);
        struct Cryptex1AssetsHandle *assets = NULL;
        if (take(cryptex1_assets_load(j->path, &assets), err, n)) return VT_ERR;
        int rc = take(cryptexd_install_ddi(s->adapter, s->handshake, assets, NULL), err, n);
        cryptex1_assets_free(assets);
        return rc;
    }
    case OP_LOCATION: {
        if (s->loc) return VT_OK;
        if (!s->server && take(remote_server_connect_rsd(s->adapter, s->handshake, &s->server), err, n)) return VT_ERR;
        return take(location_simulation_new(s->server, &s->loc), err, n);
    }
    case OP_SET:
        if (!s->loc) { put(err, n, "location channel is not open"); return VT_ERR; }
        return take(location_simulation_set(s->loc, j->lat, j->lon), err, n);
    case OP_CLEAR:
        if (!s->loc) return VT_OK;
        return take(location_simulation_clear(s->loc), err, n);
    }
    return VT_ERR;
}

static void *worker(void *arg) {
    struct job *j = arg;
    int rc = do_op(j);
    pthread_mutex_lock(&j->mu);
    j->rc = rc;
    j->done = 1;
    pthread_cond_signal(&j->cv);
    pthread_mutex_unlock(&j->mu);
    vt_session_release(j->s);
    job_release(j);
    return NULL;
}

static struct job *new_job(vt_session *s, enum op op) {
    struct job *j = calloc(1, sizeof *j);
    if (!j) return NULL;
    atomic_init(&j->refs, 1);
    pthread_mutex_init(&j->mu, NULL);
    pthread_cond_init(&j->cv, NULL);
    j->s = s;
    j->op = op;
    return j;
}

// Runs on its own thread. After a timeout, that thread cleans up the session once it returns.
static int run(struct job *j, int timeout_ms, int *installed, char *err, size_t errlen) {
    if (!j) { put(err, errlen, "out of memory"); return VT_ERR; }
    vt_session *s = j->s;
    if (!s || s->poisoned) { job_release(j); put(err, errlen, "session is no longer usable"); return VT_ERR; }
    atomic_fetch_add(&s->refs, 1);
    atomic_fetch_add(&j->refs, 1);
    pthread_t t;
    pthread_attr_t at;
    pthread_attr_init(&at);
    pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);
    pthread_attr_setstacksize(&at, 4 * 1024 * 1024);
    int cr = pthread_create(&t, &at, worker, j);
    pthread_attr_destroy(&at);
    if (cr) {
        vt_session_release(s);
        job_release(j);
        job_release(j);
        put(err, errlen, "could not create a thread");
        return VT_ERR;
    }
    struct timeval now;
    gettimeofday(&now, NULL);
    struct timespec until = { now.tv_sec + timeout_ms / 1000, now.tv_usec * 1000L + (timeout_ms % 1000) * 1000000L };
    if (until.tv_nsec >= 1000000000L) { until.tv_sec++; until.tv_nsec -= 1000000000L; }
    int rc;
    pthread_mutex_lock(&j->mu);
    int w = 0;
    while (!j->done && w != ETIMEDOUT) w = pthread_cond_timedwait(&j->cv, &j->mu, &until);
    if (j->done) {
        rc = j->rc;
        if (installed) *installed = j->installed;
        if (rc != VT_OK) put(err, errlen, j->err);
    } else {
        rc = VT_TIMEOUT;
        s->poisoned = 1;
        put(err, errlen, "timed out");
    }
    pthread_mutex_unlock(&j->mu);
    job_release(j);
    return rc;
}

int vt_open_tunnel(vt_session *s, const char *path, const char *host, const char *ip, uint16_t port,
                   int timeout_ms, char *err, size_t errlen) {
    struct job *j = new_job(s, OP_TUNNEL);
    if (j) {
        snprintf(j->path, sizeof j->path, "%s", path);
        snprintf(j->host, sizeof j->host, "%s", host);
        snprintf(j->ip, sizeof j->ip, "%s", ip);
        j->port = port;
    }
    return run(j, timeout_ms, NULL, err, errlen);
}

int vt_ddi_installed(vt_session *s, int form, int *installed, int timeout_ms, char *err, size_t errlen) {
    if (installed) *installed = 0;
    struct job *j = new_job(s, OP_DDI_CHECK);
    if (j) j->form = form;
    return run(j, timeout_ms, installed, err, errlen);
}

int vt_ddi_install(vt_session *s, int form, const char *dir, int timeout_ms, char *err, size_t errlen) {
    struct job *j = new_job(s, OP_DDI_INSTALL);
    if (j) {
        j->form = form;
        snprintf(j->path, sizeof j->path, "%s", dir);
    }
    return run(j, timeout_ms, NULL, err, errlen);
}

int vt_open_location(vt_session *s, int timeout_ms, char *err, size_t errlen) {
    return run(new_job(s, OP_LOCATION), timeout_ms, NULL, err, errlen);
}

int vt_set_location(vt_session *s, double lat, double lon, int timeout_ms, char *err, size_t errlen) {
    struct job *j = new_job(s, OP_SET);
    if (j) { j->lat = lat; j->lon = lon; }
    return run(j, timeout_ms, NULL, err, errlen);
}

int vt_clear_location(vt_session *s, int timeout_ms, char *err, size_t errlen) {
    return run(new_job(s, OP_CLEAR), timeout_ms, NULL, err, errlen);
}

// ---------------------------------------------------------------- pairing

struct vt_pairing {
    struct PairableHostHandle *host;
    uint8_t *txt;
    uintptr_t txt_len;
    int listener;
    atomic_int cancel;
    pthread_mutex_t mu;
    int conn;
};

vt_pairing *vt_pair_prepare(const char *name, char *service_id, size_t sl, uint16_t *port, char *err, size_t errlen) {
    vt_pairing *p = calloc(1, sizeof *p);
    if (!p) { put(err, errlen, "out of memory"); return NULL; }
    p->listener = p->conn = -1;
    pthread_mutex_init(&p->mu, NULL);
    char *sid = NULL;
    if (take(pairable_host_prepare(name, NULL, true, &p->host, &sid, &p->txt, &p->txt_len, NULL), err, errlen)) goto bad;
    snprintf(service_id, sl, "%s", sid);
    idevice_string_free(sid);

    struct sockaddr_in a;
    make_addr("0.0.0.0", 0, &a);
    socklen_t l = sizeof a;
    p->listener = socket(AF_INET, SOCK_STREAM, 0);
    if (p->listener < 0 || bind(p->listener, (struct sockaddr *)&a, sizeof a) || listen(p->listener, 4) ||
        getsockname(p->listener, (struct sockaddr *)&a, &l)) {
        put(err, errlen, strerror(errno));
        goto bad;
    }
    *port = ntohs(a.sin_port);
    return p;
bad:
    vt_pair_free(p);
    return NULL;
}

const uint8_t *vt_pair_txt(vt_pairing *p, size_t *len) { *len = p->txt_len; return p->txt; }

int vt_pair_run(vt_pairing *p, const char *save_path, vt_pin_cb cb, void *ctx, char *err, size_t errlen) {
    int fd = -1;
    while (fd < 0) {
        if (atomic_load(&p->cancel)) { put(err, errlen, "cancelled"); return VT_ERR; }
        struct pollfd q = { .fd = p->listener, .events = POLLIN };
        int r = poll(&q, 1, 400);
        if (r < 0 && errno != EINTR) { put(err, errlen, strerror(errno)); return VT_ERR; }
        if (r > 0) fd = accept(p->listener, NULL, NULL);
    }
    pthread_mutex_lock(&p->mu);
    p->conn = fd;
    if (atomic_load(&p->cancel)) shutdown(fd, SHUT_RDWR);
    pthread_mutex_unlock(&p->mu);

    struct RpPairingFileHandle *pf = NULL;
    int rc = take(pairable_host_accept_fd(p->host, fd, cb, ctx, NULL, &pf), err, errlen);
    if (rc == VT_OK) rc = take(rp_pairing_file_write(pf, save_path), err, errlen);
    rp_pairing_file_free(pf);

    pthread_mutex_lock(&p->mu);
    p->conn = -1;
    close(fd);
    pthread_mutex_unlock(&p->mu);
    return rc;
}

void vt_pair_cancel(vt_pairing *p) {
    atomic_store(&p->cancel, 1);
    pthread_mutex_lock(&p->mu);
    if (p->conn >= 0) shutdown(p->conn, SHUT_RDWR);
    pthread_mutex_unlock(&p->mu);
}

void vt_pair_free(vt_pairing *p) {
    if (!p) return;
    if (p->listener >= 0) close(p->listener);
    if (p->txt) idevice_data_free(p->txt, p->txt_len);
    pairable_host_free(p->host);
    pthread_mutex_destroy(&p->mu);
    free(p);
}

int vt_pairing_file_valid(const char *path, char *err, size_t errlen) {
    struct RpPairingFileHandle *pf = NULL;
    int rc = take(rp_pairing_file_read(path, &pf), err, errlen);
    rp_pairing_file_free(pf);
    return rc;
}
