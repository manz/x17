"""Four-hundred-and-seventy-second round: 1e000019 40048472 .. and 000009c2 80000028 .., the last words before 449a416d's
measured run.

With 1613 / 1614 the route stops at 1e000019 40048472 ...  Each word alone in kit 471's one-bit-seed frame
(QQQQ_u, QQQQ_v) and kit 463's A / B frames with p all 0 / 1 (QQQQ_S_P).  Read 292 bytes.  Wipe
first.

    python3 -I mk472.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk471  # noqa: E402

WORDS = [
    (0x1E00001940048472, [0x1E000019, 0x40048472, 0x00C80000, 0x00020008]),
    (0x000009C280000028, [0x000009C2, 0x80000028, 0x00040000, 0x00200000, 0x20103040, 0x80060680]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for q, w in WORDS:
        rows += [("%04x_%s" % (q, t), mk471.kit(w, m)) for t, m in (("u", 1), ("v", 3))]
        rows += [("%04x_%s_%d" % (q, s, p), mk463.kit(w, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out472"))
