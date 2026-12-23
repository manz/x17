"""Six-hundred-and-seventh round: the arithmetic of AAC's noise-shaping block on large values.

Kit 606 named the registers of 0xF69 .. 0x10BD's words with small seeds, where a product's high half,
a shift or a rounding reads 0.  Here s and X hold large 24-bit values of both signs.
  <q>_<f><p>: the word at q alone, value frame f, p all p.
  m<n>: 0x109E, then 0x10A2 .. 0x10AC's first n words: the filter's accumulator.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk607.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk606  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402
from mk598 import value  # noqa: E402

SINGLE = [("0fb4", [0x4C250125]), ("1013", [0x4F0181C5]), ("1027", [0x478081C5]), ("1050", [0x4D0181C5]),
          ("1051", [0x4E0181C5]), ("10b5", [0x440111E5])]
PICK = """0f97 0f99 0f9c 0fa7 0fad 0fb5 0fc9 0fda 0fdf 0fe7 0feb 0fee 0ff8 0ffa 0ffe 1001 1005 100d 100f 1014
1028 104a 104e 1052 1057 1059 1069 1094 1096 109e 10a2 10ac 10b2 10b6 10b8""".split()
WORDS = SINGLE + [(q, dict(mk606.BLOCK)[q]) for q in PICK]
MAC = [dict(mk606.BLOCK)[q] for q in ("109e", "10a2", "10ac", "10a2", "10ac")]


def frame(words, space, p):
    cells = sorted({0x200 + 0x10 * k + d for k in range(1, 20) for d in (-1, 0, 1)})
    head = mk459.plant([(a, value(space, a)) for a in cells])
    for k in range(1, 16):
        for d in (-1, 0, 1):
            head += K.asm(*K.load24(9, 0x1000 * d + 0x2000 + k)) + K.store(9, 0x1000 + 0x10 * k + d) + [K.NOP]
    head += K.asm(*["%s%d, #%#x" % (op, k, base + step * k) for k in range(1, 16)
                    for op, base, step in (("lde e", 0x1000, 0x10), ("lda A", 0x200, 0x10), ("rimm R", 0, 1))])
    head += K.asm(*["lda A%d, #%#x" % (k, 0x200 + 0x10 * k) for k in range(16, 20)])
    for k in (*range(1, 13), 14, 15):
        head += K.asm(*K.load24(k, value(space + 2, k)))
    head += K.asm("ldi s13, #0x5A5A") + K.asm(*K.p_all(p)) + [K.NOP]
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def rows():
    out = [("%s_%s%d" % (q, f, p), frame(w, space, p)) for q, w in WORDS for f, space, p in (("C", 1, 0), ("D", 2, 1))]
    return out + [("m%d" % n, frame([x for w in MAC[:n] for x in w], 1, 0)) for n in range(1, len(MAC) + 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out607"))
