"""Five-hundred-and-fifteenth round: where ac8491f7 0002a005 ..'s s10 comes from.

Kits 469 and 514 found ac8491f7 0002a005 ca006802 setting s10 to one value in both seed
frames and both p (0xFFBF8F, then 0xFFDC0F), while the route's 388729f7 c002a007 .. checkpoints (ck114, ck115)
read s10 = 0.  Kit 463's A frame, p all 0, then the words below, kit 476's s9 <- e1 copy:
  1d40_r1, 1d40_r2: ac8491f7 0002a005 .. alone, twice as separate rows (repeatability)
  1d40_x2:          ac8491f7 0002a005 .. twice in a row
  1d3d_1d40:        080711f7 d802a011 .. then ac8491f7 0002a005 .. (the route's order)
  1d37_1d40:        30f09064 00000500 .., 080711f7 d802a011 .., ac8491f7 0002a005 ..
  s10z, s10v:       s10 <- 0 / 0x123, then ac8491f7 0002a005 ..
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

W30F0906400000500 = [0x30F09064, 0x00000500, 0x01540000, 0x9830000A, 0x20042829, 0x02404086]
W080711F7D802A011 = [0x080711F7, 0xD802A011, 0xCA055D40]
WAC8491F70002A005 = [0xAC8491F7, 0x0002A005, 0xCA006802]


def rows():
    yield "ac8491f70002a005_r1", WAC8491F70002A005
    yield "ac8491f70002a005_r2", WAC8491F70002A005
    yield "ac8491f70002a005_x2", WAC8491F70002A005 + WAC8491F70002A005
    yield "080711f7d802a011_1d40", W080711F7D802A011 + WAC8491F70002A005
    yield "30f0906400000500_1d40", W30F0906400000500 + W080711F7D802A011 + WAC8491F70002A005
    yield "s10z", K.asm("ldi s10, #0") + [K.NOP] + WAC8491F70002A005
    yield "s10v", K.asm("ldi s10, #0x123") + [K.NOP] + WAC8491F70002A005


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows(), 1):
            K.write(out, name, mk463.kit([K.NOP] + words + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out515"))
