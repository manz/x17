"""Four-hundred-and-thirteenth round: a run of words, the stretch before 00000018 46a40004 ...

ck38 put silicon's state at 2bad8cd2 30580000 off x17's in R2, e13, A10 and p6 / p7 / p8; kit 365 showed 00000002 0002a010 ..
stepping e8 (1565).  Three parts, census.py's _a frame:
  QQQQ_S_P   each word alone, gen.py (A) / shifted (B) seeds, p all P (kit 411's layout)
  seq_S_P    00000002 0002a010 .. .. 0xF13 run in order (80146470 40171012's branch left out), same seeds and p
  ld_QQQQ_R  kit 412's X / Y presets (e = A = 0x100k, R_k = R), p all 0
  pb_QQQQ_B  gen.py seeds, p_k = bit B of k (k = 1 .. 15)
Read 292 bytes.  Wipe first.

    python3 -I mk413.py [OUTDIR]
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
    (0x000000020002A010, [0x00000002, 0x0002A010, 0x0000E0A6, 0x1C000000, 0x0000480C, 0x70021800]),
    (0x000254D323000D00, [0x000254D3, 0x23000D00]),
    (0xF0F, [0x4C6E2087]),
    (0xF10, [0x00027553, 0x244C2500]),
    (0xF12, [0x402C4447]),
    (0xF13, [0x80153A4B]),
    (0x2BAD8CD230580000, [0x2BAD8CD2, 0x30580000]),
]
W = dict(WORDS)
SEQ = [w for q, ws in WORDS if q != 0x2BAD8CD230580000 for w in ws]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for name, words in [("%04x" % q, ws) for q, ws in WORDS] + [("seq", SEQ)]:
        for s in "AB":
            for p in (0, 1):
                rows.append(("%s_%s_%d" % (name, s, p), mk411.kit(words, s == "B", p)))
    for q in (0x000000020002A010, 0xF10, 0xF13, 0x2BAD8CD230580000):
        for r in (0, 0x100):
            rows.append(("ld_%04x_%x" % (q, r), mk412.ld(W[q], r)))
    for q in (0x000000020002A010, 0xF10, 0x2BAD8CD230580000):
        for b in range(4):
            rows.append(("pb_%04x_%d" % (q, b), mk412.pb(W[q], b)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out413"))
