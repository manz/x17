"""Four-hundred-and-fourteenth round: a run of words chained, and 00000017 00028039 .. alone.

ck39 put silicon's Y:[0x129C] at 0xE0 as x17 has it, yet silicon's e2 at 42ed6047 is 0x400
(Y:[0x12A2]).  Each word matched alone; this runs them in order (p all 0, so 00000018 46a40004 .. does not jump)
and tries 00000017 00028039 .., the word between 408002ca and 42ed6047.  census.py's _a frame:
  ch_N_S_P   the first N words of 2bad8cd2 30580000, 00000018 46a40004 .., 10000019 082c0010 .., 408002ca in order, seeds S, p all P
             (N = 2 .. 4; with P = 1 00000018 46a40004 .. jumps out of the frame, read as a jump)
  10c1_S_P   00000017 00028039 .. alone, kit 411's layout
  ld_10c1_R  00000017 00028039 .. with kit 412's presets
Read 292 bytes.  Wipe first.

    python3 -I mk414.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402
import mk412  # noqa: E402

CHAIN = [
    [0x2BAD8CD2, 0x30580000],
    [0x00000018, 0x46A40004, 0x17000A0C, 0xA4001004],
    [0x10000019, 0x082C0010, 0x00000200, 0x64240000],
    [0x408002CA],
]
W0000001700028039 = [0x00000017, 0x00028039, 0x61915008]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for n in (2, 3, 4):
        words = [w for ws in CHAIN[:n] for w in ws]
        for s in "AB":
            for p in (0, 1):
                rows.append(("ch_%d_%s_%d" % (n, s, p), mk411.kit(words, s == "B", p)))
    for s in "AB":
        for p in (0, 1):
            rows.append(("10c1_%s_%d" % (s, p), mk411.kit(W0000001700028039, s == "B", p)))
    for r in (0, 0x100):
        rows.append(("ld_10c1_%x" % r, mk412.ld(W0000001700028039, r)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out414"))
