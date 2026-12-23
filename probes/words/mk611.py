"""Six-hundred-and-eleventh round: the window header (a run of words) and 2c000019 00060c16 ..'s p6.

x17 drops the window sequence 00a75c02 20000110 .. reads; silicon has it in s1 and Y:[0x13C2].
  QQQQ_<b>    a word that reads the stream, seeds A, p 0, the stream all bytes b.
  QQQQ_S_P    the other words, seeds S, p all P.
  1112_S_P, 1112_<c><k>_<v>   2c000019 00060c16 .. alone, then with one R, A, e or s set to v (8 or 3), p 0.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk611.py [OUTDIR]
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

READERS = [
    (0x4005D6B600140000, [0x4005D6B6, 0x00140000, 0xE0370005]),
    (0x00A75C0220000110, [0x00A75C02, 0x20000110, 0x00000000, 0x03000000, 0x40021028, 0xE0020604]),
    (0x889DFC1728280501, [0x889DFC17, 0x28280501, 0x00200580]),
    (0x1F87, [0x10A6A416, 0x02504501, 0x60002000]),
    (0x1F8A, [0x40600034, 0x4A000010]),
]
OTHERS = [
    (0x1F66, [0x9CA5D6F5, 0x20A38C00]),
    (0x800001D7A8008800, [0x800001D7, 0xA8008800, 0x62001A0A]),
    (0x0400001900044400, [0x04000019, 0x00044400, 0x00000008, 0x27B00000]),
    (0x420292EFA4500000, [0x420292EF, 0xA4500000]),
    (0x422293140A200738, [0x42229314, 0x0A200738]),
    (0x0000001601000040, [0x00000016, 0x01000040, 0x20008A1C]),
    (0x9C029EF524258500, [0x9C029EF5, 0x24258500]),
    (0x150001C300280018, [0x150001C3, 0x00280018, 0x60000000, 0x18000000, 0x00000000, 0x8020A610]),
]
W2C00001900060C16 = [0x2C000019, 0x00060C16, 0x00022000, 0x21E40004]
FORMS = {"r": "rimm R%d, #%#x", "a": "lda A%d, #%#x", "e": "lde e%d, #%#x", "s": "ldi s%d, #%#x"}


def frame(words, shift, p, extra=()):
    head = C.seeds(shift) + (K.asm(*extra) if extra else [])
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + K.asm(*K.p_all(p)) + [K.NOP] + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def rows():
    out = [("%04x_%02x" % (q, b), frame(w, False, 0), bytes([b]) * 256) for q, w in READERS for b in (0, 0x55, 0xAA, 0xFF)]
    out += [("%04x_%s_%d" % (q, s, p), frame(w, s == "B", p), PAT) for q, w in OTHERS + [(0x2C00001900060C16, W2C00001900060C16)] for s in "AB" for p in (0, 1)]
    for c, form in FORMS.items():
        out += [("1112_%s%d_%d" % (c, k, v), frame(W2C00001900060C16, False, 0, (form % (k, v),)), PAT) for k in range(1, 16) for v in (8, 3)]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out611"))
