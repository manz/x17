"""Three-hundred-and-twentieth round: what 00000000 00000000 .. does to p1.

100031c1 4e54058a ..'s jump (taken on p1 in x17's decode) is not taken in packets 0 .. 2 on silicon and
taken in packet 3.  Through packets 0 .. 2 silicon has p1 = 0 before 100031c1 4e54058a .., as x17.  x17's last
p1 writer there is 00000000 00000000 .., 00000000 00000000 00004000 00000005 00000020 80000010 00000000, run
generically as p1 <- 0; before it 0x1F8A 40600034 4a000010 writes p1 <- NOT its stream bit
(1389).
  w_P        00000000 00000000 .. alone, p1 .. p15 all P (0 or 1) first.
  b_S_P      0x1F8A then 00000000 00000000 .. after the stream enable, stream S (00 or ff), p all P first.
Out p1 .. p15 (slots 0 .. 14).  Read 60 bytes.

    python3 -I mk320.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402

W000000000000000000004000 = [0x00000000, 0x00000000, 0x00004000, 0x00000005, 0x00000020, 0x80000010, 0x00000000]
W1F8A = [0x40600034, 0x4A000010]


def kit(p, stream_word):
    w = K.seeds() + K.asm(*K.p_all(p))
    if stream_word:
        w += ENABLE + W1F8A + [K.NOP] * 3
    w += W000000000000000000004000 + [K.NOP] * 3
    for k in range(1, 16):
        w += K.out_p(k, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w_%d" % p, kit(p, False), None) for p in (0, 1)]
    for sname, sbyte in (("00", b"\x00"), ("ff", b"\xff")):
        for p in (0, 1):
            files.append(("b_%s_%d" % (sname, p), kit(p, True), sbyte * 256))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, stream) in enumerate(files, 1):
            K.write(out, name, words)
            if stream is not None:
                with open(os.path.join(out, name + ".stream"), "wb") as s:
                    s.write(stream)
            f.write("%d %s one 60\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out320"))
