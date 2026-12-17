"""Round five: where does a jmp mode-4 call land inside a decode arm entered at 0x18?

mk3's decode arms called SUB (imm 0x200) and no marker landed; mk4 showed the decode arm's stores do
reach the dump.  mk3's slots fit a landing at base + imm = 0x218, partway through SUB's results.
x17 (1042) takes the imm as absolute.  Run each with `sm1run -2 0x18`.
  pass 1 (q 0)   Y:0x700 = 0 (clears plain leftovers), halt.
  entry (0x18)   call imm T (mode 4), two nops, then Y:0x700 = 0x0F0F (the call fell through), halt.
  at T           Y:0x700 = 0x0A0A, halt              (absolute)
  at T + 0x18    Y:0x700 = 0x0B0B, halt              (the arm's base + imm)
  callT200   T = 0x200
  callT400   T = 0x400
  ctl4       the same with x00 control 4 to w1 = T - 0x18 (888: base + w1), as the control: 0x0A0A
Read 4 bytes.

    python3 -I mk5.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

ENTRY = 0x18


def mark(v):
    return K.asm("ldi s10, #%#x" % v) + K.store(10, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]


def ctl4(w1off):
    return [0x00000000, (w1off & 0x3FFF) << 18, 0x00000000, 0x00000004, 0x00000000, 0x00000000, 0x00000000]


def image(call, t):
    q = {}
    p1 = K.asm("ldi s10, #0") + K.store(10, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    assert len(p1) <= ENTRY
    q.update(enumerate(p1))
    q.update((ENTRY + i, w) for i, w in enumerate(call + [K.NOP, K.NOP] + mark(0x0F0F)))
    q.update((t + i, w) for i, w in enumerate(mark(0x0A0A)))
    q.update((t + ENTRY + i, w) for i, w in enumerate(mark(0x0B0B)))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("callT200", [0x4080000B | 0x200 << 5], 0x200), ("callT400", [0x4080000B | 0x400 << 5], 0x400),
             ("ctl4", ctl4(0x200 - ENTRY), 0x200)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, call, t) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(call, t))
            f.write("%d %s one 4 -2 0x18\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out5"))
