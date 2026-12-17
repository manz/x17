"""Round six: where does a return land inside a decode arm entered at 0x18?

mk3 was void: its call landed 0x18 late (1257, mk5).  Here the call's field is SUB - 0x18, so it
lands at SUB.  Run each with `sm1run -2 0x18`.
  pass 1 (q 0)   s10 = s11 = s12 = 0, p5 clear, halt (OUT writes every slot).
  entry (0x18)   jmp mode 19 on p5 to RE; two nops; p5 set; call SUB (mode 4, field SUB - 0x18);
                 two nops; then at R (the call + 3): s12 = 0x111 and a jump to OUT.
  R + 0x18       s12 = 0x555 and a jump to OUT        (the return went to base + link)
  SUB (0x200)    s11 = 0x222; the return under test; two nops; s10 = 0x333 (fall-through), to OUT.
  RE (0x300)     s10 = 0x444 (the entry ran again), to OUT.
  OUT (0x380)    slot 0 = s10, 1 = s11, 2 = s12, halt.
Read 16 bytes.
  0, 0x222, 0x111   the return came back past the call's slots (x17's model)
  0, 0x222, 0x555   it landed 0x18 further (base + link)
  0x444 / 0x333     it went to the entry / fell through
  ret5   jmp mode 5 (0x40A0000B)
  ctl5   x00 control 5 (911)

    python3 -I mk6.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

ENTRY, SUB, RE, OUT = 0x18, 0x200, 0x300, 0x380
RET5 = [0x40A0000B]
CTL5 = [0x00000000, 0x00000000, 0x00000000, 0x00000005, 0x00000000, 0x00000000, 0x00000000]


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def jmp19_p5(at, to):
    return 0x4000000B | 5 << 26 | 19 << 21 | ((to - at) & 0xFFFF) << 5


def to_out(at, line):
    w = K.asm(line)
    return w + [jmp1(at + len(w), OUT), K.NOP, K.NOP]


def image(ret):
    q = {}
    p1 = K.asm("ldi s10, #0", "ldi s11, #0", "ldi s12, #0", "x18.pclr p5", "x17.halt") + [K.NOP, K.NOP]
    assert len(p1) <= ENTRY
    q.update(enumerate(p1))
    main = [jmp19_p5(ENTRY, RE), K.NOP, K.NOP] + K.asm("x18.pset p5")
    main += [0x4080000B | (SUB - ENTRY) << 5, K.NOP, K.NOP]
    r = ENTRY + len(main)
    main += to_out(r, "ldi s12, #0x111")
    main += [K.NOP] * (r + 0x18 - (ENTRY + len(main)))
    main += to_out(r + 0x18, "ldi s12, #0x555")
    assert ENTRY + len(main) < SUB
    q.update((ENTRY + i, w) for i, w in enumerate(main))
    sub = K.asm("ldi s11, #0x222") + ret + [K.NOP, K.NOP]
    sub += to_out(SUB + len(sub), "ldi s10, #0x333")
    q.update((SUB + i, w) for i, w in enumerate(sub))
    q.update((RE + i, w) for i, w in enumerate(to_out(RE, "ldi s10, #0x444")))
    outs = K.out_s(10, 0) + K.out_s(11, 1) + K.out_s(12, 2) + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((OUT + i, w) for i, w in enumerate(outs))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ret) in enumerate((("ret5", RET5), ("ctl5", CTL5)), 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(ret))
            f.write("%d %s one 16 -2 0x18\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out6"))
