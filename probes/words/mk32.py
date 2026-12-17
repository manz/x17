"""Thirty-second round: which of two words branches, where to, and on what p.

On silicon a decoder never runs the bundles after 0x39C where x17 falls through, so one of these
is a taken transfer: c0903c51 20200003 (low5 0x11, class-001 second, no row in x17) or 44029556
0a100058 0000be00 (x16, the jump shape with S2[23:9] = 0x5F; x17 reads p2 from S1[8:5], 1271's
x16 jump read its p from S1[27:24], here p10).  Each word at W, two nops, then 0x80 one-syllable
`alu s10, s10, s13, #14` (s13 = 1, s10 = 0) and the readout: slot 0 = s10 = the adds from the
landing on (0x80 = fell through; 0x80 - n = landed n syllables into the sled).  Read 4 bytes.
  x11_p0 / x11_p1     c0903c51 20200003, p all 0 / all 1
  x16_p0 / x16_p1     44029556 0a100058 0000be00, p all 0 / all 1
  x16_only2 / x16_only10   that word with only p2 / only p10 set

    python3 -I mk32.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

X11 = [0xC0903C51, 0x20200003]
X16 = [0x44029556, 0x0A100058, 0x0000BE00]


def file(word, set_p):
    w = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0")
    w += K.asm(*["x18.pset p%d" % k if k in set_p else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    w += word + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x80)
    return K.program(w + [K.NOP, K.NOP] + K.out_s(10, 0))


def main(out):
    os.makedirs(out, exist_ok=True)
    allp = set(range(1, 16))
    files = [("x11_p0", X11, set()), ("x11_p1", X11, allp), ("x16_p0", X16, set()), ("x16_p1", X16, allp),
             ("x16_only2", X16, {2}), ("x16_only10", X16, {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(word, ps))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out32"))
