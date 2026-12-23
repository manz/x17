"""Two-hundred-and-sixty-eighth round: does 00000122 00000108 .. (or 1c007ff6 10870606 ..) return to a caller?

In the program 00000122 00000108 .. runs and 10c00137 9006a800 .. never does, and the band routine runs once per round of
the caller loop 23a00032 22780000 .. 80000010 30f87c05 (whose 80000010 30f87c05 jump to 4400040d may be a call): after 00000122 00000108 .. the
next round starts.  Kits never had a link set.  Here main calls SUB (jmp mode-4 call
0x4080000B | SUB << 5, kit 14's) with two nop slots, then markers R1 .. R7 (the return landing)
and a jump to the readout; SUB holds the words, then markers R8 .. R15 and a jump to the readout.
Kit 216's seeds, R zeroed, p prog.  Read 276 bytes.
  c_b27       SUB = 0xB27, 0xB2D, 0xB30
  c_b24       SUB = 0xB24, 0xB27, 0xB2D, 0xB30
  j_b27       main jumps (jmp mode 1) to SUB instead of calling: the control
R1 .. R7 run = a return landed; R8 .. R15 run = SUB fell through.

    python3 -I mk268.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk214 import inc  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402
from mk258 import W1C007FF610870606, W1D0330E300000018  # noqa: E402

SUB, OUT = 0x100, 0x180


def kit(sub_words, use_call=True):
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + [*mk180.p_lines(0, PROG_P)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    at = len(w)
    w += [0x4080000B | SUB << 5 if use_call else 0x4020000B | ((SUB - at) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [inc(k) for k in range(1, 8)]
    w += jmp17(OUT - len(w))
    assert len(w) <= SUB
    s = list(sub_words) + [inc(k) for k in range(8, 16)]
    s += jmp17(OUT - (SUB + len(s)))
    assert SUB + len(s) <= OUT
    q = dict(enumerate(w))
    q.update((SUB + i, x) for i, x in enumerate(s))
    r = readout() + K.asm("x17.halt")
    q.update((OUT + i, x) for i, x in enumerate(r))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("c_b27", kit(W0000012200000108 + W10C001379006A800 + W1D0330E300000018)), ("c_b24", kit(W1C007FF610870606 + W0000012200000108 + W10C001379006A800 + W1D0330E300000018)),
             ("j_b27", kit(W0000012200000108 + W10C001379006A800 + W1D0330E300000018, use_call=False)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, data) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out268"))
