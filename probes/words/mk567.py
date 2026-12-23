"""Five-hundred-and-sixty-seventh round: which registers 00000002 00000110 .. sums into A5.

Kit 565: A5 <- A<j> + A<k> - R6 in both frames, with j + k = 12: the frames cannot tell the pairs
apart.  mk126's stream-on, then kit 463's frame and dump:
  A<k>: A<k> zero before 00000002 00000110 ..;  R6: R6 zero;  n: nothing zero.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk567.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk544 import ZERO  # noqa: E402
from mk565 import WORDS  # noqa: E402


def rows():
    word = dict(WORDS)["000000020000011000c00000"]
    zeros = [("n", [])] + [("A%d" % k, [ZERO["A"] % k]) for k in range(1, 12)] + [("R6", [ZERO["R"] % 6])]
    return [(n, ENABLE + mk463.kit((K.asm(*z) if z else []) + [K.NOP] * 2 + word, False, 0)) for n, z in zeros]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out567"))
