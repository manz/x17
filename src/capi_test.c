/* include/x17.h as a C program uses it: a packet, the interrupt, a wait, a loop cut in slices, a reset. */
#include "x17.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c)                                                    \
    do {                                                            \
        if (!(c)) {                                                 \
            fprintf(stderr, "capi_test.c:%d: %s\n", __LINE__, #c); \
            exit(1);                                                \
        }                                                           \
    } while (0)

static uint32_t sram[X17_SRAM_BYTES / 4];

/* Turn the stream on, read 8 bits, X:0x100 <- 0x1234, halt. */
static const uint32_t reads[] = {
    0xCB80002B, 0xCBC0008B, 0xC400000E, 0xE02500C0, 0xC0000016, 0x00040007, 0xE0000070, 0x40E02006,
    0xCA42468B, 0x4032380A, 0x00000017, 0x31308000, 0xA0000000,
};
/* bcc p0, itself: runs until something stops it. */
static const uint32_t loops[] = {0x00000010, 0x00000000, 0x40000005, 0x40000005};

/* P's rows are spread over four lanes, two syllables at a time. */
static void load(const uint32_t *words, size_t n) {
    for (size_t q = 0; q < n; q++) sram[q / 2 % 4 * 0x1000 + 2 * (q / 8) + q % 2] = words[q];
}

static x17_status run(x17_device *d, uint64_t max) {
    x17_status st;
    x17_run(d, max, &st);
    return st;
}

int main(void) {
    CHECK(x17_open(sram, 16) == NULL);
    x17_device *d = x17_open(sram, sizeof sram);
    CHECK(d != NULL);
    CHECK(x17_write(d, 0x938 + 4 * 2, 0x84006E00)); /* X 0..0x1BFF */
    CHECK(x17_read(d, 0x938 + 4 * 2) == 0x84006E00);
    CHECK(!x17_write(d, 0x100, 0x22000000)); /* the chain is the caller's */

    load(reads, sizeof reads / sizeof *reads);
    CHECK(run(d, 100).state == X17_IDLE && x17_read(d, 0xC10) == 0);
    CHECK(x17_write(d, 0x98C, 1));
    x17_status st = run(d, 100);
    CHECK(st.state == X17_WAITING && !st.irq && x17_read(d, 0xC10) == (0x10000 | st.q));
    CHECK(x17_read(d, 0xA98) == 0x04C00206);
    CHECK(sram[0x10000 / 4 + 0x100] == 0);
    CHECK(x17_queue(d, "\x5A", 1) && x17_read(d, 0x114) == 4);
    st = run(d, 100);
    CHECK(st.state == X17_IDLE && st.irq && st.reason == NULL && x17_read(d, 0x114) == 0);
    CHECK(sram[0x10000 / 4 + 0x100] == 0x1234);
    CHECK(x17_read(d, 0xA98) == 4);
    CHECK(x17_write(d, 0xC48, 4) && !run(d, 0).irq);

    /* The guest writes its SRAM behind x17's back: the next arm runs what is there. */
    load(loops, sizeof loops / sizeof *loops);
    CHECK(x17_write(d, 0x98C, 1));
    for (int i = 0; i < 10; i++) {
        st = run(d, 7);
        CHECK(st.state == X17_RUNNING && st.ran == 7 && x17_read(d, 0xC10) >> 16 == 1);
    }
    x17_reset(d);
    CHECK(run(d, 7).state == X17_IDLE && x17_read(d, 0xA98) == 0);
    CHECK(x17_read(d, 0x938 + 4 * 2) == 0x84006E00);
    x17_close(d);
    return 0;
}
