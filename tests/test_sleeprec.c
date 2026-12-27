/* Tests plugin/sleeprec.c against a heap snapshot of the running game (only changes the copy in RAM).
 * Usage: test_sleeprec <heap.bin>   Format: u64 image, then {u64 addr, u64 len, bytes}...  */
#include "../plugin/sleeprec.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint64_t a, n; uint8_t *b; } seg;
static seg segs[8192]; static size_t nseg; static size_t writes;
static seg *find(uint64_t a) { size_t lo = 0, hi = nseg;
    while (lo < hi) { size_t m = (lo + hi) / 2; if (a < segs[m].a) hi = m; else if (a >= segs[m].a + segs[m].n) lo = m + 1; else return &segs[m]; }
    return 0; }
static int cp(uint64_t a, void *d, size_t n, int w) {
    uint8_t *p = d;
    while (n) { seg *s = find(a); if (!s) return 0; size_t o = a - s->a, k = s->n - o < n ? s->n - o : n;
        if (w) memcpy(s->b + o, p, k); else memcpy(p, s->b + o, k); a += k; p += k; n -= k; }
    return 1; }
int mem_read(uint64_t a, void *d, size_t n) { return cp(a, d, n, 0); }
int mem_write_i32(uint64_t a, const void *e, int32_t v) { uint8_t c[8];
    if (!cp(a, c, 8, 0) || memcmp(c, e, 8)) return 0; ++writes; return cp(a, &v, 4, 1); }
static int cmp(const void *x, const void *y) { uint64_t a = ((const seg *)x)->a, b = ((const seg *)y)->a; return (a > b) - (a < b); }

static int fails;
#define CHECK(c) do { if (!(c)) { printf("FAILED line %d: %s\n", __LINE__, #c); ++fails; } } while (0)
static sr_status run(uint64_t img, uint32_t ch, sr_view *v, int *ticks) {
    sr_status s; int t = 0; do { s = sr_step(img, ch, v); ++t; } while (s == SR_BUSY && t < 100); if (ticks) *ticks = t; return s; }

