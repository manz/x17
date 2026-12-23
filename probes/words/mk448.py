"""Four-hundred-and-forty-eighth round: the predicate of 00000003 0bb80000 ..'s jump.

ck53: silicon never reaches 0c004008 from 00000003 0bb80000 .. (x03 00000003 0bb80000 1f806000 08000001
000ec000 0020ff00), x17 jumps there; kit 445 had it jump from p all 1 and fall through from p all
0, and silicon's p2 is 0 at 08167808 where it was 1 at 017519c0 00000088 ...  00000003 0bb80000 .. alone, census.py's _a
frame, gen.py seeds A, p_k = bit B of k (mk412's pb), and the complement:
  pb_B / pn_B   B = 0..3
Read 292 bytes.  Wipe first.

    python3 -I mk448.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk412  # noqa: E402

EF = [0x00000003, 0x0BB80000, 0x1F806000, 0x08000001, 0x000EC000, 0x0020FF00]


def pn(b):
    pl = ["x18.pclr p%d" % k if (k >> b) & 1 else "x18.pset p%d" % k for k in range(1, 16)]
    return mk412.frame(C.seeds(False) + K.asm(*pl), EF)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("pb_%d" % b, mk412.pb(EF, b)) for b in range(4)] + [("pn_%d" % b, pn(b)) for b in range(4)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out448"))
