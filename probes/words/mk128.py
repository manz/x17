"""Hundred-and-twenty-eighth round: where do three stream reads x17 misses put their bits?

In a longer program three words moved the stream cursor on silicon that x17 does not:
  w87   10a6a416 02504501 60002000   10 bits (x17: e2 <- #h[20:5] only)
  w8a   40600034 4a000010            1 bit   (x17: yagu, p1 <- 1)
  w4ed  40000016 00940004 e0100010   2 bits  (getb shape, h[31] = 0: A<2k> = A8?)
Each runs here in mk11's full-register frame (seeds 0, p all 0) after mk75's stream enable, with
the stream all FF, so the register that takes the bits shows 0x3FF / 1 / 3.  312 bytes as mk11.

    python3 -I mk128.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL, MK = M11.SW, M11.FL, M11.MK
ENABLE = K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]
WORDS = {"w87": [0x10A6A416, 0x02504501, 0x60002000], "w8a": [0x40600034, 0x4A000010],
         "w4ed": [0x40000016, 0x00940004, 0xE0100010]}


def regs(word, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + ENABLE + list(FL.seed_set(0)) + M11.prep(0)
    w += K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())
    return w + MK.readback() + K.asm("x03.tap0 s9, #13, s0, s0, s0") + [K.NOP] + K.out_s(9, 77)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(WORDS.items(), 1):
            K.write(out, name, regs(word, i))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xff" * 256)
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out128"))
