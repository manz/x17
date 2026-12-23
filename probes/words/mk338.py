"""Three-hundred-and-thirty-eighth round: where 10808017 20000000 .. and 00000017 96330060 .. jump.

Kit 337: 10808017 20000000 417e4611 jumps on p9, 00000017 96330060 41794408 on
!p4; both targets missed mk332's a run of words .. window.  Wider windows, s9 += 1 per slide
bundle up to END, then out s9 = END - target (0xFFFF on fall-through):
  f_Q       forward: the word at q 0x100, slide 0x200 .. 0x3F00.
  b_Q       backward: the word at q 0x3E00, slide 0x180 .. 0x3D00 (then a jmp to END's out).
  c_cb3     control: 1484's 80000019 28cc020e .. (80000019 28cc020e 000d0000 fa000001, + 0xA33 on p1) in f's
            frame, so s9 should read 0x3F00 - 0xA33 - 0x100 = 0x33CD.
  c_back    control: 1124's 00000019 c5d80000 84040003 a2000038 (q - 0xE8A always) in b's
            frame: s9 = 0x3D00 - (0x3E00 - 0xE8A) = 0xD8A.
The jumping side's p: EA0 p9 alone set, EA6 p all clear, cb3 p1 alone.  Read 4 bytes.

    python3 -I mk338.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {0x1080801720000000: ([0x10808017, 0x20000000, 0x417E4611], (9,)),
         0x0000001796330060: ([0x00000017, 0x96330060, 0x41794408], ()),
         0x8000001928CC020E: ([0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001], (1,)),
         0xE8A: ([0x00000019, 0xC5D80000, 0x84040003, 0xA2000038], ())}
END = 0x3F00
SLIDE = K.asm("alu s9, s9, s13, #14")


def jmp(frm, to):
    return [0x4020000B | ((to - frm) & 0xFFFF) << 5, K.NOP, K.NOP]


def pre(ps):
    w = K.seeds() + K.asm(*K.p_all(0))
    if ps:
        w += K.asm(*("x18.pset p%d" % k for k in ps))
    return w + K.asm("ldi s13, #1", "ldi s9, #0") + [K.NOP]


def fall():
    return K.asm("ldi s9, #-1") + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def forward(word, ps, at=0x100, lo=0x200):
    w = pre(ps)
    w += jmp(len(w), at)
    w += [K.NOP] * (at - len(w)) + word + [K.NOP] * 6 + fall()
    w += [K.NOP] * (lo - len(w)) + SLIDE * (END - lo)
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def backward(word, ps, at=0x3E00, lo=0x180, hi=0x3D00):
    w = pre(ps)
    w += jmp(len(w), at)
    w += [K.NOP] * (lo - len(w)) + SLIDE * (hi - lo)
    w += jmp(len(w), END)
    w += [K.NOP] * (at - len(w)) + word + [K.NOP] * 6 + fall()
    w += [K.NOP] * (END - len(w))
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for q in (0x1080801720000000, 0x0000001796330060):
        word, ps = WORDS[q]
        files += [("f_%x" % q, forward(word, ps)), ("b_%x" % q, backward(word, ps))]
    files.append(("c_cb3", forward(*WORDS[0x8000001928CC020E])))
    files.append(("c_back", backward(*WORDS[0xE8A])))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            assert len(words) < 0x4000
            K.write(out, name, words)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out338"))
