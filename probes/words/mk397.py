"""Three-hundred-and-ninety-seventh round: 00000000 24840060 .. loop tail, a run of words.

ck26 / ck27: pass 1 matches up to 00028a38 66a40000 .., but at 0bc00012 36080070 on pass 2 silicon has e10 0x282C and
R7 8 where x17 has 0x1535 and 4, so a word between 00028a38 66a40000 .. and 0bc00012 36080070 writes them otherwise.
x17's tail: 00028a38 66a40000 .. e10 <- #0x1451, 0xDFA e10 <- e10 + R13, 00000162 00000000 .. (00000162 00000000 ..'s twin), 0bcd20b2 2bb80388, 0004e956 0118000d ..
(jump, left out), 0bcdb552 36180068 e10 <- 0x1535, 0xE0B.  census.py's _a frame, p all 0.
  one_QQQQ_S   the word at 0xQQQQ alone, seeds S (A gen.py, B shifted).
  seq_S        00028a38 66a40000 .. 00200018 1a828000 .. 00000162 00000000 .. 0bcd20b2 2bb80388 0bcdb552 36180068 001801d6 00002160 .. in order.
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
    0x00028A3866A4000001: [0x00028A38, 0x66A40000, 0x00000046, 0x54211680],
    0x002000181A82800001: [0x00200018, 0x1A828000, 0x0002A200, 0x14006800],
    0x0000016200000000000440005000000001: [0x00000162, 0x00000000, 0x00044000, 0x50000000, 0x04000808, 0x300410AC],
    0x0BCD20B22BB80388: [0x0BCD20B2, 0x2BB80388],
    0x0BCDB55236180068: [0x0BCDB552, 0x36180068],
    0x001801D600002160: [0x001801D6, 0x00002160, 0xA18AEB00],
}
ONE = (0x00028A3866A4000001, 0x0BCD20B22BB80388, 0x0BCDB55236180068, 0x001801D600002160)
SEQ = (0x00028A3866A4000001, 0x002000181A82800001, 0x0000016200000000000440005000000001, 0x0BCD20B22BB80388, 0x0BCDB55236180068, 0x001801D600002160)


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
