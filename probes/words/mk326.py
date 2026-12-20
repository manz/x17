"""Three-hundred-and-twenty-sixth round: which of AAC 0xCB0 .. 0xCC6 jumps to 0xEA6.

Silicon, packet 0, each channel: 0xCAC reached, 0xCCA not, 0xEA6 next.  x17 runs 0xCAC .. 0xCC9
straight on.  Each file runs one word at q 0x400, p1 .. p15 all P first, and puts a marker in
slot 0 wherever it lands: 1 fall-through (after two delay nops), 2 at 0x400 + (0xEA6 - q) (the
relative jump), 3 at 0xEA6 (bare absolute), 4 at 0xDA6 (absolute from base 0x100).
  w_Q_P     word Q, p all P (0 or 1).
Read 4 bytes.

    python3 -I mk326.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {
    0xCB0: [0x9C04E955, 0x2200298B],
    0xCB3: [0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001],
    0xCB8: [0x000001C0, 0x000003B8, 0x01804100, 0xE0500000, 0x27200040, 0x06000008, 0x00000000],
    0xCBF: [0x000001D9, 0x02014000, 0x800C8101, 0x81F10006],
    0xCC3: [0x00200016, 0x42046001, 0x40000080],
    0xCC6: [0xC6000018, 0x00010011, 0x11000048, 0x60000001],
}
AT = 0x400


def marker(k):
    return K.asm("ldi s9, #%d" % k) + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def place(w, q, words):
    assert len(w) <= q, hex(q)
    return w + [K.NOP] * (q - len(w)) + words


def kit(q, p):
    w = K.seeds() + K.asm(*K.p_all(p)) + [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w = place(w, AT, WORDS[q] + [K.NOP] * 6 + marker(1))
    w = place(w, AT + 0xEA6 - q, marker(2))
    w = place(w, 0xDA6, marker(4))
    return place(w, 0xEA6, marker(3))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q in WORDS:
            for p in (0, 1):
                i += 1
                name = "w_%x_%d" % (q, p)
                K.write(out, name, kit(q, p))
                f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out326"))
