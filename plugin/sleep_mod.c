/* Sleep Mod - VISE plugin (C ABI 1.3). Small helper for scripts/sleep_mod.luau:
 *   Event "sleep_mod:req", payload "<id> <p|q|s> <character>"
 *     p = ping, q = read sleep data, s = set the time of the last sleep to now
 *   Reply "sleep_mod:res", payload {"id":..,"ok":true|false,...}
 * Without a request the plugin does nothing. The only thing it writes is the 4-byte timestamp
 * of the existing sleep event. No hooks, no network, no files.
 */
#include "../third_party/vise/vise.h"
#include "sleeprec.h"

#define PLUGIN_VERSION "1.2.0"
#define REQUEST_TIMEOUT_S 8.0
#define SV(lit) ((vise_str_view_t){ (lit), sizeof(lit) - 1u })

/* ---- kernel32, without the Windows SDK ---- */
typedef struct {
    void *BaseAddress, *AllocationBase;
    uint32_t AllocationProtect; uint16_t PartitionId, pad0;
    size_t RegionSize;
    uint32_t State, Protect, Type, pad1;
} mem_info;
_Static_assert(sizeof(mem_info) == 48, "MEMORY_BASIC_INFORMATION");
__declspec(dllimport) void *GetCurrentProcess(void);
__declspec(dllimport) int ReadProcessMemory(void *, const void *, void *, size_t, size_t *);
__declspec(dllimport) int WriteProcessMemory(void *, void *, const void *, size_t, size_t *);
__declspec(dllimport) size_t VirtualQuery(const void *, mem_info *, size_t);

int _fltused = 0;

void *memset(void *d, int c, size_t n)
{
    volatile uint8_t *p = d;
    while (n--) *p++ = (uint8_t)c;
    return d;
}
void *memcpy(void *d, const void *s, size_t n)
{
    volatile uint8_t *p = d;
    const uint8_t *q = s;
    while (n--) *p++ = *q++;
    return d;
}

int mem_read(uint64_t addr, void *dst, size_t n)
{
    size_t got = 0;     /* checked access: fails instead of crashing */
    return ReadProcessMemory(GetCurrentProcess(), (const void *)(uintptr_t)addr, dst, n, &got) && got == n;
}

int mem_write_i32(uint64_t addr, const void *expect8, int32_t value)
{
    mem_info mi;
    uint64_t now, want;
    size_t put = 0;
    memcpy(&want, expect8, 8);
    if (VirtualQuery((const void *)(uintptr_t)addr, &mi, sizeof mi) != sizeof mi || mi.State != 0x1000u ||
        !(mi.Protect & 0xCCu) || (mi.Protect & 0x100u) ||   /* writable, no guard page */
        addr + 8 > (uint64_t)(uintptr_t)mi.BaseAddress + mi.RegionSize)
        return 0;
    if (!mem_read(addr, &now, 8) || now != want)
        return 0;
    return WriteProcessMemory(GetCurrentProcess(), (void *)(uintptr_t)addr, &value, 4, &put) && put == 4;
}

/* ---- State (script tick thread only) ---- */
static const vise_host_api_v1 *g_host;
static struct { int active; uint32_t id, character; char op; double age; } g_req;

typedef struct { char s[320]; size_t n; } text;

static void put(text *t, const char *s)
{
    while (*s && t->n < sizeof t->s) t->s[t->n++] = *s++;
}
static void put_num(text *t, int64_t v)
{
    char tmp[24];
    int i = 0;
    uint64_t u = v < 0 ? 0u - (uint64_t)v : (uint64_t)v;
    if (v < 0) put(t, "-");
    do { tmp[i++] = (char)('0' + u % 10u); u /= 10u; } while (u);
    while (i-- && t->n < sizeof t->s) t->s[t->n++] = tmp[i];
}
static void field(text *t, const char *name, int64_t v)
{
    put(t, ",\""); put(t, name); put(t, "\":"); put_num(t, v);
}

static void send(const text *t)
{
    vise_str_view_t body = { t->s, t->n };
    g_host->emit_event(g_host->ctx, SV("sleep_mod:res"), body, VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF);
}
static void reply_error(uint32_t id, const char *err)
{
    text t; t.n = 0;
    put(&t, "{\"id\":"); put_num(&t, id); put(&t, ",\"ok\":false,\"err\":\""); put(&t, err); put(&t, "\"}");
    send(&t);
}
static void reply_view(uint32_t id, const sr_view *v)
{
    text t; t.n = 0;
    put(&t, "{\"id\":"); put_num(&t, id); put(&t, ",\"ok\":true");
    field(&t, "clock", v->clock); field(&t, "slept", v->slept);
    field(&t, "cached", v->cached); field(&t, "meal", v->meal);
    put(&t, "}");
    send(&t);
}

