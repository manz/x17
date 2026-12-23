"""Four-hundred-and-fortieth round: the predicate of 609e4004 0044053a ..'s jump.

ck48: silicon never reaches 40003089 .. 9c000016 00000800 .. on the route but does reach 4405db46; kit 437 had
609e4004 0044053a .. (x04 609e4004 0044053a 60180000 20000000 00000000 03040000) jump from p all 0 and fall
through from p all 1.  940's jump field {w2[0], w1[31:18]} reads q + 0x11 (0x1100) here.
609e4004 0044053a .. alone, census.py's _a frame, gen.py seeds A, p_k = bit B of k (mk412's pb), and the
complement (p_k = NOT bit B):
  pb_B / pn_B   B = 0..3
Read 292 bytes.  Wipe first.

    python3 -I mk440.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk412  # noqa: E402

EF = [0x609E4004, 0x0044053A, 0x60180000, 0x20000000, 0x00000000, 0x03040000]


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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out440"))
