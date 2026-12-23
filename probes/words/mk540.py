"""Five-hundred-and-fortieth round: the e1 that a run of words leave.

Kit 463's dump starts at e2, so kits 538 / 539 match without showing e1; mk108 has e1 = 1 after
0x13CC on silicon (x17 0).  Y:[5] is the output ring's ready flag and X:0x14A4 its next slot, so
000001c0 b7840008 ..'s e1 may be s6 or s7, not a Y load.  Kits 538 / 539's rows with kit 476's s9 <- e1 copy
just before the dump (s9 = e1):
  13c3, 13c7, 13ca, 1380, 1386: the word alone.
  13cc, cacc, c3cc: 0x13CC at its own q, the copy and the dump at 44029ee6.
Each _<f>_<p>.  Read 292 bytes.  Wipe first.

    python3 -I mk540.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk537  # noqa: E402
import mk538  # noqa: E402
import mk539  # noqa: E402

LONE = mk539.LONE + [("dc33303120240305", mk538.WDC33303120240305), ("0004023040177000", mk537.W0004023040177000)]
RUNS = [("000001c0b7840008", [])] + [r for r in mk539.RUNS if r[0] != "c9cc"]


def placed(lead, shift, p):
    """mk539.placed with the e1 copy in front of the dump at LAND."""
    w = mk463.kit([mk538.MARK], shift, p)
    i = w.index(mk538.MARK)
    halts = 0x200 * len(mk538.HALT)
    frame, dump = w[:i] + lead, mk476.E1S9 + w[i + 1:-halts] + mk538.HALT * 4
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
            rows += [("%s_%s_%d" % (n, f, p), placed(w, f == "B", p)) for n, w in RUNS]
            rows += [("%s_%s_%d" % (n, f, p), mk463.kit(w + [K.NOP] + mk476.E1S9, f == "B", p)) for n, w in LONE]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out540"))
