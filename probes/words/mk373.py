"""Three-hundred-and-seventy-third round: what sets A5 between 402016c7 and the fill loop's 026003f7 4283ca00 ...

Packet 0 on silicon: A5 0xE at 0xAA0, 0x480 (= A1 = A12) at the loop's first 026003f7 4283ca00 ...  The
straight-line words a run of words and the loop head a run of words, measured ones included
(their kits may have left A5 alone by seed coincidence).  census.py's _a frame (73 slots, mark
last), gen.py (A) and shifted (B) seeds, p all P.  PRED.txt alongside holds x17's rows.
  QQQQ_S_P  word at 0xQQQQ, seeds S, p all P.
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
    (0x402016C7, [0x402016C7]),
    (0x7C0279C6, [0x7C0279C6]),
    (0x406CC0A7, [0x406CC0A7]),
    (0xA2000010BE07636D, [0xA2000010, 0xBE07636D]),
    (0x404003AA, [0x404003AA]),
    (0x4C2E2107, [0x4C2E2107]),
    (0x491B816D, [0x491B816D]),
    (0x486196EB, [0x486196EB]),
    (0xF2200C8B, [0xF2200C8B]),
    (0x549A096D, [0x549A096D]),
    (0x14012808, [0x14012808]),
    (0x84A0001323AC6102, [0x84A00013, 0x23AC6102]),
    (0xA0142E1040140274, [0xA0142E10, 0x40140274]),
    (0x18176EF041860000, [0x18176EF0, 0x41860000]),
    (0x00200014B2E40F02, [0x00200014, 0xB2E40F02]),
    (0x402014E7, [0x402014E7]),
    (0x40054E0FA25E0961, [0x40054E0F, 0xA25E0961]),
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
