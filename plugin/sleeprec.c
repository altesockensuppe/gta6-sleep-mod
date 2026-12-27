#include "sleeprec.h"

#define CHUNK        0x10000u
#define CHUNKS_TICK  16u          /* 1 MiB per tick */
#define MAX_CAP      256u
#define MAX_EVENTS   64u

typedef struct { uint64_t type; uint32_t count, capacity; uint64_t stride, flags, desc; } map_header;
typedef struct { uint64_t bucket; uint32_t key, pad; uint64_t owner; } map_entry;
typedef struct { uint64_t type, array; uint32_t size, pad; } event_list;
typedef struct { uint64_t type; uint32_t capacity, pad0, stride; uint8_t rest[20]; } event_array;
typedef struct { int32_t time, kind; } event_rec;

_Static_assert(sizeof(map_header) == 40, "map_header");
_Static_assert(sizeof(map_entry) == 24, "map_entry");
_Static_assert(offsetof(event_list, size) == 0x10, "event_list");
_Static_assert(sizeof(event_array) == 0x28 && offsetof(event_array, stride) == 0x10, "event_array");
_Static_assert(sizeof(event_rec) == 8, "event_rec");

typedef struct { uint32_t character, index, scope; } lead_id;
static const lead_id kLeads[2] = {
    { 0x072B3FF4u, 0u, 0x25350E5Cu },   /* Jason */
    { 0xD058819Fu, 1u, 0xB3634B85u },   /* Lucia */
};

typedef struct { uint64_t begin, end; } range;
static range    g_rng[2];
static unsigned g_nrng;

static uint64_t g_bind_map;      /* remembered map + slot, validated again before every use */
static uint32_t g_bind_slot;
static uint32_t g_bind_char;

static int      g_scanning;
static unsigned g_scan_rng;
static uint64_t g_scan_pos;
static uint64_t g_found_map, g_found_owner;
static uint32_t g_found_slot;
static int      g_found_many;

/* Static instead of stack: the DLL has no __chkstk. Everything runs on the script thread. */
static uint8_t   g_chunk[CHUNK];
static map_entry g_entries[MAX_CAP];
static event_rec g_events[MAX_EVENTS];

static int in_heap(uint64_t p, uint64_t n)
{
    for (unsigned i = 0; i < g_nrng; ++i)
        if (p >= g_rng[i].begin && p < g_rng[i].end && n <= g_rng[i].end - p)
            return 1;
    return 0;
}

static int load(uint64_t p, void *dst, size_t n)
{
    return in_heap(p, n) && mem_read(p, dst, n);
}

static int refresh_heap(uint64_t image)
{
    uint64_t young = 0, old = 0, size = 0;
    g_nrng = 0;
    if (!image || !mem_read(image + RVA_HEAP_YOUNG, &young, 8) ||
        !mem_read(image + RVA_HEAP_OLD, &old, 8) || !mem_read(image + RVA_HEAP_SIZE, &size, 8))
        return 0;
    if (young < 0x10000u || old < 0x10000u || ((young | old) & 7u) ||
        young > PTR_MASK - HEAP_SPAN || old > PTR_MASK - HEAP_SPAN || size < 0x1000u || size > HEAP_SPAN)
        return 0;
    /* `size` is the used size counted from the base. */
    g_rng[g_nrng].begin = young;
    g_rng[g_nrng++].end = young + size;
    if (old != young) {
        g_rng[g_nrng].begin = old;
        g_rng[g_nrng++].end = old + HEAP_SPAN;
    }
    return 1;
}

static const lead_id *lead_of(uint32_t character)
{
    for (unsigned i = 0; i < 2; ++i)
        if (kLeads[i].character == character)
            return &kLeads[i];
    return 0;
}

static int header_ok(uint64_t image, uint64_t p, map_header *h)
{
    return load(p, h, sizeof *h) && (h->type & PTR_MASK) == image + RVA_MAP_TYPE &&
           h->stride == sizeof(map_entry) && h->count && h->count <= h->capacity &&
           h->capacity <= MAX_CAP && in_heap(p, sizeof *h + (uint64_t)h->capacity * sizeof(map_entry));
}

/* Map -> entry -> owner -> physique record: every step must match the character. */
static int owner_ok(const lead_id *lead, const map_entry *e, uint64_t *physique)
{
    uint32_t id[3], record_char;
    return e->key == lead->character && in_heap(e->owner, 0x84) &&
           load(e->owner + 0x0C, id, sizeof id) && id[0] == lead->character &&
           id[1] == lead->index && id[2] == lead->scope &&
           load(e->owner + 0x50, physique, 8) && in_heap(*physique, 0x78) &&
           load(*physique + 8, &record_char, 4) && record_char == lead->character;
}

