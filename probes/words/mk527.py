"""Five-hundred-and-twenty-seventh round: where 43e00019 08010000 ..'s s15 comes from.

ck127: silicon's s15 is 2 going into 9c05d455 2be39990 with X:0x148B = 0, where x17's 43e00019 08010000 .. (43e00019
08010000 00001b24 68580000) loads s15 <- X:[A1 = 0x148B]; A11 is the route's only 2.  Kit 463's
frames (A / B, p 0 / 1), the word alone, kit 463's dump.
Read 292 bytes.  Wipe first.

    python3 -I mk527.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

W43E0001908010000 = [0x43E00019, 0x08010000, 0x00001B24, 0x68580000]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("43e0001908010000_%s_%d" % (f, p), f == "B", p) for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(W43E0001908010000, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out527"))
