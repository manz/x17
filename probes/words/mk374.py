"""Three-hundred-and-seventy-fourth round: what 1142a817 b20ce19c ..'s repeat leaves in p5.

Packet 0 on silicon has p5 0 from the fill loop's exit on (00000122 00000108 .. to 882151c1 00000541 ..); x17's 1451 sets p5 after
every 1142a817 b20ce19c ...  Zero seeds but e14 = N, A1 0x480, R1 0x2A70, s3 0x1F, p all 0 but p5 = P, then
1142a817 b20ce19c 40002c00, 840c3592 a0128510's 840c3592 a0128510 and 40c00748 as in the loop, in
census.py's _a frame (73 slots, mark last).
  e_N_P     e14 = N (0, 1, 2, 5), p5 = P.
Read 292 bytes.  Wipe first.

    python3 -I mk374.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

BODY = [0x1142A817, 0xB20CE19C, 0x40002C00, 0x840C3592, 0xA0128510, 0x40C00748]
COUNTS = (0, 1, 2, 5)


def kit(n, p):
    pre = ["lde e14, #%#x" % n, "lda A1, #0x480", "rimm R1, #0x2a70", "ldi s3, #0x1f"]
    pre += K.p_all(0) + (["x18.pset p5"] if p else [])
    w = zero_seeds() + K.asm(*pre) + [K.NOP] + BODY + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for n in COUNTS:
            for p in (0, 1):
                i += 1
                name = "e_%d_%d" % (n, p)
                K.write(out, name, kit(n, p))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out374"))
