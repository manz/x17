"""Six-hundred-and-seventh round: the arithmetic of the noise-shaping block on large values.

Kit 606 named the registers of 41ec2187 .. 4031100a's words with small seeds, where a product's high half,
a shift or a rounding reads 0.  Here s and X hold large 24-bit values of both signs.
  <q>_<f><p>: the word at q alone, value frame f, p all p.
  m<n>: 80800018 00028001 .., then c0000003 20006800 .. to 00000003 20006800 ..'s first n words: the filter's accumulator.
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

SINGLE = [("4c250125", [0x4C250125]), ("4f0181c501", [0x4F0181C5]), ("478081c5", [0x478081C5]), ("4d0181c502", [0x4D0181C5]),
          ("4e0181c502", [0x4E0181C5]), ("440111e503", [0x440111E5])]
PICK = """18000012a0030533 2ba2a03700000013 80000003002c0001 00006fe200000000 110518c3013c0000 0a028a8fa00b8050 0000d00000940000 c0000015a56f7584 000000020000a00000061170 1e00001980078807 0000017600424800 9441e152a4000001 210450f133c00100 0003d812a0110580 0d819c7080e24000 00000018e0540003 000000030000000001400000 00000010a006e2e0 00600018c0028013 9c200012a0038533
46819d45 d13271ac 0e818335a20bb800 0c81813081a04000 054098d5a20bb800 9c000012a0038513 00200018c0030040 4442303061648001 8020001800030042 8080001800028001 c000000320006800 0000000320006800 00000f7760027100e0080060 4600000e24050110 454118d5a96bb881""".split()
WORDS = SINGLE + [(q, dict(mk606.BLOCK)[q]) for q in PICK]
MAC = [dict(mk606.BLOCK)[q] for q in ("8080001800028001", "c000000320006800", "0000000320006800", "c000000320006800", "0000000320006800")]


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