static sr_status read_view(uint64_t image, const lead_id *lead, uint64_t map, uint32_t slot, sr_view *v)
{
    map_header h;
    map_entry e;
    event_list list;
    event_array arr;
    uint64_t physique, list_ptr, first;
    uint32_t hold;

    if (!map || !header_ok(image, map, &h) || slot >= h.capacity ||
        !load(map + sizeof h + (uint64_t)slot * sizeof e, &e, sizeof e) || !owner_ok(lead, &e, &physique))
        return SR_NOTFOUND;
    if (!load(e.owner + 0x58, &hold, 4) || !load(e.owner + 0x60, &v->clock, 4) ||
        !load(e.owner + 0x78, &v->cached, 4) || !load(e.owner + 0x7C, &v->meal, 4))
        return SR_RECHECK;
    if (hold)
        return SR_HOLD;
    if (v->clock <= 0 || v->cached <= 0)
        return SR_RECHECK;
    if (!load(physique + 0x70, &list_ptr, 8) || !load(list_ptr, &list, sizeof list) || !list.type || !list.size ||
        !load(list.array, &arr, sizeof arr) || !arr.type || arr.stride != sizeof(event_rec) ||
        arr.capacity > MAX_EVENTS || list.size > arr.capacity ||
        !in_heap(list.array, sizeof arr + (uint64_t)arr.capacity * sizeof(event_rec)))
        return SR_RECHECK;
    first = list.array + sizeof arr;
    if (!load(first, g_events, list.size * sizeof(event_rec)))
        return SR_RECHECK;
    v->slot = 0;
    for (uint32_t i = 0; i < list.size; ++i) {
        if (g_events[i].kind != EVENT_SLEEP)
            continue;
        if (v->slot)
            return SR_RECHECK;                      /* duplicate: do not guess */
        v->slot = first + (uint64_t)i * sizeof(event_rec);
        v->slept = g_events[i].time;
    }
    return v->slot && v->slept > 0 ? SR_OK : SR_RECHECK;
}

static void inspect(uint64_t image, const lead_id *lead, uint64_t p)
{
    map_header h;
    if (!header_ok(image, p, &h) || !load(p + sizeof h, g_entries, h.capacity * sizeof(map_entry)))
        return;
    for (uint32_t i = 0; i < h.capacity; ++i) {
        uint64_t physique;
        if (!owner_ok(lead, &g_entries[i], &physique))
            continue;
        if (g_found_map && g_found_owner != g_entries[i].owner)
            g_found_many = 1;
        g_found_map = p;
        g_found_slot = i;
        g_found_owner = g_entries[i].owner;
    }
}

void sr_reset(void)
{
    g_bind_map = 0;
    g_scanning = 0;
}

static sr_status scan(uint64_t image, const lead_id *lead)
{
    if (!g_scanning) {
        g_scanning = 1;
        g_scan_rng = 0;
        g_scan_pos = g_rng[0].begin;
        g_found_map = g_found_owner = 0;
        g_found_many = 0;
    }
    for (unsigned n = 0; n < CHUNKS_TICK; ++n) {
        while (g_scan_rng < g_nrng &&
               (g_scan_pos >= g_rng[g_scan_rng].end || g_scan_pos < g_rng[g_scan_rng].begin)) {
            if (++g_scan_rng < g_nrng)
                g_scan_pos = g_rng[g_scan_rng].begin;
        }
        if (g_scan_rng >= g_nrng) {
            g_scanning = 0;
            if (g_found_many)
                return SR_AMBIGUOUS;
            if (!g_found_map)
                return SR_NOTFOUND;
            g_bind_map = g_found_map;
            g_bind_slot = g_found_slot;
            g_bind_char = lead->character;
            return SR_OK;
        }
        uint64_t left = g_rng[g_scan_rng].end - g_scan_pos;
        uint32_t len = left < CHUNK ? (uint32_t)left : CHUNK;
        if (mem_read(g_scan_pos, g_chunk, len))
            for (uint32_t i = 0; i + 8 <= len; i += 8)
                if ((*(const uint64_t *)(const void *)(g_chunk + i) & PTR_MASK) == image + RVA_MAP_TYPE)
                    inspect(image, lead, g_scan_pos + i);
        g_scan_pos += len;
    }
    return SR_BUSY;
}

sr_status sr_step(uint64_t image, uint32_t character, sr_view *out)
{
    const lead_id *lead = lead_of(character);
    if (!lead)
        return SR_NOTFOUND;
    if (!refresh_heap(image)) {
        sr_reset();
        return SR_HEAP;
    }
    if (g_bind_map && g_bind_char == character) {
        sr_status s = read_view(image, lead, g_bind_map, g_bind_slot, out);
        if (s != SR_NOTFOUND)
            return s;
    }
    if (g_bind_map) {               /* other character or heap rearranged: search again */
        g_bind_map = 0;
        g_scanning = 0;
    }
    sr_status s = scan(image, lead);
    return s == SR_OK ? read_view(image, lead, g_bind_map, g_bind_slot, out) : s;
}

sr_status sr_sleep(uint64_t image, uint32_t character, sr_view *out)
{
    event_rec before, after;
    /* Validate everything again within the same tick; no pointer is trusted across ticks. */
    sr_status s = sr_step(image, character, out);
    if (s != SR_OK)
        return s;
    if (out->slept >= out->clock)
        return SR_OK;
    before.time = out->slept;
    before.kind = EVENT_SLEEP;
    if (!mem_write_i32(out->slot, &before, out->clock) || !load(out->slot, &after, sizeof after) ||
        after.time != out->clock || after.kind != EVENT_SLEEP)
        return SR_WRITE;
    out->slept = after.time;
    return SR_OK;
}
