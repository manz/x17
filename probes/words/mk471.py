"""Four-hundred-and-seventy-first round: which s registers AAC 0x1D3D to 0x1D67 combine.

Kit 469's results are sums and differences of two s registers (A frame (i + j) 0x100 + 0x46, B
frame (i + j) 0x80 + 0x22), so its linear seeds can't name the pair.  Kit 463's A frame, p all 0,
with the s seeds replaced after C.seeds:
  QQQQ_u  s_k = 1 << (k - 1)      (every pair's sum and difference unique)
  QQQQ_v  s_k = 3 << (k - 1)
Read 292 bytes.  Wipe first.

    python3 -I mk471.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk461  # noqa: E402
import mk463  # noqa: E402
import mk469  # noqa: E402

WORDS = mk469.WORDS


def kit(words, mul):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    for k in range(1, 16):
        w += K.asm(*K.load24(k, mul << (k - 1)))
    w += [K.NOP] + words + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s" % (q, t), kit(w, m)) for q, w in WORDS for t, m in (("u", 1), ("v", 3))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out471"))
