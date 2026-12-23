"""Five-hundred-and-ninth round: which register 00000003 00000000 ..'s p7 reads.

Kit 508: p7 = 1 for every Y:[e1] (0 included) in kit 463's A frame, where every register is planted
nonzero; the route's two passes leave it 0 (ck76, ck110), with R1 = R3 = A12 = 0 among others.
Kit 463's A frame, p all 0, one register zeroed, 00000003 00000000 .., kit 476's s9 <- e1 copy:
  z_<reg> for s1 .. s15, e2 .. e15, R1 .. R15, A1 .. A15.
Read 292 bytes.  Wipe first.

    python3 -I mk509.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W4A = [0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120]


def rows():
    for k in range(1, 16):
        yield "z_s%d" % k, "ldi s%d, #0" % k
    for k in range(2, 16):
        yield "z_e%d" % k, "lde e%d, #0" % k
    for k in range(1, 16):
        yield "z_R%d" % k, "rimm R%d, #0" % k
    for k in range(1, 16):
        yield "z_A%d" % k, "lda A%d, #0" % k


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, line) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(K.asm(line) + [K.NOP] + W4A + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out509"))
