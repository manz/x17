"""Hundred-and-fifty-sixth round: which p 1379's loop leaves, and who clears it.

In the longer program p5 went 1 -> 0 across 00023a97 0086ca00 80030300 and 1379's loop;
nothing else moved.  Kit 155's frame (the program's registers and p, p5 = 1), slots 0..14 =
p1..p15.  Read 60 bytes.
  full       00023a97 0086ca00 .., prologue, loop, its a014a610 4014026f slot, nops   (kit 155's "full")
  lde_loop   e6 = 0x2F by lde instead of 00023a97 0086ca00 .. (e3 0x11D4 likewise), the rest the same
  arm_only   00023a97 0086ca00 .., then 0x50 nops (no loop)

    python3 -I mk156.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk155", os.path.join(HERE, "mk155.py"))
M155 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M155)
M151 = M155.M151


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def frame():
    w = K.seeds()
    for k in range(0x40):
        w += K.asm("ldi s9, #%#x" % (0x100 + k)) + K.store(9, 0x282A + k) + [K.NOP]
    lines = ["lde e%d, #%#x" % (k, M155.E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, M155.R.get(k, 0)) for k in range(1, 16)]
    lines += ["lda A%d, #%#x" % (k, M155.A.get(k, 0)) for k in range(1, 16)] + K.p_all(0) + ["x18.pset p%d" % k for k in M155.P]
    lines += ["ldi s%d, #%#x" % (k, M155.S.get(k, 0)) for k in range(1, 16)]
    return w + K.asm(*lines) + [K.NOP, K.NOP]


def kit(name):
    w = frame()
    if name == "full":
        w += M155.SETUP + M151.BODY + M155.SLOT
    elif name == "lde_loop":
        w += K.asm("lde e6, #0x2f", "lde e3, #0x11d4") + [K.NOP] + M151.BODY + M155.SLOT
    else:
        w += M155.SETUP + [K.NOP] * 0x50
    w += [K.NOP] * 6
    for k in range(1, 16):
        w += copy_p(k) + K.out_s(12, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, name in enumerate(("full", "lde_loop", "arm_only"), 1):
            K.write(out, name, kit(name))
            f.write("%d %s one 60\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out156"))
