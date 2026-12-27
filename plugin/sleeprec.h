/* Find, read and set the sleep entry in the script heap of GTA VI 1.0.2.1 (Series X).
 *
 * No OS dependencies: memory is accessed through mem_read / mem_write_i32, so that
 * tests/test_sleeprec.c can run the same code against a real heap snapshot.
 *
 * Structure and validation chain follow Kerosene (MIT, ACDevkit), training_data.cpp / NOTES.md.
 * Game logic (script gamemodes, f_1F9369): event 8 = last sleep, read from the list on every
 * recalculation; tired as soon as clock - event 8 >= 0x2A300 s (48 h).
 */
#ifndef SLEEPREC_H
#define SLEEPREC_H
#include <stdint.h>
#include <stddef.h>

#define GAME_COFF_TIMESTAMP 0x6AF783D4u
#define RVA_HEAP_YOUNG 0xABCE178u
#define RVA_HEAP_SIZE  0xABCE1B0u
#define RVA_HEAP_OLD   0xABCE1E8u
#define RVA_MAP_TYPE   0xABC4750u
#define HEAP_SPAN      0x1000000u     /* 16 MiB */
#define PTR_MASK       0x00FFFFFFFFFFFFFFull
#define EVENT_SLEEP    8
#define EVENT_MEAL     9
#define TIRED_SECONDS  172800

/* Host functions: 1 = everything read/written, 0 = not. They must never crash. */
int mem_read(uint64_t addr, void *dst, size_t n);
/* Writes 4 bytes only if addr still holds exactly the 8 bytes `expect8`. */
int mem_write_i32(uint64_t addr, const void *expect8, int32_t value);

typedef enum {
    SR_OK = 0,
    SR_BUSY,        /* search still running, next tick */
    SR_HEAP,        /* script heap not there (loading) */
    SR_NOTFOUND,    /* record not found */
    SR_AMBIGUOUS,   /* several different records: touch nothing */
    SR_HOLD,        /* the game has paused the simulation (mission or similar) */
    SR_RECHECK,     /* structure inconsistent right now: touch nothing */
    SR_WRITE        /* write failed */
} sr_status;

typedef struct {
    int32_t clock;      /* simulation clock, seconds since 1970 */
    int32_t slept;      /* time of the sleep event in the list */
    int32_t cached;     /* value taken over by the game (owner+0x78) */
    int32_t meal;       /* last meal (owner+0x7C) */
    uint64_t slot;      /* address of the event */
} sr_view;

void      sr_reset(void);
sr_status sr_step(uint64_t image, uint32_t character, sr_view *out);  /* once per tick */
sr_status sr_sleep(uint64_t image, uint32_t character, sr_view *out); /* after SR_OK */

#endif
