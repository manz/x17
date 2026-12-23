"""Two-hundred-and-eightieth round: 0007f800 36400000 ..'s R3 write.

86000019 00061214 .. writes e4 <- R3 + 0x13C8 (1406); silicon's pass 2 has e4 0x13C9 there, x17 0x13C8 every pass.
x17's last R3 writer before 86000019 00061214 .. is 0007f800 36400000 .. (generic: R3 <- 0, A1 <- 0xFF).  Kit 216's
frame.  Read 276 bytes.
  a06_prog a06_p0 a06_p1    p prog / all clear / all set
  a06_r1                    p prog, R3 1 (the pass-2 value 0x9C0 would load?)

    python3 -I mk280.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

W0007F80036400000 = [0x0007F800, 0x36400000, 0x00000000, 0x60100003, 0x90200020, 0x06200008, 0x00000000]


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("0007f80036400000_prog", frame(W0007F80036400000)), ("0007f80036400000_p0", frame(W0007F80036400000, ps=())), ("0007f80036400000_p1", frame(W0007F80036400000, ps=ALL_P)),
             ("0007f80036400000_r1", frame(W0007F80036400000, over=("rimm R3, #1",))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out280"))
