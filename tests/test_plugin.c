/* Tests the plugin (protocol, timeout, build lock) with a mocked host and kernel32.
 *   without PE_TEST: source linked directly.   With PE_TEST: loads the finished plugins/sleep_mod.asi
 *   (sections, relocations, imports) and calls it with the Windows calling convention. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/mman.h>
#ifdef PE_TEST
#define __cdecl __attribute__((ms_abi))
#define _WIN32 1
#include "../third_party/vise/vise.h"
#undef _WIN32
#else
#include "../third_party/vise/vise.h"
#endif
#define API VISE_CALL
static uint64_t img; static struct { uint64_t a, n; uint8_t *b; } sg[8192]; static size_t ns; static unsigned prot = 4, stamp = 0x6AF783D4u;
static uint8_t *at(uint64_t a, size_t n) { for (size_t i = 0; i < ns; ++i) if (a >= sg[i].a && a + n <= sg[i].a + sg[i].n) return sg[i].b + (a - sg[i].a); return 0; }
void *API GetCurrentProcess(void) { return (void *)-1; }
int API ReadProcessMemory(void *h, const void *s, void *d, size_t n, size_t *g) { (void)h; uint8_t *o = d; uint64_t a = (uintptr_t)s; *g = 0;
    while (n) { size_t k = 0x1000 - (a & 0xFFF); if (k > n) k = n; uint8_t *p = at(a, k); if (!p) return 0; for (size_t i = 0; i < k; ++i) o[i] = p[i]; a += k; o += k; n -= k; *g += k; } return 1; }
static int nw; int API WriteProcessMemory(void *h, void *d, const void *s, size_t n, size_t *g) { (void)h; uint8_t *p = at((uintptr_t)d, n); if (!p || n != 4) return 0; ++nw; for (size_t i = 0; i < n; ++i) p[i] = ((const uint8_t *)s)[i]; *g = n; return 1; }
size_t API VirtualQuery(const void *p, void *mi, size_t n) { uint64_t *q = mi; q[0] = (uintptr_t)p & ~0xFFFull; q[1] = q[0]; q[2] = 0; q[3] = 0x1000; ((uint32_t *)mi)[8] = 0x1000; ((uint32_t *)mi)[9] = prot; q[5] = 0; return n; }
static vise_event_fn ev; static vise_tick_fn tk; static char out[512]; static int no; static uint32_t fl;
static void API lg(void *c, vise_log_level_t l, vise_str_view_t m) { (void)c; (void)l; printf("  log: %.*s\n", (int)m.len, m.data); }
static vise_status_t API rt(void *c, vise_tick_fn f, void *u, vise_handle_t *h) { (void)c; (void)u; h->id = 1; tk = f; return VISE_OK; }
static vise_status_t API se(void *c, vise_str_view_t n, vise_event_fn f, void *u, vise_handle_t *h) { (void)c; (void)u; h->id = 2; ev = f; return n.len == 13 && !memcmp(n.data, "sleep_mod:req", 13) ? VISE_OK : VISE_ERR_INTERNAL; }
static vise_status_t API ee(void *c, vise_str_view_t n, vise_str_view_t p, uint32_t f) { (void)c; (void)n; ++no; fl = f; snprintf(out, sizeof out, "%.*s", (int)p.len, p.data); return VISE_OK; }
static vise_status_t API ti(void *c, vise_target_image_info_v1 *i) { (void)c; if (i->size != sizeof *i) return VISE_ERR_INVALID_ARG; i->coff_timestamp = stamp; i->base_address = img; return VISE_OK; }
#ifndef PE_TEST
vise_status_t vise_plugin_init(const vise_host_api_v1 *, vise_plugin_info_v1 *);
#define LOAD(path) ((void)(path))
#else
static vise_plugin_entry_fn vise_plugin_init;
#define U16(o) (*(uint16_t *)(b + (o)))
#define U32(o) (*(uint32_t *)(b + (o)))
#define U64(o) (*(uint64_t *)(b + (o)))
static void LOAD(const char *path) {
    static uint8_t raw[1 << 20]; FILE *f = fopen(path, "rb"); size_t n = f ? fread(raw, 1, sizeof raw, f) : 0; if (f) fclose(f);
    if (n < 0x200) { puts("sleep_mod.asi missing"); exit(2); }
    uint32_t pe = *(uint32_t *)(raw + 0x3C), opt = pe + 24, size = *(uint32_t *)(raw + opt + 56), ns_ = *(uint16_t *)(raw + pe + 6), sh = opt + *(uint16_t *)(raw + pe + 20);
    uint8_t *b = mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memcpy(b, raw, *(uint32_t *)(raw + opt + 60));
    for (uint32_t i = 0; i < ns_; ++i) { uint8_t *h = raw + sh + 40 * i; uint32_t vs = *(uint32_t *)(h + 8), va = *(uint32_t *)(h + 12), rs = *(uint32_t *)(h + 16), rp = *(uint32_t *)(h + 20); memcpy(b + va, raw + rp, rs < vs ? rs : vs); }
    if (U16(pe + 22) & 1) { puts("relocations stripped"); exit(1); }
    int64_t d = (int64_t)((uintptr_t)b - U64(opt + 24)); uint32_t r = U32(opt + 152), re = r + U32(opt + 156), nr = 0;
    for (; r && r < re; r += U32(r + 4)) for (uint32_t k = 8; k < U32(r + 4); k += 2) { uint16_t e = U16(r + k); if (e >> 12 == 10) { U64(U32(r) + (e & 0xFFF)) += (uint64_t)d; ++nr; } else if (e >> 12) exit(1); }
    struct { const char *n; void *f; } im[] = { { "GetCurrentProcess", GetCurrentProcess }, { "ReadProcessMemory", ReadProcessMemory }, { "WriteProcessMemory", WriteProcessMemory }, { "VirtualQuery", VirtualQuery } };
    for (uint32_t i = U32(opt + 120); U32(i + 12); i += 20) for (uint32_t t = U32(i + 16); U64(t); t += 8) { const char *nm = (char *)b + U64(t) + 2; void *fn = 0; for (int k = 0; k < 4; ++k) if (!strcmp(nm, im[k].n)) fn = im[k].f; if (!fn) { printf("unknown import %s\n", nm); exit(1); } U64(t) = (uintptr_t)fn; }
    uint32_t x = U32(opt + 112); for (uint32_t i = 0; i < U32(x + 24); ++i) if (!strcmp((char *)b + U32(U32(x + 32) + 4 * i), "vise_plugin_init")) vise_plugin_init = (vise_plugin_entry_fn)(b + U32(U32(x + 28) + 4 * U16(U32(x + 36) + 2 * i)));
    for (uint32_t i = 0; i < ns_; ++i) { uint8_t *h = raw + sh + 40 * i; uint32_t fl_ = *(uint32_t *)(h + 36); mprotect(b + *(uint32_t *)(h + 12), *(uint32_t *)(h + 8), PROT_READ | (fl_ & 0x80000000u ? PROT_WRITE : 0) | (fl_ & 0x20000000u ? PROT_EXEC : 0)); }
    printf("  PE loaded: %u sections, %u relocations, entry point 0x%x\n", ns_, nr, U32(opt + 16));
    if (!vise_plugin_init || U32(opt + 16)) exit(1);
}
#endif
static int fails;
#define CHECK(c) do { if (!(c)) { printf("FAILED line %d: %s  (%s)\n", __LINE__, #c, out); ++fails; } } while (0)
static int req(const char *s, double dt) { int n0 = no, t = 0; vise_str_view_t n = { "sleep_mod:req", 13 }, p = { s, strlen(s) }; ev(0, n, p); while (no == n0 && t < 2000) { tk(0, dt); ++t; } return t; }
int main(int c, char **v) {
    if (c < 2) return 2;
    FILE *f = fopen(v[1], "rb"); uint64_t h[2]; if (!f || fread(&img, 8, 1, f) != 1) return 2;
    while (fread(h, 8, 2, f) == 2) { sg[ns].a = h[0]; sg[ns].n = h[1]; sg[ns].b = malloc(h[1]); if (fread(sg[ns].b, 1, h[1], f) != h[1]) return 2; ++ns; } fclose(f);
    LOAD(c > 2 ? v[2] : "plugins/sleep_mod.asi");
    static vise_host_api_v1 H; vise_plugin_info_v1 I; memset(&I, 0, sizeof I);
    H.size = sizeof H; H.abi_major = 1; H.abi_minor = 2; H.log = lg; H.register_tick = rt; H.subscribe_event = se; H.emit_event = ee; H.target_image = ti;
    CHECK(vise_plugin_init(&H, &I) == VISE_ERR_ABI_MISMATCH); H.abi_minor = 10; CHECK(vise_plugin_init(&H, &I) == VISE_OK);
    CHECK(I.size == sizeof I && I.abi_major == 1 && I.abi_minor == 3 && I.name.len == 9);
    CHECK(req("\"1 p 0\"", .025) == 0 && !strcmp(out, "{\"id\":1,\"ok\":true,\"version\":\"1.2.0\"}")); CHECK(fl == 3);
    int t = req("\"2 q 3495461279\"", .025); printf("  %d ticks: %s\n", t, out); CHECK(strstr(out, "\"id\":2,\"ok\":true,\"clock\":")); CHECK(nw == 0);
    CHECK(req("\"3 q 3495461279\"", .025) == 1);
    prot = 2; req("\"4 s 3495461279\"", .025); CHECK(strstr(out, "\"err\":\"write\"") && nw == 0); prot = 4;
    req("\"5 s 3495461279\"", .025); printf("  %s\n", out); CHECK(strstr(out, "\"id\":5,\"ok\":true") && nw == 1);
    t = req("\"6 q 99\"", .025); CHECK(strstr(out, "notfound") && t >= 315 && t <= 325);
    int n0 = no; vise_str_view_t e = { "sleep_mod:req", 13 }; const char *bad[] = { "", "\"", "\"x\"", "7", "{\"a\":1}", "\"99999999999 q 1\"" };
    for (int i = 0; i < 6; ++i) { vise_str_view_t p = { bad[i], strlen(bad[i]) }; ev(0, e, p); } CHECK(no == n0);
    req("\"8 z 1\"", .025); CHECK(strstr(out, "badreq")); req("\"9 q 1x\"", .025); CHECK(strstr(out, "badreq"));
    stamp = 1; req("\"10 s 120274932\"", .025); CHECK(strstr(out, "\"err\":\"build\"") && nw == 1);
    printf(fails ? "%d FAILURES\n" : "plugin: all good\n", fails); return fails != 0;
}
