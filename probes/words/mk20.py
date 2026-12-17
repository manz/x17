"""Twentieth round: a stop's shadow with a branch in it, a bcc that ends runs, and ALAC's 0x1C7.

stop_*  A decoder's init pass ends `x17.stopx` (001fbff7 31308000 a0000002), storing Y:[e1] <- s1,
        then two shadow bundles: bcc p0 #0x87 (fd6f0810 c0404087, its head an ALU word) and st1
        Y:[e1] <- s1 (40400628).  x17 runs both, so the st1 overwrites the stop's store; silicon
        keeps the stop's value.  Here e1 = 0x700, e2 = 0x702, s1 = 0x800, s2 = 0x2222,
        Y:0x700..0x703 = 0x5A5A before; read 8 bytes after the run.
  stop_orig     the decoder's words: Y:0x700 = 0x800 (st1 skipped) or the bcc head's new s1
  stop_nop_st   nop, then st1 Y:[e2] <- s2 (40800648): Y:0x702 = 0x2222 iff a second shadow
                bundle stores
  stop_bcc_st   the bcc, then st1 Y:[e2] <- s2
  stop_bnt_st   the bcc on p5 (clear: not taken, c042c087), then st1 Y:[e2] <- s2
w13dd_fP  0014c210 40180008 (mk18 / mk19 stored nothing after it) as mk.py's flow files: counters
          16.. never running means the run ended at the word; a skipped range is a jump.  448 bytes.
w1c7_sJ   30003019 9a205505 48683602 8e000000 (an x19 an ALAC decoder stops on) as mk11's regs
          files, p all 0.  312 bytes.

    python3 -I mk20.py [OUTDIR]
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
MK = M11.MK

STOPX = [0x001FBFF7, 0x31308000, 0xA0000002]
BCC = [0xFD6F0810, 0xC0404087]
BCC_P5 = [0xFD6F0810, 0xC042C087]
ST1_S1E1 = [0x40400628]
ST1_S2E2 = [0x40800648]
W13DD = [0x0014C210, 0x40180008]
W1C7 = [0x30003019, 0x9A205505, 0x48683602, 0x8E000000]


def stop_file(shadow):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in range(0x700, 0x704):
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s1, #0x800", "ldi s2, #0x2222", "lde e2, #0x702", "x18.pclr p5", "lde e1, #0x700")
    return K.program(w + [K.NOP, K.NOP] + STOPX + shadow + [K.NOP] * 8)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [
        ("stop_orig", stop_file(BCC + ST1_S1E1), 8),
        ("stop_nop_st", stop_file([K.NOP] + ST1_S2E2), 8),
        ("stop_bcc_st", stop_file(BCC + ST1_S2E2), 8),
        ("stop_bnt_st", stop_file(BCC_P5 + ST1_S2E2), 8),
    ]
    files += [("w13dd_f%d" % p, MK.flow("w13dd", W13DD, p), 448) for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, data, n in files:
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one %d\n" % (i, name, n))
        for j in (0, 1):
            i += 1
            K.write(out, "w1c7_s%d" % j, M11.regs(W1C7, j, 0, i))
            f.write("%d w1c7_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out20"))
