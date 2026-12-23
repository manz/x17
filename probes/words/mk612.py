"""Six-hundred-and-twelfth round: the window code's flags, a run of words.

On a long-start window (A1 = 6) x17 jumps at 00000003 0bb80000 .. and picks a short transform; silicon does not.
  seq_<k>_<n>     A1 = k, the image's words from 0x1C23, the first n of the logic words after the
                  four tests (n 0 .. 5: 1C2C, 1C34, 1C3C, 1C43, 1C52's p2).
  <w>_c<k>, <w>_s<k>   word w alone, only p<k> clear, only p<k> set (k 0: none).
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk612.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

TESTS = [0x07C00012, 0x24080000, 0x07C00012, 0x28080018, 0x07C00012, 0x22080030, 0x07C00012, 0x26080008]
LOGIC = [
    ("9c05d4552be39990", [0x9C05D455, 0x2BE39990]),
    ("9c05d4b529e3a190", [0x9C05D4B5, 0x29E3A190]),
    ("017469c000000008", [0x017469C0, 0x00000008, 0x288140C0, 0x00000220, 0x5011E020, 0x06800030, 0x0000F004]),
    ("017519c000000088", [0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004]),
    ("9c60001800001007", [0x9C600018, 0x00001007, 0x40004000, 0xC6008001]),
]


def frame(words, p, extra=()):
    head = C.seeds(False) + (K.asm(*extra) if extra else [])
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + p + [K.NOP] + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def flags(k, on):
    base = K.asm(*K.p_all(0 if on else 1, skip=(k,) if k else ()))
    return base + (K.asm(*["x18.pset p%d" % k]) if on and k else K.asm(*K.p_all(0, skip=[i for i in range(1, 16) if i != k])) if k else [])


def rows():
    out = []
    for k in range(8):
        for n in range(6):
            words = TESTS + [K.NOP] * 2 + [w for _, ws in LOGIC[:n] for w in ws + [K.NOP]]
            out.append(("seq_%d_%d" % (k, n), frame(words, K.asm(*K.p_all(0)), ("lda A1, #%#x" % k,))))
    for name, w in LOGIC:
        for k in range(7):
            out += [("%s_c%d" % (name, k), frame(w, flags(k, False))), ("%s_s%d" % (name, k), frame(w, flags(k, True)))]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out612"))
