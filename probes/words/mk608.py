"""Six-hundred-and-eighth round: sums past 24 bits in the transform's last pass, and 0x143B's p7.

0x1E36 and 0x1E3C put a rounded sum in s4 / s2, and the next word scales it down by s3 = 19.  x17 holds
the sum to 24 bits first, so its peaks stop at +-16; the route's go to -18.
  a<c>_1: 0x1E36 alone, s4's operands from CASES[c].       a<c>_2: then 0x1E3C (s8 <- s4 >> s3).
  a<c>_3: 0x1E36, three nops, 0x1E3C.                      a<c>_4: 0x1E36, 0x1E3C, 0x1E1E.
  b<c>_1: 0x1E3C alone, s2's operands from CASES[c].       b<c>_2: then 0x1E1E (s2 <- s2 >> s3).
  b<c>_3: 0x1E3C, three nops, 0x1E1E.
  p<r>_<p>: 0x143B with R6 = R6S[r], p all p.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk608.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

W1E36 = [0x00000003, 0xA000F000, 0x014008F0, 0x00001405, 0x00040000, 0x00000900]
W1E3C = [0x0E000018, 0x6804E800, 0x00040001, 0x81044118]
W1E1E = [0x000000E2, 0x00000110, 0x04402001, 0x13033DA3, 0x88D85843, 0x00001E80]
W143B = [0x00280000, 0x00000000, 0xD001C000, 0xC0000000, 0x0600A080, 0xC6000030, 0x00000000]
# a, b, c: 2 * a * b -+ c, as fractions of 1: just inside, 1.125, 1.5, 1.9 of full scale, both signs
CASES = [(0x600000, 0x7FFFFF, 0x100000), (0x700000, 0x7FFFFF, 0x200000), (0x7FFFFF, 0x7FFFFF, 0x400000),
         (0x7FFFFF, 0x7FFFFF, 0x733333), (0xA00000, 0x7FFFFF, 0xF00000), (0x900000, 0x7FFFFF, 0xE00000),
         (0x800001, 0x7FFFFF, 0xC00000), (0x800001, 0x7FFFFF, 0x8CCCCD)]
R6S = (0, 1, 0x100, 0x7FFF, 0x8000, 0xFFFF)
NEG = lambda v: -v & 0xFFFFFF  # noqa: E731


def frame(s, words, p=0, r6=None):
    head = C.seeds(False)
    for k, v in sorted(s.items()):
        head += K.asm(*K.load24(k, v))
    if r6 is not None:
        head += K.asm("rimm R6, #%#x" % r6)
    head += K.asm(*K.p_all(p)) + [K.NOP]
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def rows():
    gap = [K.NOP] * 3
    out = []
    for i, (a, b, c) in enumerate(CASES):
        s = {7: a, 8: b, 5: NEG(c), 4: 0, 3: 19, 2: 0, 6: 0, 1: 0}
        for n, w in enumerate((W1E36, W1E36 + W1E3C, W1E36 + gap + W1E3C, W1E36 + W1E3C + W1E1E), 1):
            out.append(("a%d_%d" % (i, n), frame(s, w)))
        s = {2: a, 8: b, 6: c, 1: 0, 3: 19, 4: 0, 5: 0, 7: 0}
        for n, w in enumerate((W1E3C, W1E3C + W1E1E, W1E3C + gap + W1E1E), 1):
            out.append(("b%d_%d" % (i, n), frame(s, w)))
    return out + [("p%d_%d" % (i, p), frame({}, W143B, p, r)) for i, r in enumerate(R6S) for p in (0, 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out608"))
