"""Thirty-ninth round: how a p10-gated word stops repeating, and an MP3 word.

28200017 60012d50 61fcb804 never returned with p10 set and seeded registers (mk38); in a decoder
on silicon, with s1 = 0x480, s3 = 0, R5 = 0x400 and p0, p7, p10, p12, p13 set, it ran on to the
next bundle with s1 = 0xC80, s3 = 2, p10 = 0.  Here every s, e, R and A is 0 except as named,
p as the decoder; the word, two nops, the sweep dump (312 bytes).
  w381_dec      s1 = 0x480, R5 = 0x400 (the decoder's state)
  w381_s3_1     the same with s3 = 1
  w381_r5_0     the same with R5 = 0
  w381_s1_0     the same with s1 = 0
w1bf_sJ  000001d7 2003005b 70045a0a (an MP3 decoder stops on it): mk11's regs files (312 bytes).

    python3 -I mk39.py [OUTDIR]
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
SW, FL = M11.SW, M11.FL

W381 = [0x28200017, 0x60012D50, 0x61FCB804]
W1BF = [0x000001D7, 0x2003005B, 0x70045A0A]
LIVE = {7, 10, 12, 13}


def zeros():
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #0" % k, "lde e%d, #0" % k, "lda A%d, #0" % k, "rimm R%d, #0" % k]
    return K.asm(*lines)


def dec_file(regs, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + zeros()
    w += K.asm(*["ldi s%d, #%#x" % (k, v) for k, v in regs.get("s", {}).items()])
    w += K.asm(*["rimm R%d, #%#x" % (k, v) for k, v in regs.get("R", {}).items()])
    w += K.asm(*["x18.pset p%d" % k if k in LIVE else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + W381 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w381_dec", {"s": {1: 0x480}, "R": {5: 0x400}}),
             ("w381_s3_1", {"s": {1: 0x480, 3: 1}, "R": {5: 0x400}}),
             ("w381_r5_0", {"s": {1: 0x480}}),
             ("w381_s1_0", {"R": {5: 0x400}})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, regs in files:
            i += 1
            K.write(out, name, dec_file(regs, i))
            f.write("%d %s one 312\n" % (i, name))
        for j in (0, 1):
            i += 1
            K.write(out, "w1bf_s%d" % j, M11.regs(W1BF, j, 0, i))
            f.write("%d w1bf_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out39"))
