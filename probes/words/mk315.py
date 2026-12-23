"""Three-hundred-and-fifteenth round: 40800236 00046200 ..'s stream read with an s write.

With the three 1-bit reads in, x17 runs packet 0's reads as the stream lays them out and stops
at 40800236 00046200 ..: 40800236 00046200 e0250034, a getb head (h[30:25] = 0x20) with an s write in
h[24:21] (s4) and S2[28:13] set, both refused (783's admitted shape has neither).  The word
alone after the stream enable (kit 126), then the getb8 probe (A15 <- the next 8 bits).
Out: A15, s4, A1, e5 (slots 0 .. 3; A0 has no measured copy out).  Read 16 bytes.
  pat   stream 12 34 56 78 9A BC DE F0 repeated (A15 0x12: no bits taken, 0x23: 4, 0x34: 8)
  ff    stream FF repeated
  none  no word, stream pat

    python3 -I mk315.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT, PROBE  # noqa: E402

W4080023600046200 = [0x40800236, 0x00046200, 0xE0250034]


def kit(word):
    out = K.out_a(15, 0) + K.out_s(4, 1) + K.out_a(1, 2) + K.out_e(5, 3)
    return K.seeds() + ENABLE + word + [K.NOP] * 3 + PROBE + [K.NOP, K.NOP] + out


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("pat", kit(W4080023600046200), PAT), ("ff", kit(W4080023600046200), b"\xff" * 256), ("none", kit([]), PAT))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, stream) in enumerate(files, 1):
            K.write(out, name, words)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out315"))
