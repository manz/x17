"""Three-hundred-and-ninety-ninth round: the p1 clear that ends AAC's 0xD5F loop.

ck31: p1 = 1 entering 0xDFE on pass 46, 0 at 0x1682 on pass 47 (e13 1 -> 0 at 0xD66); kit 398
cleared E04 / E09 / E0B / D66 / 1680 alone from p all 1.  Left: 0xDFE, the jump words 0xE06
(x16 on p6), 0xD5F (x00 ctl 3 on p5), 0xD69 (bcc on p8), and the plogs.  Each runs here with p
all 1 but its own jump predicate (cleared, so it falls through), e13 = R13 = E.
census.py's _a frame, gen.py seeds.
  QQQQ_E   the word at AAC q 0xQQQQ alone, E = 1, 0.
  seq_E    DFE E04 E06 E09 E0B D5F D66 D69 1680 in order, p5 / p6 / p8 cleared.
Read 292 bytes.  Wipe first.

    python3 -I mk399.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0xDFE: ([0x00000162, 0x00000000, 0x00044000, 0x50000000, 0x04000808, 0x300410AC], ()),
    0xE04: ([0x0BCD20B2, 0x2BB80388], ()),
    0xE06: ([0x0004E956, 0x0118000D, 0x81FEB200], (6,)),
    0xE09: ([0x0BCDB552, 0x36180068], ()),
    0xE0B: ([0x001801D6, 0x00002160, 0xA18AEB00], ()),
    0xD5F: ([0x00000000, 0x24840060, 0xB0000000, 0x00500003, 0x57100140, 0x00000010, 0x00000000], (5,)),
    0xD66: ([0x002001D6, 0x13402040, 0xA1ABA700], ()),
    0xD69: ([0x00000010, 0xBA040200], (8,)),
    0x1680: ([0x0BC00012, 0x3E080078], ()),
    0x1684: ([0x3D69D9CB], ()),
    0x1685: ([0x2CEA59CB], ()),
    0x16CE: ([0x090A11CB], ()),
}
ONE = (0xDFE, 0xE06, 0xD5F, 0xD69, 0x1684, 0x1685, 0x16CE)
SEQ = (0xDFE, 0xE04, 0xE06, 0xE09, 0xE0B, 0xD5F, 0xD66, 0xD69, 0x1680)


def kit(words, clear, e):
    setup = ["lde e13, #%#x" % e, "rimm R13, #%#x" % e]
    pl = K.p_all(1) + ["x18.pclr p%d" % k for k in clear]
    w = C.seeds(False) + K.asm(*setup, *pl) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x" % q, W[q][0], W[q][1]) for q in ONE]
    rows.append(("seq", [x for q in SEQ for x in W[q][0]], (5, 6, 8)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for tag, words, clear in rows:
            for e in (1, 0):
                i += 1
                name = "%s_%d" % (tag, e)
                K.write(out, name, kit(words, clear, e))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out399"))
