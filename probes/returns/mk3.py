"""Round three: a mode-4 call and its return inside a decode arm whose entry is not 0.

Every call/return kit so far ran as the pass-1 arm (base 0).  A decoder entered at +0x988 = 0x18
parks once it calls with jmp mode 4, as if the return went elsewhere.  Run each file with
`sm1run -2 0x18`: pass 1 from q 0, then the decode arm at q 0x18.

  pass 1 (q 0)   s10 = s11 = s12 = 0, p5 clear, halt.
  entry (q 0x18) jmp mode 19 on p5 to RE; two nops; p5 set; call SUB (q 0x200, mode 4); two
                 nops; then the return landing: s12 = 0x111, results, halt.
  SUB            s11 = 0x222; the return under test; two nops; s10 = 0x333 (fall-through), results,
                 halt.
  RE             s10 = 0x444 (the entry ran a second time: the return went to +0x988), results, halt.
Results: slot 0 = s10, 1 = s11, 2 = s12 (Y:0x700..0x705); read 16 bytes.
  0, 0x222, 0x111   the return came back past the call's slots (x17's model)
  0x444, 0x222, 0   it went to the entry
  0x333, 0x222, 0   it fell through
  ret5   the return is jmp mode 5 (0x40A0000B)
  ctl5   the return is x00 control 5 (911)
  none   SUB halts at once without returning: the call alone, as the control

    python3 -I mk3.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

ENTRY, SUB, RE = 0x18, 0x200, 0x300
RET5 = [0x40A0000B]
CTL5 = [0x00000000, 0x00000000, 0x00000000, 0x00000005, 0x00000000, 0x00000000, 0x00000000]


def outs():
    return K.out_s(10, 0) + K.out_s(11, 1) + K.out_s(12, 2) + K.asm("x17.halt") + [K.NOP, K.NOP]


def jmp19_p5(at, to):
    return 0x4000000B | 5 << 26 | 19 << 21 | ((to - at) & 0xFFFF) << 5


def image(ret):
    q = {}
    p1 = K.asm("ldi s10, #0", "ldi s11, #0", "ldi s12, #0", "x18.pclr p5", "x17.halt") + [K.NOP, K.NOP]
    assert len(p1) <= ENTRY
    q.update(enumerate(p1))
    main = [jmp19_p5(ENTRY, RE), K.NOP, K.NOP] + K.asm("x18.pset p5")
    main += [0x4080000B | SUB << 5, K.NOP, K.NOP] + K.asm("ldi s12, #0x111") + outs()
    assert ENTRY + len(main) < SUB
    q.update((ENTRY + i, w) for i, w in enumerate(main))
    sub = K.asm("ldi s11, #0x222")
    sub += (ret + [K.NOP, K.NOP] + K.asm("ldi s10, #0x333") + outs()) if ret else outs()
    assert SUB + len(sub) < RE
    q.update((SUB + i, w) for i, w in enumerate(sub))
    q.update((RE + i, w) for i, w in enumerate(K.asm("ldi s10, #0x444") + outs()))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ret) in enumerate((("ret5", RET5), ("ctl5", CTL5), ("none", None)), 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(ret))
            f.write("%d %s one 16 -2 0x18\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out3"))