int main(int c, char **av) {
    if (c < 2) return 2;
    FILE *f = fopen(av[1], "rb"); uint64_t img, h[2]; if (!f || fread(&img, 8, 1, f) != 1) return 2;
    while (fread(h, 8, 2, f) == 2) { segs[nseg].a = h[0]; segs[nseg].n = h[1]; segs[nseg].b = malloc(h[1]);
        if (fread(segs[nseg].b, 1, h[1], f) != h[1]) return 2; ++nseg; }
    fclose(f); qsort(segs, nseg, sizeof *segs, cmp);
    size_t total = 0; for (size_t i = 0; i < nseg; ++i) total += segs[i].n;
    uint8_t *ref = malloc(total), *q = ref; for (size_t i = 0; i < nseg; ++i) { memcpy(q, segs[i].b, segs[i].n); q += segs[i].n; }

    const uint32_t who[2] = { 0x072B3FF4u, 0xD058819Fu }; const char *nm[2] = { "Jason", "Lucia" };
    sr_view v, w; int t; int32_t clocks[2]; uint64_t slots[2];
    for (int i = 0; i < 2; ++i) {
        sr_reset(); CHECK(run(img, who[i], &v, &t) == SR_OK);
        printf("%s: %d ticks of searching, awake %.2f h, tired=%d, last meal %.2f h ago\n", nm[i], t,
               (v.clock - v.slept) / 3600.0, v.clock - v.slept >= TIRED_SECONDS, (v.clock - v.meal) / 3600.0);
        CHECK(v.slept == v.cached); CHECK(t <= 20);
        CHECK(run(img, who[i], &w, &t) == SR_OK && t == 1);          /* remembered: no new search */
        clocks[i] = v.clock; slots[i] = v.slot;
    }
    CHECK(writes == 0); CHECK(slots[0] != slots[1]);
    CHECK(run(img, 0x12345678u, &v, 0) == SR_NOTFOUND);

    /* Sleeping: only the timestamp bytes of this character change, nothing else. */
    sr_reset(); CHECK(run(img, who[1], &v, 0) == SR_OK); CHECK(sr_sleep(img, who[1], &v) == SR_OK);
    CHECK(writes == 1 && v.slept == clocks[1]);
    size_t diff = 0, outside = 0; q = ref;
    for (size_t i = 0; i < nseg; ++i) for (size_t k = 0; k < segs[i].n; ++k, ++q) if (*q != segs[i].b[k]) {
        uint64_t a = segs[i].a + k; ++diff; if (a < slots[1] || a >= slots[1] + 4) ++outside; }
    printf("changed bytes: %zu, outside the timestamp: %zu\n", diff, outside);
    CHECK(diff > 0 && diff <= 4 && outside == 0);
    CHECK(sr_sleep(img, who[1], &v) == SR_OK && writes == 1);        /* second time: nothing to do */
    CHECK(run(img, who[0], &w, 0) == SR_OK && w.clock - w.slept >= TIRED_SECONDS);

    /* Fault cases: nothing may ever be written. */
    uint64_t ph = 0, owner = 0;
    for (size_t i = 0; i < nseg && !owner; ++i) for (size_t k = 0; k + 0x84 <= segs[i].n; k += 8) { uint32_t x[3];
        memcpy(x, segs[i].b + k + 0x0C, 12);
        if (x[0] == who[0] && x[1] == 0 && x[2] == 0x25350E5Cu && mem_read(segs[i].a + k + 0x50, &ph, 8) && ph) { int32_t clk; memcpy(&clk, segs[i].b + k + 0x60, 4);
            if (clk == clocks[0]) { owner = segs[i].a + k; break; } } }
    CHECK(owner != 0);
    uint32_t hold = 4, zero = 0, bad = 0xDEADBEEF, save;
    cp(owner + 0x58, &hold, 4, 1); CHECK(sr_sleep(img, who[0], &v) == SR_HOLD); cp(owner + 0x58, &zero, 4, 1);
    int32_t clk = -5, clk0 = clocks[0];
    cp(owner + 0x60, &clk, 4, 1); CHECK(sr_sleep(img, who[0], &v) == SR_RECHECK); cp(owner + 0x60, &clk0, 4, 1);
    cp(ph + 8, &save, 4, 0); cp(ph + 8, &bad, 4, 1); sr_reset(); CHECK(run(img, who[0], &v, 0) == SR_NOTFOUND); cp(ph + 8, &save, 4, 1);
    int32_t nine = 9, eight = 8, k0; cp(slots[0] + 4, &nine, 4, 1); sr_reset(); CHECK(run(img, who[0], &v, 0) == SR_RECHECK); cp(slots[0] + 4, &eight, 4, 1);
    uint64_t lp, ar, badp = 0x1234; cp(ph + 0x70, &lp, 8, 0); cp(ph + 0x70, &badp, 8, 1); CHECK(sr_sleep(img, who[0], &v) == SR_RECHECK); cp(ph + 0x70, &lp, 8, 1);
    cp(lp + 8, &ar, 8, 0); uint32_t cap, big = 100000; cp(ar + 8, &cap, 4, 0); cp(ar + 8, &big, 4, 1); CHECK(sr_sleep(img, who[0], &v) == SR_RECHECK); cp(ar + 8, &cap, 4, 1);
    for (uint32_t i = 0; i < cap; ++i) { uint64_t e = ar + 0x28 + 8ull * i; if (e == slots[0]) continue; cp(e + 4, &k0, 4, 0); cp(e + 4, &eight, 4, 1);
        CHECK(sr_sleep(img, who[0], &v) == SR_RECHECK); cp(e + 4, &k0, 4, 1); break; }
    CHECK(writes == 1);
    CHECK(sr_sleep(img, who[0], &v) == SR_OK && writes == 2 && v.slept == clocks[0]);   /* back to normal afterwards */
    CHECK(sr_step(0, who[0], &v) == SR_HEAP);
    free(ref);
    printf(fails ? "%d FAILURES\n" : "all good\n", fails); return fails != 0;
}
