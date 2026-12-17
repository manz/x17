"""Twenty-sixth round: an ld0e's A write, a call's slot writes, and an MP3 x16.

w303_sJ   8602688e 90350307 (ld0e s0, #0x1344, #3): does it load A15?  On silicon a decoder's loop
          kept walking A15 down through passes that ran this word.  mk11's regs files.
w3d6_sJ   00a55000 7dbc0000 00000000 c1000004 00200020 07200008 00006002: x00 control 4, a call
          to base + w1[31:18] = 0x1F6F (pass 1: base 0).  x17 also writes s6 and R6 from its slots
          (0x2EBF in a decoder, where silicon kept s6 = 4).  The word at W, two nops, Y:0x704 =
          0xFA11 on a fall-through; the sweep dump at q 0x1F6F.  s6 = 0x66, R6 = 0x6006 before.
w29a_sJ   0002f1b6 40140000 e0376101 (an x16 an MP3 decoder stops on): mk11's regs files.
All 312 bytes, one arm.

    python3 -I mk26.py [OUTDIR]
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
SW, FL = M11.SW, M11.FL

W303 = [0x8602688E, 0x90350307]
W3D6 = [0x00A55000, 0x7DBC0000, 0x00000000, 0xC1000004, 0x00200020, 0x07200008, 0x00006002]
W29A = [0x0002F1B6, 0x40140000, 0xE0376101]
TARGET = 0x1F6F


def call_file(j, index):
    q = {}
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
    w += K.asm("ldi s6, #0x66", "rimm R6, #0x6006") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    w += W3D6 + [K.NOP, K.NOP] + K.asm("ldi s9, #0xfa11") + K.store(9, 0x704) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    assert len(w) < TARGET
    q.update(enumerate(w))
    q.update((TARGET + i, x) for i, x in enumerate(list(FL.dump()) + K.asm("x17.halt") + [K.NOP, K.NOP]))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j in (0, 1):
            i += 1
            K.write(out, "w303_s%d" % j, M11.regs(W303, j, 0, i))
            f.write("%d w303_s%d one 312\n" % (i, j))
        for j in (0, 1):
            i += 1
            with open(os.path.join(out, "w3d6_s%d.bin" % j), "wb") as g:
                g.write(call_file(j, i))
            f.write("%d w3d6_s%d one 312\n" % (i, j))
        for j in (0, 1):
            i += 1
            K.write(out, "w29a_s%d" % j, M11.regs(W29A, j, 0, i))
            f.write("%d w29a_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out26"))
