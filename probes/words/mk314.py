"""Three-hundred-and-fourteenth round: where 0x7DE's and 0x823's stream bit lands, and the third reader.

Kit 313: 0x7DE (c0a294b4 42000043) and 0x823 (01764c02 00000118 00002000 01800000 00001028
e0020000) each read 1 stream bit; the third 1-bit reader is on silicon's route after 0x18C9's
jump: 0x18E3, 0x8F9 .. 0x92D.
  rKKK_S_P   the word at q 0xKKK alone after the stream enable, stream S (00 or ff: the bit
             0 or 1), p1 .. p15 all P (0 clear, 1 set) first; out p1 .. p15, s5, A15
             (slots 0 .. 16).  Read 68 bytes.
  qXXX       kit 312's frame (stream 12 34 56 78 .., the word, the getb8 probe; p all clear
             but p3).  A15: 0x12 none, 0x24 1 bit.  Read 4 bytes.  0x18E3 jumps, so its file
             times out whether it reads or not.

    python3 -I mk314.py [OUTDIR]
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

READERS = {
    0x7DE: [0xC0A294B4, 0x42000043],
    0x823: [0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000],
}
ROUTE = {
    0x18E3: [0x80000010, 0x30F87C05],
    0x8F9: [0x4400040D],
    0x8FA: [0x45E001EB],
    0x909: [0xD005D8E6],
    0x90A: [0x00000003, 0x09380020, 0x10000000, 0x20000000, 0x00000000, 0x0020C010],
    0x910: [0x6005D926],
    0x911: [0x40003109],
    0x912: [0x64E5DA6F, 0x20000202],
    0x914: [0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004],
    0x91B: [0x00000017, 0x77018000, 0xA0000042],
    0x91E: [0x81248EAC],
    0x92D: [0x0000000F, 0xA0202828],
}


def reader_kit(word, p):
    out = []
    for k in range(1, 16):
        out += K.out_p(k, k - 1)
    out += K.out_s(5, 15) + K.out_a(15, 16)
    return K.seeds() + K.asm(*K.p_all(p)) + ENABLE + word + [K.NOP] * 3 + out


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for q, w in sorted(READERS.items()):
        for sname, sbyte in (("00", b"\x00"), ("ff", b"\xff")):
            for p in (0, 1):
                files.append(("r%x_%s_%d" % (q, sname, p), reader_kit(w, p), sbyte * 256, 68))
    for q, w in sorted(ROUTE.items()):
        files.append(("q%x" % q, probe_kit(w), PAT, 4))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, stream, n) in enumerate(files, 1):
            K.write(out, name, words)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out314"))
