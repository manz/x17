"""Three-hundred-and-sixty-seventh round: the decode bodies 68027986 .. 403ee50b and 68027986 .. 403ec2cb.

x17 branches around both (2c024008 br p11, 14024008 br p5); silicon's packet 0 seems to run them
(e6 0, p9 0 and one more e13 step by 0004e956 0118000d ..).  One row per distinct unmeasured word, in
census.py's _a frame (73 slots, mark last), p all 0, gen.py (A) and shifted (B) seeds.  PRED.txt alongside holds x17's rows.
  QQQQ_S    word at 0xQQQQ, seeds S.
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
    (0x68027986, [0x68027986]),
    (0x004001D075860050, [0x004001D0, 0x75860050]),
    (0x00A0117618242000A3452100, [0x00A01176, 0x18242000, 0xA3452100]),
    (0xC812812C, [0xC812812C]),
    (0xE01534104014013C, [0xE0153410, 0x4014013C]),
    (0x48002149, [0x48002149]),
    (0x49108065, [0x49108065]),
    (0x4400B9C501, [0x4400B9C5]),
    (0x070201D700B02500, [0x070201D7, 0x00B02500, 0xC2200000]),
    (0x6CA0296D, [0x6CA0296D]),
    (0xB800001800998004B00000C8, [0xB8000018, 0x00998004, 0xB00000C8, 0x60000000]),
    (0x000000190600004880000000, [0x00000019, 0x06000048, 0x80000000, 0x40548B92]),
    (0x0400001720CEA500, [0x04000017, 0x20CEA500, 0xC0204801]),
    (0x000001C20000000001520000, [0x000001C2, 0x00000000, 0x01520000, 0x0048000C, 0x11400000, 0x80000041]),
    (0x4400A1D5A1600502, [0x4400A1D5, 0xA1600502]),
    (0x0E007FF615000007, [0x0E007FF6, 0x15000007, 0x94000044]),
    (0xA4000012B7D4F5A4, [0xA4000012, 0xB7D4F5A4]),
    (0x014000160B005000, [0x01400016, 0x0B005000, 0x00000098]),
    (0x290520F5B60F7000, [0x290520F5, 0xB60F7000]),
    (0xA4000012A00485A4, [0xA4000012, 0xA00485A4]),
    (0x1C027930E01C40BF, [0x1C027930, 0xE01C40BF]),
    (0x40003DC9, [0x40003DC9]),
    (0x0082793740060000, [0x00827937, 0x40060000, 0x8E000EEA]),
    (0x410007C8, [0x410007C8]),
    (0x011102361E9C20A0, [0x01110236, 0x1E9C20A0, 0xA5800500]),
    (0x8C0000177802A021C00A5280, [0x8C000017, 0x7802A021, 0xC00A5280]),
    (0x500000161000004421FFFA01, [0x50000016, 0x10000044, 0x21FFFA01]),
    (0x510208E501, [0x510208E5]),
    (0x08000012A001054102, [0x08000012, 0xA0010541]),
    (0x403EE50B, [0x403EE50B]),
    (0x002001D075860050, [0x002001D0, 0x75860050]),
    (0x00A0097618242000, [0x00A00976, 0x18242000, 0xA5452100]),
    (0x54A0296D01, [0x54A0296D]),
    (0xB800001800998004500000C8, [0xB8000018, 0x00998004, 0x500000C8, 0x60000000]),
    (0xA4000012ABD4F5A4, [0xA4000012, 0xABD4F5A4]),
    (0x014000160500500000000098, [0x01400016, 0x05005000, 0x00000098]),
    (0x290520F5AA0F7000, [0x290520F5, 0xAA0F7000]),
    (0x011102361E9C2020, [0x01110236, 0x1E9C2020, 0xA5800500]),
    (0x8C0000177802A011, [0x8C000017, 0x7802A011, 0xC00A5280]),
    (0x500000161000002421FFFA0101, [0x50000016, 0x10000024, 0x21FFFA01]),
    (0x403EC2CB, [0x403EC2CB]),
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
