"""Four-hundred-and-thirtieth round: the delay slots of 00007ff6 01180032 .. jump.

ck44: on the route silicon runs 10a00012 ae902006 (2 syllables) after 00007ff6 01180032 .. class-100 jump
(00007ff6 01180032 80002400, q + 0x12 on p6) and lands at 1ca00018 0013e306 .. without running 005001d7 8002a060 .., the
second slot x17 runs.  Here the jump (p all 1, so taken; p all 0 as control), then slots D1 D2
D3, nops, a marker s9 <- 0x99 at J + 0x11 (runs only if it lands early) and the dump at J + 0x12.
census.py's _a frame, gen.py seeds A:
  a_P    D1 nop, D2 s6 <- 0x66, D3 s7 <- 0x77             (1-syllable slots)
  b_P    D1 10a00012 ae902006's x12 (2 syllables), D2 s6, D3 s7
  c_P    D1 x16.ldi s12, #0x18 (3 syllables), D2 s6, D3 s7
  d_P    D1 s5 <- 0x55, D2 10a00012 ae902006's x12, D3 s7
Read 292 bytes.  Wipe first.

    python3 -I mk430.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

JMP = [0x00007FF6, 0x01180032, 0x80002400]
X12 = [0x10A00012, 0xAE902006]
LDI = [0x01800316, 0x07046000, 0x000000A8]


def kit(slots, p):
    pre = C.seeds(False) + K.asm(*K.p_all(p)) + [K.NOP]
    body = JMP + [w for s in slots for w in s]
    body += [K.NOP] * (0x11 - len(body)) + K.asm("ldi s9, #0x99")
    assert len(body) == 0x12
    dump, _ = C.dump_a()
    return pre + body + dump + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    s5, s6, s7 = (K.asm("ldi s%d, #%#x" % (k, 0x11 * k)) for k in (5, 6, 7))
    shapes = {"a": [[K.NOP], s6, s7], "b": [X12, s6, s7], "c": [LDI, s6, s7], "d": [s5, X12, s7]}
    rows = [("%s_%d" % (n, p), kit(sl, p)) for n, sl in shapes.items() for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out430"))
