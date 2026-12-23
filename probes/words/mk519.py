"""Five-hundred-and-nineteenth round: a run of words's X -> Y table copy.

1656 sends the route from a run of words; a run of words then copy X:0x149E .. 0x14B0 (ck122:
silicon's table equals x17's) into Y:0x1080 .. 0x1091, odd bundles loading s12 / s13 <- X:[A13]
and pointing e1 at a cell, even ones storing, some skipped.  x17's skips leave Y:0x108B and
0x1090 off silicon's (pkt_k1: 1, 1).  Kit 463's A frame, p all 0 / 1; X:0x149E + i <- 0x11 + i,
the words a run of words, then s1 .. s12, s15 <- Y:0x1083, 0x1084, 0x1086 .. 0x108D, 0x108F,
0x1090, 0x1091 (dld; 0x1080 / 0x1090 hold kit 461's plants 0xA08 / 0xA09 before).
  tab_<p>: a run of words (through 1a023830 23980000's store); all_<p>: through 0x212 (22029490 23b98000's A17 write
  sends x17's own dump stores astray: its rows read unwritten there).
Read 292 bytes.  Wipe first.

    python3 -I mk519.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402

BLOCK = [
    0x40021190, 0x602C868B, 0x1A0294D0, 0x23B80000, 0x5A0294F0, 0x60248603, 0x400210D0, 0x6024868B,
    0x1A0293F0, 0x23980000, 0x40021130, 0x6024860B, 0x1A0295B0, 0x23B80000, 0x40021070, 0x6024868B,
    0x1A029510, 0x23980000, 0x400211F0, 0x6024860B, 0x1A029450, 0x23B80000, 0x40021150, 0x6024868B,
    0x1A029530, 0x23980000, 0x40021170, 0x6024860B, 0x1A0293D0, 0x23B80000, 0x400211B0, 0x6024868B,
    0x1A029550, 0x23980000, 0x40021090, 0x6024860B, 0x1A029430, 0x23B80000, 0x400211D0, 0x6024868B,
    0x1A029410, 0x23980000, 0x40021230, 0x6024860B, 0x1A029590, 0x23B80000, 0x40021110, 0x6024868B,
    0x1A0294B0, 0x23980000, 0x400210F0, 0x6024860B, 0x1A029470, 0x23B80000, 0x40021030, 0x6024868B,
    0x1A023830, 0x23980000, 0x41221050, 0x6164800B, 0x22029490, 0x23B98000, 0x40021210, 0x6024868C,
    0x00000016, 0x90040000, 0xE0256D0D,
]
CELLS = [(1, 0x1083), (2, 0x1084), (3, 0x1086), (4, 0x1087), (5, 0x1088), (6, 0x1089), (7, 0x108A),
         (8, 0x108B), (9, 0x108C), (10, 0x108D), (11, 0x108F), (12, 0x1090), (15, 0x1091)]


def body(n):
    pre = mk459.plant([(0x149E + i, 0x11 + i) for i in range(0x13)])
    post = []
    for k, a in CELLS:
        post += K.asm("lde e2, #%#x" % a, "dld s0, A0, s%d, e2" % k)
    return pre + [K.NOP] + BLOCK[:n] + [K.NOP, K.NOP] + post + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        rows = [("%s_%d" % (name, p), n, p) for name, n in (("tab", 58), ("all", len(BLOCK))) for p in (0, 1)]
        for i, (name, n, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(body(n), False, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out519"))
