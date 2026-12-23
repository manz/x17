"""Four-hundred-and-third round: 002001d6 08002040 ..'s R5.

ck33: R5 is 1 on silicon from the loop's exit path on (x17 0), with e7 0 on both.  002001d6 08002040 .. (x16
002001d6 08002040 a0e2a700) is 1548's e -> R form (D66 13402040: e and R <- e - 1; E0B 00002160:
R <- e) with S2[24:21] = 7, S2[16:13] = 5; its w1[27:24] = 8.  Alone, p all 0, census.py's _a
frame.
  e13_A / e13_B   gen.py / shifted seeds (e7 0x1070 / 0x8e0).
  e13_E           gen.py seeds, e7 = E (0, 5, 0xFFFF).
Read 292 bytes.  Wipe first.

    python3 -I mk403.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W002001D608002040 = [0x002001D6, 0x08002040, 0xA0E2A700]


def kit(shift=False, pre=()):
    w = C.seeds(shift) + K.asm(*pre, *K.p_all(0)) + [K.NOP] + W002001D608002040 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("002001d608002040_A", kit()), ("002001d608002040_B", kit(True))]
    rows += [("002001d608002040_%x" % e, kit(pre=("lde e7, #%#x" % e,))) for e in (0, 5, 0xFFFF)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out403"))
