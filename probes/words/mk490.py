"""Four-hundred-and-ninetieth round: 80000019 ffe80002 .. / 10000012 a0020575 / c0000010 28b87f8d, and 22000019 00064214 ..'s p1 test.

x17 stops at 80000019 ffe80002 80c80000 c0050003 on the route back from 0x1A93.
Kit 463's A / B frames, then kit 476's s9 <- e1 copy:
  QQQQ_<f>_<p>: the word alone, p all p (0 / 1).
  bb_<v>: e3 <- v, then 22000019 00064214 .. (A frame, p 0; its e1 <- R1 + 0x1096 = 0x4097): p1 for v = 0x4096,
          0x4097, 0x4098, 0xC097 (1630 infers p1 <- new e1 > e3).
Read 292 bytes.  Wipe first.

    python3 -I mk490.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk475  # noqa: E402
import mk476  # noqa: E402
import mk488  # noqa: E402

WORD = dict(mk475.WORDS)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), WORD[q], f == "B", p) for q in (0x80000019FFE80002, 0x10000012A0020575, 0xC000001028B87F8D) for f in "AB" for p in (0, 1)]
    rows += [("bb_%04x" % v, K.asm("lde e3, #%#x" % v) + [K.NOP] + mk488.WORD[0x2200001900064214], False, 0) for v in (0x4096, 0x4097, 0x4098, 0xC097)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out490"))
