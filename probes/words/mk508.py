"""Five-hundred-and-eighth round: what 00000003 00000000 ..'s p7 tests.

1584 read p7 <- (Y:[e1] != 0) from kit 474 (Y 0xA01 / 0xD01 gave 1) and ck76 (0 gave 0); ck110:
silicon's second pass loads A10 <- Y:[0x14E8] = 0x240 and still falls through 00021fd6 07000006 .., which jumps
on p7 (kit 474).  Kit 463's A frame, p all 0, then Y:[0x700] <- v (s14, kit 477's store), e1 <-
0x700, 0x144A, kit 476's s9 <- e1 copy:
  y_<v>.
Read 292 bytes.  Wipe first.

    python3 -I mk508.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk477  # noqa: E402

W4A = [0x00000003, 0x00000000, 0x8694E000, 0x0800000C, 0x0004C000, 0x00200120]
VALUES = (0x0, 0x1, 0x2, 0x240, 0x241, 0x7FF, 0x800, 0xA00, 0xA01, 0x7FFF, 0x8000, 0xFFFF)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate(VALUES, 1):
            pre = K.asm(*K.load24(14, v)) + K.asm("lde e1, #%#x" % mk477.CELL) + mk477.STORE
            pre += K.asm("lde e1, #%#x" % mk477.CELL)  # the store leaves e1 at 0x3E00
            K.write(out, "y_%x" % v, mk463.kit(pre + [K.NOP] + W4A + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d y_%x one 292\n" % (i, v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out508"))
