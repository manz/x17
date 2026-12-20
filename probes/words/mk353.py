"""Three-hundred-and-fifty-third round: what decides whether AAC 0x18D6 (80a00010 a80a0000) jumps.

Kit 351: in census.py's frames (straight-line entry, gen.py seeds) it left every time; kit 352
(entered by a jmp, gen.py seeds) it fell through every time.  Census _b dump (marker 0x5A5 at
slot 3 = fell through), p all 0, then:
  s_C       seeds: C = all (gen.py), zero, or only one class (s, e, A, R) at gen.py values, the
            rest 0; straight-line entry.
  j_C       the same seeds, the word entered by a jmp (mode 1) from just before it.
  k_V       zero seeds but s5 = V (8, 0x523, 0, 1, 0xFFFF): kit 351's m frame had s5 8 and ran
            some bundles after the word before leaving.
Read 16 bytes.  Wipe first.

    python3 -I mk353.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORD = [0x80A00010, 0xA80A0000]
OPS = {"s": ("ldi s%d", lambda k: 0x100 * k + 0x23), "e": ("lde e%d", lambda k: 0x1000 + 0x10 * k),
       "A": ("lda A%d", lambda k: 0x200 + 0x10 * k), "R": ("rimm R%d", lambda k: 0x3000 + k)}


def seeds(keep):
    lines = []
    for f, (op, val) in OPS.items():
        for k in range(1, 16):
            lines.append("%s, #%#x" % (op % k, val(k) if f in keep else 0))
    return K.asm(*lines)


def kit(keep, jumped, s5=None):
    w = seeds(keep) + K.asm(*K.p_all(0))
    if s5 is not None:
        w += K.asm("ldi s5, #%d" % (s5 - 0x10000 if s5 & 0x8000 else s5))
    w += [K.NOP]
    if jumped:
        w += [0x4020000B | (4 << 5), K.NOP, K.NOP, K.NOP]
    body, _ = C.dump_b()
    return w + WORD + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    cases = [("all", "seAR"), ("zero", ""), ("s", "s"), ("e", "e"), ("A", "A"), ("R", "R")]
    files = [("s_" + n, kit(k, False)) for n, k in cases] + [("j_" + n, kit(k, True)) for n, k in cases]
    files += [("k_%x" % v, kit("", False, v)) for v in (8, 0x523, 0, 1, 0xFFFF)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out353"))
