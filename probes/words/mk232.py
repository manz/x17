"""Two-hundred-and-thirty-second round: the real 000001c0 ccf00318 ..'s e3 step, and 1142a817 b20ce19c .. against s11.

Kit 231: one whole pass with the real 000001c0 ccf00318 .. (f15 -0xCC4) reached 484009eb with e3 0x484 and R1
0x484; kit 228 / 229 with f15 re-aimed (10) kept e3 0x480 and gave R1 e3 + 1.  The re-aim
rewrites w1[31:18] and w2[0], so those bits also carry the e3 step.  Here 000001c0 ccf00318 .. keeps w1 whole
(0xCCF00318) and clears w2[0] only: f15 0x333C, a forward jump of 0x333C, landing on e11 <- e12, a
nop and kit 177's readout (q < 0x4000, the gap left empty).  R seeded Rk = 0x10 k unless noted,
e3 0x480, e12 0x123, e10 0, p prog.  Read 276 bytes.
  far_e7_4     e7 4
  far_e7_9     e7 9
  far_r0       e7 4, R1 .. R15 0
And 1142a817 b20ce19c ..'s + 3 in sequence (kit 231 spread kept it, kit 230's handed-in state did not): the
sequence kits all had s11 3 (the Y store's source).  Kit 230's s_full frame with s11 set:
  s11_3  s11_10  s11_0

    python3 -I mk232.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk177 import readout  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk220 import E11_E12  # noqa: E402
from mk230 import SEQ_STATE, single  # noqa: E402

REAL_177D = [0x000001C0, 0xCCF00318, 0x00008242, 0x20000001, 0x02000060, 0x00200008, 0x00000000]
FAR = 0x333C


def far(e7, seeded=True):
    rs = ["rimm R%d, #%d" % (k, 0x10 * k if seeded else 0) for k in range(1, 16)]
    pre = rs + ["lde e3, #0x480", "lde e7, #%d" % e7, "lde e12, #0x123", "lde e10, #0"]
    w = K.seeds() + K.asm(*pre, *mk180.p_lines(0, PROG_P)) + [K.NOP, K.NOP]
    q = len(w)
    w += REAL_177D + [K.NOP] * 6
    words = dict(enumerate(w))
    tail = [E11_E12, K.NOP] + readout() + K.asm("x17.halt")
    words.update({q + FAR + i: x for i, x in enumerate(tail)})
    assert max(words) < 0x4000
    return K.lanes_bin(words)


def main(out):
    os.makedirs(out, exist_ok=True)
    blobs = [("far_e7_4", far(4)), ("far_e7_9", far(9)), ("far_r0", far(4, seeded=False))]
    full = tuple(SEQ_STATE.values())
    w1777 = dict(WORDS)["w1142a817b20ce19c"]
    for name, v in (("s11_3", 3), ("s11_10", 0x10), ("s11_0", 0)):
        blobs.append((name, K.program(single(w1777, full + ("ldi s11, #%d" % v,)))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, blob) in enumerate(blobs, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(blob)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out232"))
