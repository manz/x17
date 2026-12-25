/* x17 as a device: the sm1 engine behind its registers, for a machine emulator.
 *
 * x17 owns the engine's state.  The caller owns the 128 KB SRAM (host address 0x22020000) and forwards register
 * accesses, packets and the interrupt line.  The SRAM is read and written directly, nothing of it is kept between two
 * bundles, so the caller may change it at any time outside a call.  One device is not thread safe; two are independent.
 */
#ifndef X17_H
#define X17_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define X17_SRAM_BYTES 0x20000

/* About what a bundle takes at the engine's fastest clock (handbook, chapter 6): 9.8 ns, +-3%. */
#define X17_PS_PER_BUNDLE 9800

typedef struct x17_device x17_device;

enum x17_state {
    X17_IDLE = 0,
    X17_RUNNING = 1, /* the budget ran out: call x17_run again */
    X17_WAITING = 2, /* a read past the packet's end: x17_queue lets it go on */
    X17_WEDGED = 3,  /* silicon would never complete: only x17_reset ends it */
    X17_UNKNOWN = 4, /* x17 doesn't know what silicon does at q: only x17_reset ends it */
};

typedef struct x17_status {
    uint32_t state;     /* enum x17_state */
    uint32_t irq;       /* the interrupt line's level, 0 or 1 */
    uint32_t q;         /* the program counter, meaningful unless idle */
    uint64_t ran;       /* bundles this call ran */
    uint64_t total;     /* bundles run since x17_open */
    const char *reason; /* why it wedged or is unknown, else NULL; static storage */
} x17_status;

/* sram is X17_SRAM_BYTES long, little endian as the CPU sees it, and outlives the device.  NULL on a wrong length or
 * without memory. */
x17_device *x17_open(void *sram, size_t len);
void x17_close(x17_device *d);

/* An engine reset: ends a run, a wait or a wedge and drops the packet.  Registers and SRAM stay. */
void x17_reset(x17_device *d);

/* A 32-bit register by its offset from the block's base.  A register x17 doesn't model reads 0, and writing it returns
 * 0 and does nothing.  Modelled:
 *   +0x114 always 0          +0x400..+0x45C            +0x938 + 4i descriptor table, 18 words
 *   +0x984 pass-1 arm        +0x988 entry              +0x98C per-packet arm
 *   +0xA98 status            +0xC10 running and q      +0xC48 acknowledge
 * An arm starts the engine whatever the value; the program runs in x17_run.  A write can change the interrupt line:
 * x17_run(d, 0, &st) reads it back. */
uint32_t x17_read(const x17_device *d, uint32_t off);
int x17_write(x17_device *d, uint32_t off, uint32_t value);

/* Bytes for the input stream, copied.  The caller follows the descriptor chain at +0x100 through its own memory and
 * passes the bytes it names, before the arm or after it; a chain of several may take several calls before the arm, one
 * call after it.  x17 takes them all at once, so the chain is done when this returns: +0x114 reads 0.  An arm drops
 * nothing: what the last packet left unread is read first.  Returns 0 without memory. */
int x17_queue(x17_device *d, const void *packet, size_t len);

/* Run at most max_bundles more.  The engine keeps its place between calls, inside delay slots too.  out may be NULL. */
void x17_run(x17_device *d, uint64_t max_bundles, x17_status *out);

#ifdef __cplusplus
}
#endif

#endif
