/* x17 as a device: what a machine emulator does to run one packet.  Build and run it with `zig build example-device`.
 * program.h is `x17 asm --format c examples/device.sm`. */
#include "x17.h"

#include "program.h"

#include <stdio.h>

enum { TABLE = 0x938, ENTRY = 0x988, ARM = 0x98C, STATUS = 0xA98, ACK = 0xC48 };
enum { DONE = 1 << 2, X_BASE = 0x10000 };

/* The machine's 128 KB at 0x22020000.  The guest CPU reads and writes the same bytes. */
static uint32_t sram[X17_SRAM_BYTES / 4];

/* Mode 0's table: the X and Y addresses the program can reach. */
static const uint32_t mode0[18] = {[2] = 0x84006E00, [10] = 0xC600B800, [11] = 0x848CBA5D, [12] = 0xC013F7FB};

/* A program's syllables are spread over four lanes. */
static void load(const uint32_t *words, size_t n) {
    for (size_t q = 0; q < n; q++) sram[q / 2 % 4 * 0x1000 + q / 8 * 2 + q % 2] = words[q];
}

/* One timer tick of the machine: hand the engine its share of bundles.  Returns 0 when it needs no more of them. */
static int tick(x17_device *d, uint64_t ns, x17_status *st) {
    x17_run(d, ns * 1000 / X17_PS_PER_BUNDLE, st);
    if (st->state == X17_WEDGED || st->state == X17_UNKNOWN)
        fprintf(stderr, "sm1 stopped at q 0x%x: %s\n", (unsigned)st->q, st->reason);
    return st->state == X17_RUNNING;
}

int main(void) {
    x17_device *d = x17_open(sram, sizeof sram);
    if (!d) return 1;

    /* What the guest's driver does once, as register and SRAM writes. */
    for (uint32_t i = 0; i < 18; i++) x17_write(d, TABLE + 4 * i, mode0[i]);
    load(program, sizeof program / sizeof *program);
    x17_write(d, ENTRY, 0);

    /* One packet: its bytes, the arm, then run until the interrupt. */
    const uint8_t packet[] = {0x15};
    if (!x17_queue(d, packet, sizeof packet)) return 1;
    x17_write(d, ARM, 1);
    x17_status st;
    while (tick(d, 100, &st)) {}
    if (st.state != X17_IDLE || !st.irq || !(x17_read(d, STATUS) & DONE)) return 1;

    /* The interrupt handler: read the result, then acknowledge, which lowers the line. */
    uint32_t result = sram[X_BASE / 4 + 0x100];
    x17_write(d, ACK, DONE);
    x17_run(d, 0, &st);
    printf("X:0x100 = 0x%x after %llu bundles, irq %u\n", (unsigned)result, (unsigned long long)st.total, (unsigned)st.irq);
    x17_close(d);
    return result == 2 * packet[0] && !st.irq ? 0 : 1;
}
