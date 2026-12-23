"""Five-hundred-and-thirty-ninth round: the bundles that feed 000001c0 b7840008 ...

mk108: silicon's e1 is 1 after 0x13CC on the route, x17's is 0; kit 538 matches 0x13CC alone.  So
00c00018 20001000 .. to 46c0002e 7d051760 leave something else, or 000001c0 b7840008 ..'s Y load sees 46c0002e 7d051760's store.  Kit 463's frames
(A / B, p 0 / 1) and dump:
  13c3, 13c7, 13ca: the word between frame and dump.
  cacc (0x13CA, 0x13CC), c9cc (0x13C9 .. 0x13CC), c3cc (00c00018 20001000 .. .. 0x13CC): kit 538's placed
  layout, 0x13CC at its own q and the dump at 44029ee6.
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

W00C0001820001000 = [0x00C00018, 0x20001000, 0x34000508, 0xA006B000]
W376000123A080008 = [0x37600012, 0x3A080008]
WF2E0000B = [0xF2E0000B]
W46C0002E7D051760 = [0x46C0002E, 0x7D051760]
LONE = [("00c0001820001000", W00C0001820001000), ("376000123a080008", W376000123A080008), ("46c0002e7d051760", W46C0002E7D051760)]
RUNS = [("cacc", W46C0002E7D051760), ("c9cc", WF2E0000B + W46C0002E7D051760), ("c3cc", W00C0001820001000 + W376000123A080008 + WF2E0000B + W46C0002E7D051760)]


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
    return out + mk538.W000001C0B7840008 + [K.NOP] * 2 + mk538.HALT * 0x40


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
