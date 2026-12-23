"""Four-hundred-and-seventeenth round: a run of words.

With 1570 (00000003 00000000 ..'s p7 on the old A12) x17 takes silicon's second-pass fall-through at 0c01b808
(ck41's e6 = 0x13C9 is 58027926's lde) and stops at 00200016 04005000 .., an x16 it refuses.  A sweep, no word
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
    (0xA4000010AA46000C, [0xA4000010, 0xAA46000C]),
    (0x410002AA, [0x410002AA]),
    (0x58027926, [0x58027926]),
    (0x48027906, [0x48027906]),
    (0x40002AC9, [0x40002AC9]),
    (0x4540024A, [0x4540024A]),
    (0x4D6EA0A7, [0x4D6EA0A7]),
    (0x806A0C2C, [0x806A0C2C]),
    (0x0C009808, [0x0C009808]),
    (0x806A0BAC, [0x806A0BAC]),
    (0x00007FF900540005, [0x00007FF9, 0x00540005, 0x05010001, 0x0C560000]),
    (0x80000015A96AA882, [0x80000015, 0xA96AA882]),
    (0x450098E5, [0x450098E5]),
    (0x28000012A0050515, [0x28000012, 0xA0050515]),
    (0x0020001604005000, [0x00200016, 0x04005000, 0x000000A8]),
    (0x050098F5A80AA800, [0x050098F5, 0xA80AA800]),
    (0x28000012A005051501, [0x28000012, 0xA0050515]),
    (0x0C00D00801, [0x0C00D008]),
    (0xCF0181D0801002C5, [0xCF0181D0, 0x801002C5]),
    (0x2000A808, [0x2000A808]),
    (0x20A2793320000404, [0x20A27933, 0x20000404]),
    (0x1222791600545500, [0x12227916, 0x00545500, 0xE61A2830]),
    (0x0E207FF600251230, [0x0E207FF6, 0x00251230, 0xE2560000]),
    (0x0000001920040004, [0x00000019, 0x20040004, 0x1ED10521, 0x0A040000]),
    (0x0020001603005000, [0x00200016, 0x03005000, 0x00000088]),
    (0x050098F5A60AA800, [0x050098F5, 0xA60AA800]),
    (0x20000012A0040514, [0x20000012, 0xA0040514]),
]
LOADS = (0x410002AA, 0x40002AC9, 0x4540024A, 0x00007FF900540005, 0x80000015A96AA882, 0x28000012A0050515, 0x0020001604005000, 0x050098F5A80AA800, 0x20A2793320000404, 0x1222791600545500, 0x0E207FF600251230, 0x0000001920040004, 0x0020001603005000, 0x050098F5A60AA800)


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
