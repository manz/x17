"""Three-hundred-and-ninety-seventh round: AAC's 0xD5F loop tail, 0xDF6 .. 0xE0B.

ck26 / ck27: pass 1 matches up to 0xDF6, but at 0x1682 on pass 2 silicon has e10 0x282C and
R7 8 where x17 has 0x1535 and 4, so a word between 0xDF6 and 0x1682 writes them otherwise.
x17's tail: 0xDF6 e10 <- #0x1451, 0xDFA e10 <- e10 + R13, 0xDFE (0xCA6's twin), 0xE04, 0xE06
(jump, left out), 0xE09 e10 <- 0x1535, 0xE0B.  census.py's _a frame, p all 0.
  one_QQQQ_S   the word at AAC q 0xQQQQ alone, seeds S (A gen.py, B shifted).
  seq_S        0xDF6 0xDFA 0xDFE 0xE04 0xE09 0xE0B in order.
Read 292 bytes.  Wipe first.

    python3 -I mk397.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0xDF6: [0x00028A38, 0x66A40000, 0x00000046, 0x54211680],
    0xDFA: [0x00200018, 0x1A828000, 0x0002A200, 0x14006800],
    0xDFE: [0x00000162, 0x00000000, 0x00044000, 0x50000000, 0x04000808, 0x300410AC],
    0xE04: [0x0BCD20B2, 0x2BB80388],
    0xE09: [0x0BCDB552, 0x36180068],
    0xE0B: [0x001801D6, 0x00002160, 0xA18AEB00],
}
ONE = (0xDF6, 0xE04, 0xE09, 0xE0B)
SEQ = (0xDF6, 0xDFA, 0xDFE, 0xE04, 0xE09, 0xE0B)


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out397"))
