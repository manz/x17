"""Five-hundred-and-sixth round: 1c000015 2ce383b8's source p and 00e5db19 01442000 ..'s bound.

Kit 495 set every p alike, so 1c000015 2ce383b8's p6 <- !p6 may read another p; ck104 matches through 1c000015 2ce383b8
but the route splits before 00c00056 08046002 .., after 587f720b's jmp on p6.  Kit 505: 00e5db19 01442000 ..'s p7 <- i16(R6) > K
with 2 <= K < 0x1166.  Kit 463's A frame, p all 0, then:
  132b_p<k>: p<k> set (k = 1 .. 15), 1c000015 2ce383b8.
  1325_r6_<v>: R6 <- v, 00e5db19 01442000 ...
Then kit 476's s9 <- e1 copy.  Read 292 bytes.  Wipe first.

    python3 -I mk506.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W1C0000152CE383B8 = [0x1C000015, 0x2CE383B8]
W00E5DB1901442000 = [0x00E5DB19, 0x01442000, 0x3B000000, 0x01D5B001]


def rows():
    for k in range(1, 16):
        yield "1c0000152ce383b8_p%d" % k, K.asm("x18.pset p%d" % k) + W1C0000152CE383B8
    for v in (0x3, 0x4, 0x10, 0x100, 0x1000, 0x1165):
        yield "00e5db1901442000_r6_%x" % v, K.asm("rimm R6, #%#x" % v) + W00E5DB1901442000


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out506"))
