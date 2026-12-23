"""Tenth round.

mk9's w20c (22029490 23b98000) started, never reached its dump and completed with +0xA98 bit 2:
it stops the run like a halt.  Its store is read by the host instead: e1 = 0x720, inside the
read window (slot 16's lo halfword is Y:0x720), Y:0x720 = 0x5A5A beforehand.
  w20c_SS   the word with S[16:15] = SS (11 as measured, 10, 01, 00 = the measured store form)
mk9's w735 (jmp mode 15 on p1, imm 6) and its mode-12 control hung taken, ~18 bundles past the
landing: jmp modes 12/15 arm the halt deadline (307-314) and the sled never halted.  Here the
landing is followed at once by a store of s14 to Y:0x700 and a halt.  The bundle's two delay
slots and the bundles up to q + 5 each add 1 to s14 (s13 = 1, s14 = 0):
  taken to q + 6: s14 = 2;  not taken: s14 = 5.
  w735_p0, w735_p1, w735m12_p0
All read 312 bytes; one arm.

    python3 -I mk10.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk9", os.path.join(HERE, "mk9.py"))
M9 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M9)
MK, SW, FL = M9.MK, M9.SW, M9.FL

YW = 0x720


def w20c(ss, index):
    w = list(M9.W20C)
    w[1] = (w[1] & ~(3 << 15)) | ss << 15
    pre = K.asm("ldi s9, #0x5a5a") + K.store(9, YW) + [K.NOP] + K.asm("lde e1, #%#x" % YW, "ldi s9, #0x923")
    body = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + K.seeds() + pre + K.asm(*K.p_all(1))
    return body + [K.NOP, K.NOP] + w + [K.NOP, K.NOP] + SW.mark(SW.MARK, 0x600D)


def jmp(word, p, index):
    w = SW.mark(SW.INDEX, index) + K.seeds() + K.asm(*K.p_all(0)) + (K.asm("x18.pset p1") if p else [])
    w += K.asm("ldi s13, #1", "ldi s14, #0") + [K.NOP, K.NOP] + word
    w += K.asm(*["alu s14, s14, s13, #14"] * 5)
    return w + K.store(14, K.YOUT)


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for ss in (3, 2, 1, 0):
            i += 1
            K.write(out, "w20c_%d%d" % (ss >> 1, ss & 1), w20c(ss, i))
            f.write("%d w20c_%d%d one 312\n" % (i, ss >> 1, ss & 1))
        for name, word, p in (("w45e000cb_p0", M9.W45E000CB, 0), ("w45e000cb_p1", M9.W45E000CB, 1), ("w735m12_p0", M9.W735_M12, 0)):
            i += 1
            K.write(out, name, jmp(word, p, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out10"))
