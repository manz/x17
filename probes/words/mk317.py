"""Three-hundred-and-seventeenth round: which 6 of 889dfc17 28280501 ..'s 10 stream bits land in s2.

1355: 10a6a416 02504501 60002000 consumes 10 bits and leaves s2 = 0x3F from an FF stream;
which 6 is OPEN (x17 takes the first 6).  Streams that tell first, last and middle apart:
  s0c40   0000 1100 01..   first 6 = 0x03, last 6 = 0x31, low 6 of the 10 = 0x31
  sf000   1111 0000 00..   first 6 = 0x3C, last 6 = 0x00
  s03c0   0000 0011 11..   first 6 = 0x00, last 6 = 0x0F
  sff     FF               0x3F either way (1355's control)
Each: the word alone after the stream enable; out s2, e2, A2, s3, A15 (slots 0 .. 4).
Read 20 bytes.  The stream after the 2 lead bytes is 00.

    python3 -I mk317.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402

W1F87 = [0x10A6A416, 0x02504501, 0x60002000]
STREAMS = (("s0c40", b"\x0c\x40"), ("sf000", b"\xf0\x00"), ("s03c0", b"\x03\xc0"), ("sff", b"\xff\xff"))


def kit():
    out = K.out_s(2, 0) + K.out_e(2, 1) + K.out_a(2, 2) + K.out_s(3, 3) + K.out_a(15, 4)
    return K.seeds() + ENABLE + W1F87 + [K.NOP] * 3 + out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, lead) in enumerate(STREAMS, 1):
            K.write(out, name, kit())
            fill = b"\xff" if lead == b"\xff\xff" else b"\x00"
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(lead + fill * 254)
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out317"))
