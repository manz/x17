"""P5: the rounded x18 MAC (x18.mac, w3[8] = 1) at full 24-bit operands.

x18.macf (w3[8] = 0) is measured at 24 bits: acc = (sx24(hi_in) << 24) + lo_in + 2 a b, clamped
to 48 bits; hi = acc >> 24, lo = acc mod 2^24 (665, 668, 701, 1214).  x18.mac is measured at
16-bit operands only, where it adds 2^23 to the sum the hi write sees (601, 665).
Hypothesis: at 24 bits too, mac.hi = (acc + 2^23) >> 24 and mac.lo = macf.lo.

Each pair runs mac (mac_*.bin) or macf (macf_*.bin): s1 = a, s2 = b, s3 = hi_in, s4 = lo_in
(ldi-built, never s0: 1213), then `x18.mac(f) s9, #5, s1, s2, s3, s4, s10`.
Results in slot 2i (hi) and 2i + 1 (lo) (kitlib: Y:0x700 + 2 slot, 0x701 + 2 slot); 20 pairs a file.

    python3 -I mk.py OUTDIR
"""
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

M = K.M24
EDGE = [(0x7FFFFF, 0x7FFFFF, 0, 0), (-0x800000, -0x800000, 0, 0), (0x7FFFFF, -0x800000, 0, 0),
        (0x400000, 0x400001, 0, 0), (-0x400000, 0x400001, 0, 0), (0x123456, 0x654321, 0, 0),
        (0x000001, 0x400000, 0, 0), (0x000001, 0x3FFFFF, 0, 0), (-1, 0x400000, 0, 0),
        (0x010000, 0x008000, 0, 0x7FFFFF), (0x010000, 0x008000, 0, 0x800000),
        (0x7FFFFF, 0x7FFFFF, 0x3FFFFF, 0xFFFFFF), (0x7FFFFF, 0x7FFFFF, -0x400000, 0),
        (-0x800000, 0x7FFFFF, 0x400000, 0x000001), (0x2AAAAA, -0x555555, 0x000010, 0x123456),
        (0x000100, 0x000100, 0, 0), (0x00FFFF, 0x00FFFF, 0, 0), (0x018000, 0x018000, 0, 0x7FFFFF),
        (-0x018000, 0x018000, -1, 0xFFFFFF), (0x7FFFFF, 0x000001, 0, 0x7FFFFF)]


def acc_of(a, b, hi, lo):
    acc = (K.sx24(hi) << 24) + (lo & M) + 2 * K.sx24(a) * K.sx24(b)
    return max(-(1 << 47), min((1 << 47) - 1, acc))


def predict(a, b, hi, lo, rounded):
    acc = acc_of(a, b, hi, lo)
    h = (acc + (1 << 23)) >> 24 if rounded else acc >> 24
    return h & M, acc & M


def words(pairs, op):
    w = K.seeds()
    for i, (a, b, hi, lo) in enumerate(pairs):
        lines = K.load24(1, a) + K.load24(2, b) + K.load24(3, hi) + K.load24(4, lo)
        w += K.asm(*lines) + [K.NOP]
        w += K.asm("%s s9, #5, s1, s2, s3, s4, s10" % op) + [K.NOP, K.NOP]
        w += K.out_s(9, 2 * i) + K.out_s(10, 2 * i + 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    rng = random.Random(1225)
    sets = {"edge": EDGE}
    for n in range(4):
        sets["rand%d" % n] = [(rng.randrange(-0x800000, 0x800000), rng.randrange(-0x800000, 0x800000),
                               rng.choice([0, 0, rng.randrange(-0x800000, 0x800000)]), rng.randrange(0, 0x1000000))
                              for _ in range(20)]
    lines = ["# P5 mac24: slot 2i = hi, 2i + 1 = lo, i = 0..19; read 160 bytes",
             "# columns: pair a b hi_in lo_in | macf hi lo (measured model) | mac hi lo (hypothesis: +2^23 on hi only)",
             "# mac differs from the hypothesis -> say how: rounded lo, a 16-bit path, saturation, or a hang"]
    for name, pairs in sets.items():
        for op in ("x18.mac", "x18.macf"):
            K.write(out, "%s_%s" % ("mac" if op == "x18.mac" else "macf", name), words(pairs, op))
        for i, (a, b, hi, lo) in enumerate(pairs):
            fh, fl = predict(a, b, hi, lo, False)
            mh, ml = predict(a, b, hi, lo, True)
            lines.append("%s %2d  %06x %06x %06x %06x | macf %06x %06x | mac %06x %06x"
                         % (name, i, a & M, b & M, hi & M, lo & M, fh, fl, mh, ml))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