static const char *status_text(sr_status s)
{
    switch (s) {
    case SR_BUSY:      return "timeout";
    case SR_HEAP:      return "heap";
    case SR_NOTFOUND:  return "notfound";
    case SR_AMBIGUOUS: return "ambiguous";
    case SR_HOLD:      return "hold";
    case SR_RECHECK:   return "recheck";
    case SR_WRITE:     return "write";
    default:           return "ok";
    }
}

/* Base address, only for the exact build this was verified on. */
static uint64_t game_image(void)
{
    vise_target_image_info_v1 img;
    memset(&img, 0, sizeof img);
    img.size = sizeof img;
    if (g_host->target_image(g_host->ctx, &img) != VISE_OK || img.coff_timestamp != GAME_COFF_TIMESTAMP)
        return 0;
    return img.base_address;
}

static int parse_u32(const char **p, const char *end, uint32_t *out)
{
    uint64_t v = 0;
    const char *s = *p;
    if (s >= end || *s < '0' || *s > '9') return 0;
    while (s < end && *s >= '0' && *s <= '9') {
        v = v * 10u + (uint64_t)(*s++ - '0');
        if (v > 0xFFFFFFFFull) return 0;
    }
    *p = s;
    *out = (uint32_t)v;
    return 1;
}

static void VISE_CALL on_request(void *user, vise_str_view_t name, vise_str_view_t payload)
{
    const char *p = payload.data, *end = payload.data + payload.len;
    uint32_t id, character;
    char op;
    (void)user; (void)name;
    if (!p || payload.len < 2 || *p++ != '"' || !parse_u32(&p, end, &id) || end - p < 4 || *p++ != ' ')
        return;
    op = *p++;
    if (*p++ != ' ' || !parse_u32(&p, end, &character) || p >= end || *p != '"' ||
        (op != 'p' && op != 'q' && op != 's')) {
        reply_error(id, "badreq");
        return;
    }
    if (!game_image()) {
        reply_error(id, "build");
        return;
    }
    if (op == 'p') {
        text t; t.n = 0;
        put(&t, "{\"id\":"); put_num(&t, id); put(&t, ",\"ok\":true,\"version\":\"" PLUGIN_VERSION "\"}");
        send(&t);
        return;
    }
    if (g_req.active)
        reply_error(g_req.id, "replaced");
    g_req.active = 1;
    g_req.id = id;
    g_req.op = op;
    g_req.character = character;
    g_req.age = 0.0;
}

static void VISE_CALL on_tick(void *user, double dt)
{
    sr_view v;
    sr_status s;
    uint64_t image;
    (void)user;
    if (!g_req.active)
        return;
    if (dt > 0.0)
        g_req.age += dt < 1.0 ? dt : 1.0;
    image = game_image();
    if (!image) {
        g_req.active = 0;
        reply_error(g_req.id, "build");
        return;
    }
    memset(&v, 0, sizeof v);
    s = g_req.op == 's' ? sr_sleep(image, g_req.character, &v) : sr_step(image, g_req.character, &v);
    if (s == SR_OK) {
        g_req.active = 0;
        reply_view(g_req.id, &v);
        if (g_req.op == 's')
            g_host->log(g_host->ctx, VISE_LOG_INFO, SV("sleep_mod: time of the last sleep set"));
        return;
    }
    /* Keep retrying temporary states (search, pause, rebuild) until the timeout. */
    if (s == SR_AMBIGUOUS || s == SR_WRITE || g_req.age >= REQUEST_TIMEOUT_S) {
        g_req.active = 0;
        reply_error(g_req.id, status_text(s));
    }
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1 *host, vise_plugin_info_v1 *info)
{
    vise_handle_t h_event, h_tick;
    vise_status_t st;
    if (!host || !info || host->abi_major != 1 || host->abi_minor < 3 ||
        host->size < offsetof(vise_host_api_v1, register_script))
        return VISE_ERR_ABI_MISMATCH;
    info->size = sizeof *info;
    info->abi_major = 1;
    info->abi_minor = 3;        /* nothing beyond 1.3 is used */
    info->name = SV("sleep_mod");
    info->version = SV(PLUGIN_VERSION);
    info->author = SV("altesockensuppe");
    g_host = host;
    g_req.active = 0;
    sr_reset();
    st = host->subscribe_event(host->ctx, SV("sleep_mod:req"), on_request, 0, &h_event);
    if (st != VISE_OK)
        return st;
    st = host->register_tick(host->ctx, on_tick, 0, &h_tick);
    if (st != VISE_OK)
        return st;
    host->log(host->ctx, VISE_LOG_INFO, SV("sleep_mod " PLUGIN_VERSION ": ready"));
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *host)
{
    (void)host;                 /* the host removes the subscription and the tick itself */
    g_req.active = 0;
}
