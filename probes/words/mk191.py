"""Hundred-and-ninety-first round: 00000003 00300120 .. with p9 set (what 0c054e17 18069200 .. leaves), alone.

Kit 190: 0c054e17 18069200 .. then 00000003 00300120 .. never reaches the readout (even 12 nops apart); each alone completes.
0c054e17 18069200 .. sets p9; kits 181 / 182 ran 00000003 00300120 .. only with p9 clear (or p all set, a different mode).
Markers: slot pair 69 = started 0x5A00 + n, slot pair 70 = done 0xD000 + n (both halves written,
so hi << 8 | lo & 0xFF reads them whole); slots 0..68 zeroed first.
  e1, e20, e0  00000003 00300120 .. alone, p prog + p9, e3 0x2A70, e4 1 / 0x20 / 0, A6 0x480; kit 177's 69-slot
               readout after 12 nops, then the markers.  284 bytes.
  clr          lde e4 #0x20, 0xA13, x18.pclr p9, 00000003 00300120 .., 12 nops; same readout.  284 bytes.
  lad          00000003 00300120 .. in kit 178's ladder, p prog + p9 (kitlib's seeds: e4 0x1040).  20 bytes.
prog: p0..p4, p6, p8, p10, p12..p14.

    python3 -I mk191.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk177 import readout  # noqa: E402
from mk187 import PROG_P, W_0C054E1718069200, W_0000000300300120, p_lines  # noqa: E402

P9 = PROG_P + (9,)


def half(addr, v):
    return K.asm(*K.load24(11, v)) + [K.NOP] + K.store(11, addr) + [K.NOP]


def mark(n, v):
    return half(K.YOUT + 2 * n, v) + half(K.YOUT + 2 * n + 1, v >> 8)


def frame(n, over, words):
    w = K.seeds()
    for k in range(69):
        w += half(K.YOUT + 2 * k, 0) + half(K.YOUT + 2 * k + 1, 0)
    w += mark(70, 0)
    w += mark(69, 0x5A00 + n)
    w += K.asm("lda A6, #0x480", "lde e3, #0x2a70", *over) + [K.NOP] * 8
    for word in words:
        w += word
    return w + [K.NOP] * 12 + readout() + mark(70, 0xD000 + n)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = W_0000000300300120  # mk180.lad reads its module's WORD
    p9 = p_lines(0, P9)
    files = (
        ("e1", frame(1, ("lde e4, #1", *p9), (W_0000000300300120,)), 284),
        ("e20", frame(2, ("lde e4, #0x20", *p9), (W_0000000300300120,)), 284),
        ("e0", frame(3, ("lde e4, #0", *p9), (W_0000000300300120,)), 284),
        ("clr", frame(4, p_lines(0, PROG_P), ([0x50000406], W_0C054E1718069200, K.asm("x18.pclr p9"), W_0000000300300120)), 284),
        ("lad", mk180.lad(0, P9), 20),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out191"))
