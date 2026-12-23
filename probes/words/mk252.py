"""Two-hundred-and-fifty-second round: where 00000122 00000108 ..'s s7 (0xFFDBC3) comes from.

Kit 251: 00000122 00000108 40000000 08300000 18182838 80004a0c reads no p, writes e1 + 1,
R6 <- s6 + 3 and s7 <- 0xFFDBC3 with s7 0x723 or 0x1F going in.  Kit 216's frame, p prog, one
input family moved per file.  Read 276 bytes.
  b27_a     A1 .. A15 <- 0x500 + k
  b27_s     s1 .. s15 (but s6, s7) <- 0x40 + k
  b27_e     e2 .. e15 <- 0x2000 + k
  b27_y     (OUT 0x140) Y:0x1010 .. 0x1013 <- 0x111, 0x222, 0x333, 0x444 (e1 0x1010 with the seeds)

    python3 -I mk252.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    a = tuple("lda A%d, #0x%x" % (k, 0x500 + k) for k in range(1, 16))
    s = tuple("ldi s%d, #0x%x" % (k, 0x40 + k) for k in range(1, 16) if k not in (6, 7))
    e = tuple("lde e%d, #0x%x" % (k, 0x2000 + k) for k in range(2, 16))
    files = [("0000012200000108_a", frame(W0000012200000108, over=a)), ("0000012200000108_s", frame(W0000012200000108, over=s)),
             ("0000012200000108_e", frame(W0000012200000108, over=e))]
    seeds = K.seeds
    plant = []
    for i, v in enumerate((0x111, 0x222, 0x333, 0x444)):
        plant += K.asm("ldi s11, #0x%x" % v) + [K.NOP] + K.store(11, 0x1010 + i) + [K.NOP]
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x140
    try:
        files.append(("0000012200000108_y", frame(W0000012200000108)))
    finally:
        K.seeds, mk216.OUT = seeds, 0x100
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out252"))
