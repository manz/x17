"""Five-hundred-and-fifteenth round: where AAC 0x1D40's s10 comes from.

Kits 469 and 514 found 0x1D40 (ac8491f7 0002a005 ca006802) setting s10 to one value in both seed
frames and both p (0xFFBF8F, then 0xFFDC0F), while the route's 0x1D49 checkpoints (ck114, ck115)
read s10 = 0.  Kit 463's A frame, p all 0, then the words below, kit 476's s9 <- e1 copy:
  1d40_r1, 1d40_r2: 0x1D40 alone, twice as separate rows (repeatability)
  1d40_x2:          0x1D40 twice in a row
  1d3d_1d40:        0x1D3D then 0x1D40 (the route's order)
  1d37_1d40:        0x1D37, 0x1D3D, 0x1D40
  s10z, s10v:       s10 <- 0 / 0x123, then 0x1D40
Read 292 bytes.  Wipe first.

    python3 -I mk515.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W1D37 = [0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086]
W1D3D = [0x080711F7, 0xD802A011, 0xCA055D40]
W1D40 = [0xAC8491F7, 0x0002A005, 0xCA006802]


def rows():
    yield "1d40_r1", W1D40
    yield "1d40_r2", W1D40
    yield "1d40_x2", W1D40 + W1D40
    yield "1d3d_1d40", W1D3D + W1D40
    yield "1d37_1d40", W1D37 + W1D3D + W1D40
    yield "s10z", K.asm("ldi s10, #0") + [K.NOP] + W1D40
    yield "s10v", K.asm("ldi s10, #0x123") + [K.NOP] + W1D40


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit([K.NOP] + words + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out515"))
