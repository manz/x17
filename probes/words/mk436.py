"""Four-hundred-and-thirty-sixth round: the predicate of 1ca00018 0013e306 ..'s jump.

Kit 435: 1ca00018 0013e306 .. (x18 1ca00018 0013e306 80000000 a006002b) runs 3282ad57 9802a076 .. twice with p all 1, once
with p all 0: a jump to q + w1[29:18] = q + 4, 3282ad57 9802a076 .. itself, after 3282ad57 9802a076 .. ran in its delay
slot (1562's field).  1562 / 1563's predicate field w1[30:27] reads 0 here.  1ca00018 0013e306 .. then 3282ad57 9802a076 ..,
census.py's _a frame, gen.py seeds A, p_k = bit B of k (mk412's pb):
  pb_B       B = 0..3: the jumping rows' bits name the predicate
Read 292 bytes.  Wipe first.

    python3 -I mk436.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk412  # noqa: E402
import mk434  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("pb_%d" % b, mk412.pb(mk434.D8 + mk434.DC, b)) for b in range(4)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out436"))
