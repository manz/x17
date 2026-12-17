"""Forty-second round: is an x16 call predicated?

80025036 01300000 80000000 is the x16 call shape (923/924: S1[23:21] = 001, S2[31] = 1) to base +
S2[21:9] = base + 0.  In an MP3 decoder x17 takes it (to the arm's entry) and silicon runs on.
923's measured call 80029d76 01200000 803c9400 has the same S1[27:24] = 1, the field the x16
jump's predicate comes from (1279), so p1 may gate it; this word also sets S1[20].
A pass-1 arm has base 0, so the call lands at q 0: q 0 holds `jmp mode 19 on p5` to a block that
stores Y:0x700 = 0xCA11 and halts, then a jump to the main code; main sets p5, runs the word, its
two delay nops, then 0x40 one-syllable `alu s10, s10, s13, #14` and Y:0x700 = s10, halt.
  0xCA11: the call was taken.  0x40: it fell through.
  w222_p1 / w222_p0      p1 set / clear (other p clear but p5)
  w4cd_p1                923's word with p1 set, the control (expect 0xCA11)
Read 4 bytes.

    python3 -I mk42.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W222 = [0x80025036, 0x01300000, 0x80000000]
W4CD = [0x80029D76, 0x01200000, 0x803C9400]
MAIN, CALLED = 0x40, 0x20


def jmp19_p5(at, to):
    return 0x4000000B | 5 << 26 | 19 << 21 | ((to - at) & 0xFFFF) << 5


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def image(word, p1):
    q = {0: jmp19_p5(0, CALLED), 1: K.NOP, 2: K.NOP, 3: jmp1(3, MAIN), 4: K.NOP, 5: K.NOP}
    called = K.asm("ldi s9, #0xca11") + K.store(9, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((CALLED + i, w) for i, w in enumerate(called))
    m = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0") + K.asm(*K.p_all(0))
    m += K.asm("x18.pset p5", "x18.pset p1" if p1 else "x18.pclr p1") + [K.NOP, K.NOP]
    if word == W4CD:
        target = (word[2] >> 9) & 0x1FFF
        q.update((target + i, w) for i, w in enumerate(called))
    m += word + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x40)
    m += [K.NOP, K.NOP] + K.store(10, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((MAIN + i, w) for i, w in enumerate(m))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w222_p1", W222, True), ("w222_p0", W222, False), ("w4cd_p1", W4CD, True)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, p1) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(word, p1))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out42"))
