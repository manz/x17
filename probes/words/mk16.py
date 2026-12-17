"""Sixteenth round: the two words that steer a decoder into the k = 1 spin on its first packet.

x17's path: 23e0002c (rli: R<h[30:27]> = R4 and s<h[24:21]> = s15 <- #h[20:5] = 1), much later
83629517 000000a7 20000008 (x17 rsub op 0: p<S1[7:4]> = p10 <- R<S2[4:1]> = R4 == 0, 878), then
x00 ctl 2 on p10 jumps toward the spin.  On silicon the decoder plays, so one of these differs.
  w12c_sJ     seeds J, the rli word, the sweep dump: R4 and s15 (x17: both 1).
  w24d_rV_pP  seeds 0, R4 = V (1 / 0 / 0x3002), p all P, the rsub word, the sweep dump:
              p10 (x17: R4 == 0) and A15 (x17: unchanged).
All 312 bytes, one arm.

    python3 -I mk16.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
SW, FL = MK.SW, MK.FL

W12C = [0x23E0002C]
W24D = [0x83629517, 0x000000A7, 0x20000008]


def regs(word, j, pre, p, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + K.asm(*pre)
    return w + K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w12c_s%d" % j, regs(W12C, j, [], 0, 0)) for j in (0, 1)]
    files += [("w24d_r%x_p%d" % (v, p), regs(W24D, 0, ["rimm R4, #%#x" % v], p, 0))
              for v, p in ((1, 1), (0, 0), (0x3002, 1), (1, 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, _) in enumerate(files, 1):
            f.write("%d %s one 312\n" % (i, name))
    for i, (name, _) in enumerate(files, 1):
        args = name.split("_")
        if name.startswith("w12c"):
            K.write(out, name, regs(W12C, int(args[1][1:]), [], 0, i))
        else:
            K.write(out, name, regs(W24D, 0, ["rimm R4, #%#x" % int(args[1][1:], 16)], int(args[2][1:]), i))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out16"))
