"""Three-hundred-and-seventy-third round: what sets A5 between AAC 0xAA1 and the fill loop's 0x1770.

Packet 0 on silicon: A5 0xE at 0xAA0, 0x480 (= A1 = A12) at the loop's first 0x1770.  The
straight-line words 0xAA1 .. 0xAA9 and the loop head 0x1760 .. 0x176F, measured ones included
(their kits may have left A5 alone by seed coincidence).  census.py's _a frame (73 slots, mark
last), gen.py (A) and shifted (B) seeds, p all P.  PRED.txt alongside holds x17's rows.
  QQQQ_S_P  word at AAC q 0xQQQQ, seeds S, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk373.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0xAA1, [0x402016C7]),
    (0xAA2, [0x7C0279C6]),
    (0xAA3, [0x406CC0A7]),
    (0xAA4, [0xA2000010, 0xBE07636D]),
    (0xAA6, [0x404003AA]),
    (0xAA7, [0x4C2E2107]),
    (0xAA8, [0x491B816D]),
    (0xAA9, [0x486196EB]),
    (0x1760, [0xF2200C8B]),
    (0x1761, [0x549A096D]),
    (0x1762, [0x14012808]),
    (0x1765, [0x84A00013, 0x23AC6102]),
    (0x1767, [0xA0142E10, 0x40140274]),
    (0x1769, [0x18176EF0, 0x41860000]),
    (0x176B, [0x00200014, 0xB2E40F02]),
    (0x176D, [0x402014E7]),
    (0x176E, [0x40054E0F, 0xA25E0961]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS:
            for shift, tag in ((False, "A"), (True, "B")):
                for p in (0, 1):
                    i += 1
                    words, _ = C.kit(word, shift, p, "a")
                    name = "%04x_%s_%d" % (q, tag, p)
                    K.write(out, name, words)
                    f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out373"))
