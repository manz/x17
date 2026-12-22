"""Five-hundred-and-thirty-ninth round: the bundles that feed AAC 0x13CC.

mk108: silicon's e1 is 1 after 0x13CC on the route, x17's is 0; kit 538 matches 0x13CC alone.  So
0x13C3 .. 0x13CA leave something else, or 0x13CC's Y load sees 0x13CA's store.  Kit 463's frames
(A / B, p 0 / 1) and dump:
  13c3, 13c7, 13ca: the word between frame and dump.
  cacc (0x13CA, 0x13CC), c9cc (0x13C9 .. 0x13CC), c3cc (0x13C3 .. 0x13CC): kit 538's placed
  layout, 0x13CC at its own q and the dump at 0x1AD.
Each _<f>_<p>.  Read 292 bytes.  Wipe first.

    python3 -I mk539.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk538  # noqa: E402

W13C3 = [0x00C00018, 0x20001000, 0x34000508, 0xA006B000]
W13C7 = [0x37600012, 0x3A080008]
W13C9 = [0xF2E0000B]
W13CA = [0x46C0002E, 0x7D051760]
LONE = [("13c3", W13C3), ("13c7", W13C7), ("13ca", W13CA)]
RUNS = [("cacc", W13CA), ("c9cc", W13C9 + W13CA), ("c3cc", W13C3 + W13C7 + W13C9 + W13CA)]


def placed(lead, shift, p):
    """`lead` then 0x13CC at its q, behind kit 463's frame; the dump at LAND."""
    w = mk463.kit([mk538.MARK], shift, p)
    i = w.index(mk538.MARK)
    halts = 0x200 * len(mk538.HALT)
    frame, dump = w[:i] + lead, w[i + 1:-halts] + mk538.HALT * 4
    start = mk538.WORD - len(frame)
    out = K.asm("jmp #0x1, #0x0, #%#x" % start) + [K.NOP] * 2
    out = mk538.pad(mk538.pad(out, mk538.LAND) + dump, start) + frame
    assert len(out) == mk538.WORD
    return out + mk538.W13CC + [K.NOP] * 2 + mk538.HALT * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for f in "AB":
        for p in (0, 1):
            rows += [("%s_%s_%d" % (n, f, p), mk463.kit(w, f == "B", p)) for n, w in LONE]
            rows += [("%s_%s_%d" % (n, f, p), placed(w, f == "B", p)) for n, w in RUNS]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out539"))
