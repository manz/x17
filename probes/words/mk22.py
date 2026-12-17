"""Twenty-second round: a p10 setter x17 misses, a repeat behind a bcc, and an x16 jump.

w309_sJ  ad0101d7 180020a5 c2010040: on silicon it sets p10 (0 -> 1) where x17 changes nothing.
         mk11's regs files with p all 0 (312 bytes): which p, and what else.
loop_*   the words a decoder runs from q 0x309 to 0x31A: 0x309 above, 4a810325, 490101c5,
         bcc p10 #0x1FD (ca0101d0 000501fd), c54090d9 40000003 20de0000 c0178000, stx A4, s1
         (4031200a), c4032b0e 00248035, b86331b6 0075d905 120000b8, 1c60000e; then Y:0x700 =
         0x600D and a halt.  On silicon this filled X:[A4 + 1..] with 127 cells once p10 was set
         (0x1FD >> 2 = 0x7F).  State before: s1 = 0, s2 = 0x18, A4 = 0xC80, A15 = 0x1344,
         e2 = 0xFFFF, R1 = 0x11C0, R4 = 1, R6 = 4, X:0xC80..0xD3F = 0.
         Read Y:0x700 (4 bytes) and X:0xC80..0xD3F: host 0x22033200, 0x300 bytes.
  loop_nat    from 0x309, as is
  loop_p1     from 0x30C with p10 set
  loop_p0     from 0x30C with p10 clear
  loop_1f9    loop_p1 with the bcc's S[8:0] = 0x1F9
  loop_0fd    loop_p1 with S[8:0] = 0x0FD
w10e_fP  00008496 0b000006 00003c00: an x16 jump x17 takes unconditionally (+0x1E); on silicon a
         decoder did not take it.  mk.py's flow files (448 bytes), p all P.

    python3 -I mk22.py [OUTDIR]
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
MK = M11.MK

W309 = [0xAD0101D7, 0x180020A5, 0xC2010040]
W10E = [0x00008496, 0x0B000006, 0x00003C00]
TAIL = [[0x4A810325], [0x490101C5], None, [0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], [0x4031200A],
        [0xC4032B0E, 0x00248035], [0xB86331B6, 0x0075D905, 0x120000B8], [0x1C60000E]]


def bcc(s80):
    return [0xCA0101D0, (0x000501FD & ~0x1FF) | s80]


def loop(start_309, p10, s80=0x1FD):
    w = K.seeds() + K.asm("ldi s9, #0")
    w += K.asm(*["lda A20, #%#x" % a for a in (0xC80,)])
    for a in range(0xC80, 0xD40):
        w += K.asm("lda A20, #%#x" % a, "stx A20, s9")
    w += K.asm("ldi s1, #0", "ldi s2, #0x18", "lda A4, #0xc80", "lda A15, #0x1344", "lde e2, #0xffff",
               "rimm R1, #0x11c0", "rimm R4, #1", "rimm R6, #4")
    w += K.asm("x18.pset p10" if p10 else "x18.pclr p10") + [K.NOP, K.NOP]
    if start_309:
        w += W309
    for b in TAIL:
        w += bcc(s80) if b is None else b
    w += [K.NOP, K.NOP] + K.asm("ldi s9, #0x600d") + K.store(9, K.YOUT) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("loop_nat", loop(True, False)), ("loop_p1", loop(False, True)), ("loop_p0", loop(False, False)),
             ("loop_1f9", loop(False, True, 0x1F9)), ("loop_0fd", loop(False, True, 0x0FD))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j in (0, 1):
            i += 1
            K.write(out, "w309_s%d" % j, M11.regs(W309, j, 0, i))
            f.write("%d w309_s%d one 312\n" % (i, j))
        for name, data in files:
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 4 plus X 0x22033200 0x300\n" % (i, name))
        for p in (0, 1):
            i += 1
            with open(os.path.join(out, "w10e_f%d.bin" % p), "wb") as g:
                g.write(MK.flow("w10e", W10E, p))
            f.write("%d w10e_f%d one 448\n" % (i, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out22"))
