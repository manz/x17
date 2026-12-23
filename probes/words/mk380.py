"""Three-hundred-and-eightieth round: a4054d8f 30006c00's p8 against R2 and R6.

ck13: p8 turns 1 between 9c0278b5 26e5ba41 and 00a729c0 00000018 .. on silicon (x17 0).  a4054d8f 30006c00's a4054d8f 30006c00 is x0F's
ste with a class-001 second, whose p<w1[28:25]> = p8 fact 827 has as 1 iff R<h[28:25]> = R2 and
R<w1[12:9]> = R6 are both 0; on the route R2 is 0 and x17's R6 0x13CB.  Here R2 and R6 are set
before the word, gen.py's seeds otherwise, census.py's _a frame, p all P.
  bf9_R2_R6_P   R2 and R6 as hex, p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk380.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORD = [0xA4054D8F, 0x30006C00]
PAIRS = [(0, 0), (0, 0x13CB), (0, 1), (1, 0), (0x8000, 0), (1, 1), (0x3002, 0x3006)]


def kit(r2, r6, p):
    w = C.seeds(False) + K.asm("rimm R2, #%#x" % r2, "rimm R6, #%#x" % r6, *K.p_all(p)) + [K.NOP]
    w += WORD + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for r2, r6 in PAIRS:
            for p in (0, 1):
                i += 1
                name = "a4054d8f30006c00_%x_%x_%d" % (r2, r6, p)
                K.write(out, name, kit(r2, r6, p))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out380"))
