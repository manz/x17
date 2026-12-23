"""Three-hundred-and-sixteenth round: cea294d4 0a400759, c0a294b4 42000043's form with other fields.

c0a294b4 42000043's c0a294b4 42000043 reads 1 stream bit (p4 <- !bit, s5 <- bit, 1480).  cea294d4 0a400759's
cea294d4 0a400759 differs in head[28:25] and every S1 field but the low5; x17 refuses it.
  r817_S_P   the word alone after the stream enable, stream S (00 or ff), p1 .. p15 all P first;
             out p1 .. p15, s5, A15, A7, s8 (slots 0 .. 18).  Read 76 bytes.
  q817       kit 312's frame (stream 12 34 56 78 .., the word, the getb8 probe).  A15: 0x12 no
             bits taken, 0x24 1, 0x48 2, 0x23 4, 0x34 8.  Read 4 bytes.

    python3 -I mk316.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk313 import kit as probe_kit  # noqa: E402

WCEA294D40A400759 = [0xCEA294D4, 0x0A400759]


def reader_kit(word, p):
    out = []
    for k in range(1, 16):
        out += K.out_p(k, k - 1)
    out += K.out_s(5, 15) + K.out_a(15, 16) + K.out_a(7, 17) + K.out_s(8, 18)
    return K.seeds() + K.asm(*K.p_all(p)) + ENABLE + word + [K.NOP] * 3 + out


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for sname, sbyte in (("00", b"\x00"), ("ff", b"\xff")):
        for p in (0, 1):
            files.append(("rcea294d40a400759_%s_%d" % (sname, p), reader_kit(WCEA294D40A400759, p), sbyte * 256, 76))
    files.append(("qcea294d40a400759", probe_kit(WCEA294D40A400759), PAT, 4))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, stream, n) in enumerate(files, 1):
            K.write(out, name, words)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out316"))
