"""Three-hundred-and-sixty-seventh round: the decode bodies 0x1689 .. 0x16CB and 0x16EF .. 0x1731.

x17 branches around both (0x1686 br p11, 0x16EC br p5); silicon's packet 0 seems to run them
(e6 0, p9 0 and one more e13 step by 0xE06).  One row per distinct unmeasured word, in
census.py's _a frame (73 slots, mark last), p all 0, gen.py (A) and shifted (B) seeds.  PRED.txt alongside holds x17's rows.
  QQQQ_S    word at AAC q 0xQQQQ, seeds S.
Read 292 bytes.  Wipe first.

    python3 -I mk367.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0x1689, [0x68027986]),
    (0x168A, [0x004001D0, 0x75860050]),
    (0x168C, [0x00A01176, 0x18242000, 0xA3452100]),
    (0x168F, [0xC812812C]),
    (0x1690, [0xE0153410, 0x4014013C]),
    (0x1692, [0x48002149]),
    (0x1693, [0x49108065]),
    (0x1694, [0x4400B9C5]),
    (0x1695, [0x070201D7, 0x00B02500, 0xC2200000]),
    (0x1698, [0x6CA0296D]),
    (0x1699, [0xB8000018, 0x00998004, 0xB00000C8, 0x60000000]),
    (0x169D, [0x00000019, 0x06000048, 0x80000000, 0x40548B92]),
    (0x16A1, [0x04000017, 0x20CEA500, 0xC0204801]),
    (0x16A4, [0x000001C2, 0x00000000, 0x01520000, 0x0048000C, 0x11400000, 0x80000041]),
    (0x16AA, [0x4400A1D5, 0xA1600502]),
    (0x16AC, [0x0E007FF6, 0x15000007, 0x94000044]),
    (0x16AF, [0xA4000012, 0xB7D4F5A4]),
    (0x16B1, [0x01400016, 0x0B005000, 0x00000098]),
    (0x16B4, [0x290520F5, 0xB60F7000]),
    (0x16B6, [0xA4000012, 0xA00485A4]),
    (0x16B8, [0x1C027930, 0xE01C40BF]),
    (0x16BA, [0x40003DC9]),
    (0x16BB, [0x00827937, 0x40060000, 0x8E000EEA]),
    (0x16BE, [0x410007C8]),
    (0x16BF, [0x01110236, 0x1E9C20A0, 0xA5800500]),
    (0x16C2, [0x8C000017, 0x7802A021, 0xC00A5280]),
    (0x16C5, [0x50000016, 0x10000044, 0x21FFFA01]),
    (0x16C8, [0x510208E5]),
    (0x16C9, [0x08000012, 0xA0010541]),
    (0x16CB, [0x403EE50B]),
    (0x16F0, [0x002001D0, 0x75860050]),
    (0x16F2, [0x00A00976, 0x18242000, 0xA5452100]),
    (0x16FE, [0x54A0296D]),
    (0x16FF, [0xB8000018, 0x00998004, 0x500000C8, 0x60000000]),
    (0x1715, [0xA4000012, 0xABD4F5A4]),
    (0x1717, [0x01400016, 0x05005000, 0x00000098]),
    (0x171A, [0x290520F5, 0xAA0F7000]),
    (0x1725, [0x01110236, 0x1E9C2020, 0xA5800500]),
    (0x1728, [0x8C000017, 0x7802A011, 0xC00A5280]),
    (0x172B, [0x50000016, 0x10000024, 0x21FFFA01]),
    (0x1731, [0x403EC2CB]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag in ((False, "A"), (True, "B")):
                i += 1
                words, _ = C.kit(word, shift, 0, "a")
                name = "%04x_%s" % (q, tag)
                K.write(out, name, words)
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out367"))
