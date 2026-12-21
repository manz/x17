"""Four-hundred-and-seventeenth round: every AAC route word from 0xC16 to 0xC4A.

With 1570 (0xC02's p7 on the old A12) x17 takes silicon's second-pass fall-through at 0xC15
(ck41's e6 = 0x13C9 is 0xC19's lde) and stops at 0xC2B, an x16 it refuses.  A sweep, no word
here measured before, census.py's _a frame:
  QQQQ_S_P   word alone, gen.py (A) / shifted (B) seeds, p all P (kit 411's layout)
  ld_QQQQ_R  the loads with kit 412's X / Y presets (e = A = 0x100k, R_k = R), p all 0
Read 292 bytes.  Wipe first.

    python3 -I mk417.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402
import mk412  # noqa: E402

WORDS = [
    (0xC16, [0xA4000010, 0xAA46000C]),
    (0xC18, [0x410002AA]),
    (0xC19, [0x58027926]),
    (0xC1A, [0x48027906]),
    (0xC1B, [0x40002AC9]),
    (0xC1C, [0x4540024A]),
    (0xC1D, [0x4D6EA0A7]),
    (0xC1E, [0x806A0C2C]),
    (0xC1F, [0x0C009808]),
    (0xC20, [0x806A0BAC]),
    (0xC22, [0x00007FF9, 0x00540005, 0x05010001, 0x0C560000]),
    (0xC26, [0x80000015, 0xA96AA882]),
    (0xC28, [0x450098E5]),
    (0xC29, [0x28000012, 0xA0050515]),
    (0xC2B, [0x00200016, 0x04005000, 0x000000A8]),
    (0xC2E, [0x050098F5, 0xA80AA800]),
    (0xC30, [0x28000012, 0xA0050515]),
    (0xC32, [0x0C00D008]),
    (0xC35, [0xCF0181D0, 0x801002C5]),
    (0xC37, [0x2000A808]),
    (0xC39, [0x20A27933, 0x20000404]),
    (0xC3B, [0x12227916, 0x00545500, 0xE61A2830]),
    (0xC3E, [0x0E207FF6, 0x00251230, 0xE2560000]),
    (0xC41, [0x00000019, 0x20040004, 0x1ED10521, 0x0A040000]),
    (0xC45, [0x00200016, 0x03005000, 0x00000088]),
    (0xC48, [0x050098F5, 0xA60AA800]),
    (0xC4A, [0x20000012, 0xA0040514]),
]
LOADS = (0xC18, 0xC1B, 0xC1C, 0xC22, 0xC26, 0xC29, 0xC2B, 0xC2E, 0xC39, 0xC3B, 0xC3E, 0xC41, 0xC45, 0xC48)


def main(out):
    os.makedirs(out, exist_ok=True)
    w = dict(WORDS)
    rows = []
    for q, words in WORDS:
        for s in "AB":
            for p in (0, 1):
                rows.append(("%04x_%s_%d" % (q, s, p), mk411.kit(words, s == "B", p)))
    for q in LOADS:
        for r in (0, 0x100):
            rows.append(("ld_%04x_%x" % (q, r), mk412.ld(w[q], r)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out417"))
