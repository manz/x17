"""Six-hundred-and-fourth round: the mid / side loops and the exponent its channels share.

80000015 a36ee900 .. 94000012 a0028512, c0000015 a56d5100 .. 08000012 a0010511 and c0000015 a36d5100 .. 08000012 a0010511 turn (M, S) into (M + S, M - S) a band at a
time; the x14 pairs before them set the two pointers.  00007ff9 00540005 .. / 00000019 20040004 .. store the common exponent.
  w<qqqq>_<f><p>: the word, frame f, p all p.
  o<qqqq>_<r>: the x14 word with register OPERANDS[r] one bit away from the frame's: what it adds.
  m<k>: X and s after 04406014 c2000518's block, one pass, k words of it (no branch).
  y<qqqq>: 00007ff9 00540005 .. / 00000019 20040004 .., then Y at the e5 / e6 they had.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk604.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

POINTERS = [
    ("04418014c2000528", [0x04418014, 0xC2000528]),
    ("04406014c2000518", [0x04406014, 0xC2000518]),
    ("04418014c2000510", [0x04418014, 0xC2000510]),
]
PASS = [
    ("c0000015a56d5100", [0xC0000015, 0xA56D5100]),
    ("8080001061640000", [0x80800010, 0x61640000]),
    ("9c00001910048141", [0x9C000019, 0x10048141, 0x00C60000, 0x00018010]),
    ("08000012a0010511", [0x08000012, 0xA0010511]),
]
WORDS = POINTERS + PASS + [
    ("80000015a36ee900", [0x80000015, 0xA36EE900]),
    ("4080001061640001", [0x40800010, 0x61640001]),
    ("1c00001910048141", [0x1C000019, 0x10048141, 0x00C40000, 0x00010010]),
    ("94000012a0028512", [0x94000012, 0xA0028512]),
    ("c0000015a36d5100", [0xC0000015, 0xA36D5100]),
    ("00007ff900540005", [0x00007FF9, 0x00540005, 0x05010001, 0x0C560000]),
    ("0000001920040004", [0x00000019, 0x20040004, 0x1ED10521, 0x0A040000]),
]
OPERANDS = ["lda A1, #0x611", "lda A3, #0x631", "lda A2, #0x621", "rimm R3, #0x3403", "rimm R12, #0x340c",
            "rimm R7, #0x3407", "rimm R8, #0x3408", "rimm R1, #0x3401", "lde e1, #0x1411", "ldi s1, #0x123"]
CELLS = [a + d for a in (0x480, 0x880) for d in (0, 1)]
SLOTS = 73


def frame(words, shift, p):
    return ENABLE + DELAY + mk463.kit(words, shift, p)


def flat(words):
    return [x for _, w in words for x in w]


def closing(body, n):
    return body + C.marker(n) + K.asm("x17.halt") * 0x200


def memory(k):
    head = mk459.plant([(a, 0x1234 + 0x1111 * i) for i, a in enumerate(CELLS)]) + C.seeds(False)
    head += K.asm("lda A3, #0x480", "lda A2, #0x880") + [K.NOP]
    body = K.out_s(1, 0) + K.out_s(2, 1) + K.out_s(4, 2)
    for i, a in enumerate(CELLS, 3):
        body += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0") + [K.NOP] + K.out_s(9, i)
    return closing(ENABLE + DELAY + head + flat(PASS[:2]) + K.asm("alu s1, s2, s4, #0xe") + flat(PASS[2:])[:k]
                   + [K.NOP] * 3 + body, SLOTS)


def exponent(word):
    head = C.seeds(False) + K.asm("lde e5, #0x900", "lde e6, #0x902") + [K.NOP]
    body = []
    for i, a in enumerate((0x900, 0x902)):
        body += K.asm("lde e1, #%#x" % a) + [K.NOP] * 3 + K.asm("ldy.r s9, e1, R0") + [K.NOP] + K.out_s(9, i)
    return closing(ENABLE + DELAY + head + word + [K.NOP] * 8 + body, SLOTS)


def rows():
    out = [("w%s_%s%d" % (q, f, p), frame(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    out += [("o%s_%d" % (q, i), frame(K.asm(op) + [K.NOP] + w, False, 0))
            for q, w in POINTERS for i, op in enumerate(OPERANDS)]
    out += [("m%d" % k, memory(k)) for k in (0, 4, 6)]
    return out + [("y%s" % q, exponent(w)) for q, w in WORDS[-2:]]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out604"))
