"""Four-hundred-and-thirty-fifth round: AAC 0x10D8 runs the next word twice?

Kit 434: from the route's registers 0x10D8 then 0x10DC steps e4 and A12 twice (each alone
once), silicon's count at 0x10DF (ck46).  Kit 433's 0x10D8 rows had nops after it, which hide a
repeat.  Here 0x10D8 then 0x10DC (e4 -= 1, A12 += 1, s3 <- X:[old A12]), census.py's _a frame,
gen.py (A) and shifted (B) seeds, p all 0 (0) and 1 (1); the A12 / e4 deltas count 0x10DC's runs:
  rep_S_P
  ctl_S_P    a nop in 0x10D8's place
Read 292 bytes.  Wipe first.

    python3 -I mk435.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk411  # noqa: E402
import mk434  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for name, lead in (("rep", mk434.D8), ("ctl", [K.NOP])):
        rows += [("%s_%s_%d" % (name, s, p), mk411.kit(lead + mk434.DC, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out435"))
