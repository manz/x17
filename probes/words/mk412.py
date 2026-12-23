"""Four-hundred-and-twelfth round: a run of words's loads and jump predicates.

Kit 411 left these words writing stale-memory values (dest known, source not) or jumping from
p all 1.  Two parts, census.py's _a frame:
  ld_QQQQ_R  kit 402's presets (Y:[0x100k] = 0x500 + 0x10k, X:[0x100k] = 0x700 + 0x10k,
             e_k = A_k = 0x100k, R_k = R in {0, 0x100}), p all 0: a load's value names its cell.
  pb_QQQQ_B  gen.py seeds, p_k = bit B of k (k = 1..15, B = 0..3): the jump's predicate is the
             p whose bits match the jumped rows.
Read 292 bytes.  Wipe first.

    python3 -I mk412.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

W = dict(mk411.WORDS)
LOADS = (0x0000001846A40004, 0x10000019082C0010, 0x408002CA, 0x0000100200000000, 0x000000011BBAA01B, 0x80152CCB, 0x414002EA, 0x8150AEEB, 0x0017B5504E160003, 0x0060071074464800, 0x380018010002A585, 0x3897D0010072A525)
JUMPS = (0x0000001846A40004, 0x100000191B880318, 0x51E000CB, 0x3897D0010072A525)


def frame(pre, words):
    body, _ = C.dump_a()
    return pre + [K.NOP] + list(words) + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def ld(words, r):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
        pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["rimm R%d, #%#x" % (k, r) for k in range(1, 16)]
    return frame(pre + C.seeds(False) + K.asm(*setup, *K.p_all(0)), words)


def pb(words, b):
    pl = ["x18.pset p%d" % k if (k >> b) & 1 else "x18.pclr p%d" % k for k in range(1, 16)]
    return frame(C.seeds(False) + K.asm(*pl), words)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("ld_%04x_%x" % (q, r), ld(W[q], r)) for q in LOADS for r in (0, 0x100)]
    rows += [("pb_%04x_%d" % (q, b), pb(W[q], b)) for q in JUMPS for b in range(4)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out412"))
