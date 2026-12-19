"""Hundred-and-seventy-first round: 1320's e11 repeat at large counts, and the probe counter's width.

rep_*: the AAC program's 0x18F7..0x1901 run (agu10r 00400010 a0076560, then mk86's x18s A / B / C)
from e11 = E, e6 = 0, p all 1.  1320 is measured at e11 0x10 and 0x7B..0x7D only; the program's
post-detour visit enters with e11 = 0x14D4, where x17 runs C E - 2 times (e11 -> 0xFFFD,
e6 -> E + 2).  Slots 0..2 = e11, e6, p2.  Read 12 bytes.
  rep_7e    E 0x7E (the program's call-path visit)
  rep_ff    E 0xFF
  rep_100   E 0x100
  rep_14d4  E 0x14D4 (the post-detour visit)

cnt: lastprobe's counter (ldy, alu add 0x01, st.wr) once on each of Y:0x700 / 0x702 / 0x704 / 0x706,
seeded 0xFE / 0xFF / 0x1234 / 0x2F51.  x17: 0xFF, 0x100, 0x1235, 0x2F52.  Read 16 bytes (each slot's
low half).

    python3 -I mk171.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402
from lastprobe import counter  # noqa: E402

AGU = [0x00400010, 0xA0076560]


def x18(w3):
    return [0x00000018, 0xC9800020, w3, 0x0C000101]


RUN = AGU + x18(0x004180EE) + x18(0x002180EE) + x18(0x000180EE)
REP = (("rep_7e", 0x7E), ("rep_ff", 0xFF), ("rep_100", 0x100), ("rep_14d4", 0x14D4))
SEEDS = (0xFE, 0xFF, 0x1234, 0x2F51)


def rep(e11):
    w = K.seeds() + K.asm(*K.p_all(1), "lde e6, #0", "lde e11, #%#x" % e11) + [K.NOP, K.NOP]
    w += RUN + [K.NOP, K.NOP, K.NOP]
    return w + K.out_e(11, 0) + K.out_e(6, 1) + K.out_p(2, 2)


def cnt():
    w = K.seeds()
    for i, v in enumerate(SEEDS):
        w += K.asm(*K.load24(13, v)) + [K.NOP] + K.store(13, K.YOUT + 2 * i) + [K.NOP]
    for i in range(len(SEEDS)):
        w += counter(K.YOUT + 2 * i)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, e11) in enumerate(REP, 1):
            K.write(out, name, rep(e11))
            f.write("%d %s one 12\n" % (i, name))
        K.write(out, "cnt", cnt())
        f.write("%d cnt one 16\n" % (len(REP) + 1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out171"))
