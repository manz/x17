"""Six-hundred-and-first round: 0x1E1E's shift and bit reversal, and the words around the loops.

Kit 598's loop e (0x1E1E) loads X at A13 + the 10-bit reversal of A3 and ends each round with a
saturating left shift its large values hide.
  s<n>: loop e's first n words, two rounds, X and s at value >> 10: the shift.
  r_<reg>: its first two words, A3 0x155, with one register halved: does it set the width?  r_none.
  w<q>: one word of the straight code round the loops, in the frame of the loop beside it, with
  large values (the kits before used small ones, where a product reads 0).
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk601.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk598  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

WORDS = {
    "f": [
        (0x145B, [0x0040000F, 0xA1008000]),
        (0x1460, [0x070081C3, 0x00000128, 0x014C0000, 0x08001004, 0x04000000, 0x00100100]),
        (0x1466, [0x30100019, 0xA6213500, 0x11803000, 0x4B508001]),
        (0x146A, [0x00202019, 0x00345003, 0x014E0000, 0x00030002]),
        (0x1475, [0x9C01A038, 0x02570103, 0x00910330, 0xEA000000]),
        (0x1490, [0x8040200F, 0xA3708019]),
        (0x1495, [0x00000003, 0x0000A118, 0x01400224, 0x89801C07, 0x00041810, 0x00300100]),
        (0x14B1, [0x40800010, 0x61640000]),
        (0x14B3, [0x00000019, 0x2000A001, 0x20C80284, 0xC0020000]),
        (0x14B8, [0x80029E76, 0x01200000, 0x80332600]),
    ],
    "b": [
        (0x1CA2, [0x00000002, 0x00000000, 0x00180000, 0x08300001, 0x00000000, 0x00001000]),
        (0x1CA8, [0x80000018, 0x20000006, 0x341E1208, 0xA052B000]),
        (0x1CAC, [0x00800018, 0x32243005, 0x00000000, 0x4222B800]),
        (0x1CB0, [0xC6600019, 0x080A8D01, 0x00011008, 0x60528000]),
        (0x1CB4, [0x08F00019, 0xA40E0000, 0x00000001, 0x40528000]),
        (0x1CB8, [0x10002019, 0xA4020800, 0x08003000, 0x44528000]),
        (0x1CC4, [0x00000003, 0x00002008, 0x014E0A42, 0x08202407, 0x00040B40, 0x30200130]),
        (0x1CCA, [0x00000019, 0xA000E810, 0x22100A68, 0xC823A030]),
        (0x1CCE, [0x00000002, 0x00002118, 0x008C0262, 0x18001CE5, 0x00001B18, 0x00401800]),
        (0x1CD4, [0x1C400018, 0x12373502, 0x24350226, 0xE65301E4]),
        (0x1D08, [0xA4000017, 0x2002A004, 0xC0005C01]),
        (0x1D0B, [0x00000002, 0x00002000, 0x008002E4, 0x001840A8, 0x40120300, 0x09010201]),
        (0x1D11, [0x00000002, 0x80002028, 0x00A204A4, 0x08000006, 0x00080200, 0x00C00E00]),
        (0x1D17, [0x10003004, 0x4000ED00, 0x015204E6, 0x00180006, 0x00000000, 0x05000800]),
        (0x1D1D, [0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80]),
        (0x1D23, [0x10004019, 0xA4641D00, 0x03802000, 0x40020000]),
        (0x1D27, [0x08600019, 0x081F0011, 0x00001A40, 0x64230000]),
        (0x1D2B, [0x00000002, 0x00000110, 0x008C0000, 0x10380005, 0x00102820, 0xC1004A00]),
        (0x1D31, [0x98F00004, 0x00000501, 0x015C0000, 0x00000011, 0x00162810, 0x01404000]),
        (0x1D37, [0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086]),
        (0x1D6F, [0x000009C2, 0x80000028, 0x00040000, 0x00200000, 0x20103040, 0x80060680]),
    ],
    "d": [
        (0x1DC4, [0x2C000017, 0x9802A034, 0xC0056D40]),
        (0x1DC7, [0x00000002, 0x00002000, 0x00081368, 0x00000004, 0x000E2B38, 0x00004200]),
        (0x1DCD, [0x80000003, 0x2000F002, 0x0156122B, 0x00000008, 0x00002830, 0x00040C02]),
        (0x1DD3, [0x00000082, 0x40002000, 0x000C196B, 0x00000006, 0x9E4C0580, 0x0000064A]),
        (0x1DD9, [0x08200018, 0x80005790, 0x00501229, 0xC4742C39]),
        (0x1DDD, [0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001]),
        (0x1DE1, [0x98154899, 0x40000002, 0x20D40001, 0xC0050000]),
    ],
    "e": [
        (0x1DF4, [0x090001C3, 0x1E040028, 0x18040000, 0x00200000, 0x00000000, 0x80004030]),
        (0x1DFA, [0xC0960017, 0x100500A0, 0x40000110]),
        (0x1E00, [0x80829DF8, 0x50243007, 0x0600018D, 0x4CC78000]),
        (0x1E08, [0x00000002, 0x00002310, 0x00000248, 0x10000000, 0x000A2B18, 0x01C04A00]),
        (0x1E0E, [0x00000002, 0x00002098, 0x00000868, 0x18100000, 0x00000280, 0x00401800]),
        (0x1E14, [0x00000003, 0x2000F300, 0x01580270, 0x10001401, 0x00020818, 0x20900D00]),
        (0x1E1A, [0x8E000018, 0x42250831, 0x28110635, 0xEC0781D2]),
        (0x1E42, [0x850198F7, 0x00002006, 0xC4500000]),
    ],
}

E = mk598.LOOPS["e"]
REV = [0x500, 0x501, 0x580, 0x581, 0x700, 0x701, 0x780, 0x781]
OPS = {"e": "lde e%d, #%#x", "R": "rimm R%d, #%#x", "A": "lda A%d, #%#x"}


def small(space, a):
    v = mk598.value(space, a)
    return (v - (1 << 24 if v >> 23 else 0) >> 10) & 0xFFFFFF


def finish(head, run):
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + run + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def small_rows():
    head = mk459.plant([(a, small(1, a)) for a in REV]) + mk598.frame("e")
    for i in (*range(1, 13), 14, 15):
        head += K.asm(*K.load24(i, small(3, i)))
    head += K.asm("ldi s13, #0x5A5A") + [K.NOP]
    words = E["words"] * 2
    for n in range(1, len(words) + 1):
        yield "s%02d" % n, finish(head, [x for w in words[:n] for x in w])


def reversal_rows():
    run = [x for w in E["words"][:2] for x in w]
    regs = [(c, i, v) for c in "eR" for i, v in enumerate(E[c], 1) if v > 1 and (c, i) != ("e", 2)]
    for c, i, v in [(None, 0, 0), *regs]:
        head = mk598.frame("e") + K.asm("lda A3, #0x155")
        head += K.asm(OPS[c] % (i, v >> 1)) if c else []
        yield "r_" + ("%s%d" % (c, i) if c else "none"), finish(head + [K.NOP], run)


def word_rows():
    for k, words in WORDS.items():
        for q, w in words:
            yield "w%04x" % q, finish(mk598.frame(k), w)


def rows():
    yield from small_rows()
    yield from reversal_rows()
    yield from word_rows()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as st:
                st.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out601"))
