"""Thirty-eighth round: which p gates a decoder word's s writes.

28200017 60012d50 61fcb804: with p all 0 only R5 += 0x400 (mk36); in a decoder on silicon, with
p0, p7, p10, p12 and p13 set and the rest clear, it also did s1 += 0x800, s3 <- 2 and p10 <- 0.
mk11's regs files (seeds 0) with these p sets:
  w381_live        p7, p10, p12, p13 set (as the decoder)
  w381_no7, w381_no10, w381_no12, w381_no13   the same with one of them clear
All 312 bytes.

    python3 -I mk38.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL, MK = M11.SW, M11.FL, M11.MK

W381 = [0x28200017, 0x60012D50, 0x61FCB804]
LIVE = {7, 10, 12, 13}


def file(ps, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + M11.prep(0)
    w += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + W381 + [K.NOP, K.NOP] + list(FL.dump()) + MK.readback()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w381_live", LIVE)] + [("w381_no%d" % k, LIVE - {k}) for k in sorted(LIVE)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(files, 1):
            K.write(out, name, file(ps, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out38"))
