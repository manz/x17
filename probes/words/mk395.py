"""Three-hundred-and-ninety-fifth round: 00000000 24840060 .. loop body, one pass straight-line.

ck26: across 00000000 24840060 .. / 002001d6 13402040 .. / 00000010 ba040200 / 0bc00012 3e080078, pass 1, e12 4 -> 8 (x17 0) and A5 0 -> 4; pass 2
e12 0xC, A5 8, R7 8.  00000000 24840060 b0000000 00500003 57100140 00000010 00000000 is
x00 control 3 on p<w4[31:28]> = p5: with p all 0 it falls through, so it runs here alone.
census.py's _a frame, p all 0.
  one_QQQQ_S   the word at 0xQQQQ alone, seeds S (A gen.py, B shifted).
  seq_S        00000000 24840060 .. 002001d6 13402040 .. 00000010 ba040200 0bc00012 3e080078 0bc00012 36080070 3d69d9cb 2cea59cb in order (2c024008's br left out).
Read 292 bytes.  Wipe first.

    python3 -I mk395.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0x0000000024840060: [0x00000000, 0x24840060, 0xB0000000, 0x00500003, 0x57100140, 0x00000010, 0x00000000],
    0x002001D613402040: [0x002001D6, 0x13402040, 0xA1ABA700],
    0x00000010BA040200: [0x00000010, 0xBA040200],
    0x0BC000123E080078: [0x0BC00012, 0x3E080078],
    0x0BC000123608007001: [0x0BC00012, 0x36080070],
    0x3D69D9CB: [0x3D69D9CB],
    0x2CEA59CB: [0x2CEA59CB],
}
ONE = (0x0000000024840060, 0x00000010BA040200, 0x0BC000123E080078, 0x3D69D9CB, 0x2CEA59CB)
SEQ = (0x0000000024840060, 0x002001D613402040, 0x00000010BA040200, 0x0BC000123E080078, 0x0BC000123608007001, 0x3D69D9CB, 0x2CEA59CB)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one_%04x" % q, W[q]) for q in ONE] + [("seq", [x for q in SEQ for x in W[q]])]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for tag, words in rows:
            for shift, sn in ((False, "A"), (True, "B")):
                i += 1
                name = "%s_%s" % (tag, sn)
                K.write(out, name, C.kit(words, shift, 0, "a")[0])
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out395"))
