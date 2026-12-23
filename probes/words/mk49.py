"""Forty-ninth round: an x16 jump with S1[27:24] = 0, and a jump in another jump's delay slots.

wa    9c000016 00180033 880c1c04: the x16 jump shape, offset S2[23:9] = 0x60E, S1[27:24] = 0 and
      S1[8:5] = 1 (1279 read p from S1[27:24]; this word only has a p index in S1[8:5]).
wb    01316800 01b80138 00040000 00000003 6092000e 07000002 0000a404: x00 control 3 on p<w4[31:28]>
      = p6, offset +0x6E.
Layout: the word(s) at W; a block at each candidate landing storing Y:0x700 = its marker and
halting; the fall-through after the delay slots stores 0x00FA and halts.  Read 4 bytes.
  wa_p0 / wa_p1 / wa_all    wa, then two nops; p all clear / only p1 / all set.  Landing
                            W + 0x60E: 6405da86.
  wb_p6 / wb_p0             wb, then two nops; p6 set / all clear.  Landing W + 0x6E: 0x023F.
  wa_wb_p1p6                wa, then wb in its slots, then a nop; p1 and p6 set: which wins?
                            Markers 6405da86 at W + 0x60E, 0x023F at W + 3 + 0x6E.
  wa_wb_p6                  the same with only p6 set.

    python3 -I mk49.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WA = [0x9C000016, 0x00180033, 0x880C1C04]
WB = [0x01316800, 0x01B80138, 0x00040000, 0x00000003, 0x6092000E, 0x07000002, 0x0000A404]
W = 0x100


def mark(v):
    return K.asm("ldi s9, #%#x" % v) + K.store(9, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def image(body, ps, landings):
    q = {}
    pre = K.seeds() + K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)])
    pre += [K.NOP, K.NOP]
    pre += [jmp1(len(pre), W), K.NOP, K.NOP]
    assert len(pre) < W
    q.update(enumerate(pre))
    main = body + mark(0xFA)
    q.update((W + i, w) for i, w in enumerate(main))
    for at, v in landings:
        assert at >= W + len(main)
        q.update((at + i, w) for i, w in enumerate(mark(v)))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    wa = WA + [K.NOP, K.NOP]
    wb = WB + [K.NOP, K.NOP]
    wa_wb = WA + WB + [K.NOP]
    land_wa = (W + 0x60E, 0x07DC)
    files = [("wa_p0", wa, set(), [land_wa]), ("wa_p1", wa, {1}, [land_wa]), ("wa_all", wa, set(range(1, 16)), [land_wa]),
             ("wb_p6", wb, {6}, [(W + 0x6E, 0x023F)]), ("wb_p0", wb, set(), [(W + 0x6E, 0x023F)]),
             ("wa_wb_p1p6", wa_wb, {1, 6}, [land_wa, (W + 3 + 0x6E, 0x023F)]),
             ("wa_wb_p6", wa_wb, {6}, [land_wa, (W + 3 + 0x6E, 0x023F)])]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body, ps, lands) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(body, ps, lands))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out49"))
