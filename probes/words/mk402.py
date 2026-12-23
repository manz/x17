"""Four-hundred-and-second round: where 0a000019 081c0068 ..'s e13 comes from.

Kit 401: 0a000019 081c0068 .. alone writes e13 (A 0, B 0xCC3D, not from w2: a memory load) and sets p10, p13.
On the route e13 <- 0x400 at the loop's first exit (ck32).  Here Y:[0x100k] <- 0x500 + 0x10k and
X:[0x100k] <- 0x700 + 0x10k for k = 0 .. 15 before the seeds, then e_k <- 0x100k, A_k <- 0x100k
(k = 1 .. 15) and R_k <- R (k = 1 .. 15).  census.py's _a frame, p all 0.
  m_R      R = 0, 0x100 (an R-indexed address moves by one cell pattern).
Read 292 bytes.  Wipe first.

    python3 -I mk402.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0A000019081C0068 = [0x0A000019, 0x081C0068, 0x00000200, 0x75600000]


def kit(r):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
        pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["rimm R%d, #%#x" % (k, r) for k in range(1, 16)]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(0)) + [K.NOP] + W0A000019081C0068 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, r in enumerate((0, 0x100), 1):
            name = "m_%x" % r
            K.write(out, name, kit(r))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out402"))
