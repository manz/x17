"""Hundred-and-twenty-fourth round: kit 123's "full" from the decoder's registers.

Silicon loads s6 <- Y:[0x1A19] (0x68) somewhere in 1353's jump, its slots and landing; kit 123 did
not (seeded registers).  Here the registers as they stood at that jump on silicon:
e1 0x10B1, e2 0x13BE, e3 0x2ED1, e4 0x2EC1, e8 0x2EC4, other e 0; R3 1, R5 0xC00, R8 0x1451, other
R 0; A1 0x1498, A4 1, A15 1, A12 0x14AE, other A1..A15 0; s3 1, s4 4, s8 1, other s 0; p all 0.
Y cells as kit 122 (00e29538 48010002 .. = 0x6868, 0x14E4 = 0x4801, 0x10B1 = 0x1111 ...).
  dec       those registers                      slot 0 = s6
  dec_r     the same, but R5 = R8 = 0            (if s6 drops, the base is an R)
  dec_e     the same, but e2 = e3 = e8 = 0       (if s6 drops, the base is an e)
Read 4 bytes.

    python3 -I mk124.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk123", os.path.join(HERE, "mk123.py"))
M123 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M123)
WORD, YCELLS, SLOT1, SLOT2, LAND = M123.WORD, M123.YCELLS, M123.SLOT1, M123.SLOT2, M123.LAND

E = {1: 0x10B1, 2: 0x13BE, 3: 0x2ED1, 4: 0x2EC1, 8: 0x2EC4}
R = {3: 1, 5: 0xC00, 8: 0x1451}
A = {1: 0x1498, 4: 1, 15: 1, 12: 0x14AE}
S = {3: 1, 4: 4, 8: 1}


def kit(drop_r, drop_e):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in YCELLS.items():
        w += K.asm("ldi s9, #%#x" % v) + K.store(9, a) + [K.NOP]
    e = {k: (0 if drop_e and k in (2, 3, 8) else E.get(k, 0)) for k in range(1, 16)}
    r = {k: (0 if drop_r and k in (5, 8) else R.get(k, 0)) for k in range(1, 16)}
    lines = ["lde e%d, #%#x" % (k, v) for k, v in e.items()] + ["rimm R%d, #%#x" % (k, v) for k, v in r.items()]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 16)] + ["ldi s%d, #%#x" % (k, S.get(k, 0)) for k in range(1, 16)]
    w += K.asm(*lines) + [K.NOP, K.NOP]
    q0 = len(w)
    w += WORD + SLOT1 + SLOT2
    w += [K.NOP] * (q0 + 0x28 - len(w)) + LAND + [K.NOP, K.NOP]
    return w + K.out_s(6, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, dr, de) in enumerate((("dec", False, False), ("dec_r", True, False), ("dec_e", False, True)), 1):
            K.write(out, name, kit(dr, de))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out124"))
