"""Sixty-fourth round: does the repeat end, with the deadline in mind?

mk61-mk63's p10-set runs never completed.  A taken back-jump may arm the halt deadline as jmp
modes 12 / 15 do (1247): a halt more than 7 words later parks, which looks like a hang.  Here the
halt comes 2 nops after the loop's exit (a yield if armed, 1196), and the readout follows it: run
with `sm1run -2 0x18`, whose second arm resumes past the yield, runs the readout (mk61's slots)
and halts plainly.  If the first arm's halt is a plain end instead, the second arm enters at 0x18,
where a marker block stores Y:0x700 = 0x0E17 and halts: slot 0 = 0x0E17 then means "no yield".
State: s1 0x480, s4 4, s8 1, e1 0x144E, e2 0x13BC, e5 2, e9 2, R6 4, R8 0x144E, R10 2, A1 0x1483,
A4 0xCFF, A11 0x149F, p7/p10/p12/p13 set for the ya files; mk63's atb state for the yb files.
Read 32 bytes.
  ya / ya_p0     mk63's wf, wg, wa, wb, wc at q 30150450 40171008, 20170450 40175009, 28200017 60012d50 .., 04040230 50177000, 20004017 28002500 ..; halt at q b8029cf6 f3000000 ..
  yb / yb_p0     mk63's wh, wd, we at q 90168450 40173000, 20003017 600105d1 .., 04040230 48173000; halt at q 40c00648

    python3 -I mk64.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk63", os.path.join(HERE, "mk63.py"))
M63 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M63)
M61 = M63.M61

ENTRY = 0x18


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def image(placed, start, halt_at, regs, ps):
    q = {}
    pre = K.seeds() + M61.zeros() + K.asm(*regs)
    pre += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    pre += [jmp1(0x40 + len(pre), start), K.NOP, K.NOP]
    q.update({0: jmp1(0, 0x40), 1: K.NOP, 2: K.NOP})
    marker = K.asm("ldi s9, #0xe17") + K.store(9, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((ENTRY + i, w) for i, w in enumerate(marker))
    assert 0x40 + len(pre) < 0x300
    q.update((0x40 + i, w) for i, w in enumerate(pre))
    for at, word in placed:
        q.update((at + i, w) for i, w in enumerate(word))
    tail = K.asm("x17.halt") + M61.readout() + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((halt_at + i, w) for i, w in enumerate(tail))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    ra = ["ldi s1, #0x480", "ldi s4, #4", "ldi s8, #1", "lde e1, #0x144e", "lde e2, #0x13bc", "lde e5, #2", "lde e9, #2",
            "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lda A1, #0x1483", "lda A4, #0xcff", "lda A11, #0x149f"]
    rb = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    pa = [(0x37D, M63.WF), (0x37F, M63.WG), (0x381, M61.WA), (0x384, M61.WB), (0x386, M61.WC)]
    pb = [(0x327, M63.WH), (0x329, M61.WD), (0x32C, M61.WE)]
    files = [("ya", pa, 0x37D, 0x389, ra, M61.LIVE), ("ya_p0", pa, 0x37D, 0x389, ra, M61.LIVE - {10}),
             ("yb", pb, 0x327, 0x32E, rb, M61.LIVE), ("yb_p0", pb, 0x327, 0x32E, rb, M61.LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, placed, start, hat, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(placed, start, hat, regs, ps))
            f.write("%d %s one 32 -2 0x18\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out64"))
