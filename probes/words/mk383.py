"""Three-hundred-and-eighty-third round: a run of words's loop with small counts.

ck17: after the route's loop silicon has e5 two counts lower than x17 (0xFFFD) and A7 = 1, the
first Y word 20f4a070 406e0000 reads, while e3 / R8 / p4 match: the delay-slot words 20f4a070 406e0000 / 6a000019 00070816 .. look to run
once, at the exit, with c0000003 20000001 .. repeating alone.  Each file runs c0000003 20180001 .. (its jump lands on c0000003 20000001 ..,
which sits in its own delay slot), or c0000003 20000001 .. alone, then 20f4a070 406e0000 / 6a000019 00070816 .., from e5 = N, A7 = 0x480,
e3 = 0x12A4, R5 = 0x12A0, Y:[0x12A4] = 1, Y:[0x12A2] = 0x400, Y:[0x129C] = 0xE0, p all 1, gen.py's
other seeds, census.py's _a frame.  PRED.txt holds x17's rows (every pass runs both slots).
  ent_N   ent c65 / c6b, N the e5 seed.
Read 292 bytes.  Wipe first.

    python3 -I mk383.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WC000000320180001 = [0xC0000003, 0x20180001, 0x180E6000, 0xA2800007, 0x00004002, 0x003CE600]
WC000000320000001180E6000 = [0xC0000003, 0x20000001, 0x180E6000, 0x82800007, 0x00004002, 0x001CC000]
W20F4A070406E0000 = [0x20F4A070, 0x406E0000]
W6A00001900070816 = [0x6A000019, 0x00070816, 0x00022008, 0x27D38000]
YS = [(0x12A4, 1), (0x12A2, 0x400), (0x129C, 0xE0)]


def kit(ent, n):
    w = []
    for addr, v in YS:
        w += K.asm("ldi s2, #%d" % v) + [K.NOP] + K.store(2, addr) + [K.NOP]
    w += C.seeds(False)
    w += K.asm("lde e5, #%d" % n, "lde e3, #0x12a4", "rimm R5, #0x12a0", "lda A7, #0x480", *K.p_all(1)) + [K.NOP]
    w += (WC000000320180001 if ent == "c000000320180001" else []) + WC000000320000001180E6000 + W20F4A070406E0000 + W6A00001900070816 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for ent in ("c000000320180001", "c000000320000001180e6000"):
            for n in (1, 2, 3, 5):
                i += 1
                name = "%s_%d" % (ent, n)
                K.write(out, name, kit(ent, n))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out383"))
