"""Twenty-seventh round: where a decoder loop's back-branch lands, and two MP3 words.

loop_*   A decoder loop: 8602688e 90350307 (ld0e: A15 <- 0x1344, mk26), c8200019 08028002
         80003000 61558554, ad0101d7 180020a5 c2010040 (e1 countdown into p10, 1263), 4a810325,
         490101c5, bcc p10 #0x1FD (ca0101d0 000501fd), c54090d9 40000003 20de0000 c0178000 (stores
         X:[A15] <- s2 and steps A15 down), stx A4, s1 (4031200a).  On silicon the stores walked
         down through X while x17, which sends the bcc back to the ld0e, stores at X:0x1344 each
         pass.  Here e1 = 3 (three passes), s2 = 0x55, A4 = 0x1380, X:0x133C..0x1344 = 0 before; then
         slots 0..8 = X:0x133C..0x1344 and slot 9 = A15.  Read 40 bytes.
  loop3      the words as above
  loop3_nold the ld0e replaced by nops with A15 = 0x1344 set once before (the control)
w11c_sJ  16604014 72182cb0: a pc14 head writing s3 <- #0x200 with a class-011 second whose p
         destination is p11 (group 11, code 12).  mk11's regs files.
w11e_sJ  6de001cb: a decoder's s9 took e15's value here.  mk11's regs files.

    python3 -I mk27.py [OUTDIR]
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

LD0E = [0x8602688E, 0x90350307]
LOOP = [[0xC8200019, 0x08028002, 0x80003000, 0x61558554], [0xAD0101D7, 0x180020A5, 0xC2010040], [0x4A810325],
        [0x490101C5], [0xCA0101D0, 0x000501FD], [0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], [0x4031200A]]
W11C = [0x16604014, 0x72182CB0]
W11E = [0x6DE001CB]


def loop(nold):
    w = K.seeds() + K.asm("ldi s9, #0")
    for a in range(0x133C, 0x1345):
        w += K.asm("lda A20, #%#x" % a, "stx A20, s9")
    w += K.asm("ldi s2, #0x55", "ldi s1, #0", "lda A4, #0x1380", "lde e1, #3", "lda A15, #0x1344")
    w += K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    w += [K.NOP, K.NOP] if nold else LD0E
    for b in LOOP:
        w += b
    w += [K.NOP, K.NOP]
    for k, a in enumerate(range(0x133C, 0x1345)):
        w += K.asm("lda A20, #%#x" % a, "x03.tap0 s9, #20, s0, s0, s0") + [K.NOP] + K.store(9, K.YOUT + 2 * k) + [K.NOP]
    w += K.out_a(15, 9)
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, nold in (("loop3", False), ("loop3_nold", True)):
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(loop(nold))
            f.write("%d %s one 40\n" % (i, name))
        for name, word in (("w11c", W11C), ("w11e", W11E)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), M11.regs(word, j, 0, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out27"))
