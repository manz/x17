"""Sixty-first round: do two decoder words repeat the bundles after them?

In an AAC decoder silicon's e1 ends 2 higher than single-word kits predict after 0x329..0x32C and
after 0x381..0x384, and s5 = R4 = 0x18 at 0x389 where one pass of 0x386 (R4 += 8, s5 <- R4) gives 8.
Three passes of a body holding the ystm (e1 += 1, R <- e1) and 0x386 would give both.  0x381 never
ended alone with p10 set (mk38-mk41): the repeat would have run over the kit's own nops and dump.
Here the decoder's words run straight-line from its state, then a readout, then a halt.  Slots:
0 s1, 1 s3, 2 s5, 3 R4, 4 R5, 5 R8, 6 R10, 7 e1 (out_e via s9).  Read 32 bytes.
  seq381   0x381 28200017 60012d50 61fcb804, 0x384 04040230 50177000, 0x386 20004017 28002500
           00001400; s1 0x480, R5 0, R6 4, R8 0x144E, R10 2, e1 0x144E, p7/p10/p12/p13 set.
           Silicon after 0x386: R8 0x1451, s5 = R4 = 0x18, R5 0xC00, s1 0xC80, s3 2, R10 0.
  seq381_p0  the same with p10 clear
  seq329   0x329 20003017 600105d1 61fe7800, 0x32C 04040230 48173000; e1 0x109F, R4 0x109F,
           R10 2, s3 0, p as seq381.  Silicon: R4 = 0x10A2 after.
  seq329_p0  the same with p10 clear

    python3 -I mk61.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W381 = [0x28200017, 0x60012D50, 0x61FCB804]
W384 = [0x04040230, 0x50177000]
W386 = [0x20004017, 0x28002500, 0x00001400]
W329 = [0x20003017, 0x600105D1, 0x61FE7800]
W32C = [0x04040230, 0x48173000]
LIVE = {7, 10, 12, 13}


def zeros():
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #0" % k, "lde e%d, #0" % k, "lda A%d, #0" % k, "rimm R%d, #0" % k]
    return K.asm(*lines)


def readout():
    w = K.out_s(1, 0) + K.out_s(3, 1) + K.out_s(5, 2) + K.out_r(4, 3) + K.out_r(5, 4) + K.out_r(8, 5) + K.out_r(10, 6)
    return w + [0x2D25D9CF, 0x20000004 | 1 << 5, K.NOP] + K.out_s(9, 7)  # s9 <- e1


def file(body, regs, ps):
    w = K.seeds() + zeros() + K.asm(*regs)
    w += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    w += body + [K.NOP, K.NOP, K.NOP, K.NOP]
    return K.program(w + readout())


def main(out):
    os.makedirs(out, exist_ok=True)
    r381 = ["ldi s1, #0x480", "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x144e"]
    r329 = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    files = [("seq381", W381 + W384 + W386, r381, LIVE), ("seq381_p0", W381 + W384 + W386, r381, LIVE - {10}),
             ("seq329", W329 + W32C, r329, LIVE), ("seq329_p0", W329 + W32C, r329, LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(body, regs, ps))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out61"))
