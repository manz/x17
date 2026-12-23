"""Five-hundred-and-seventh round: 00000003 00180000 .. and 80000003 40000001 ...

After 1647 the route's second 4405db06 call matches silicon through 44029e06 (ck108); x17 then runs
40000005 .. 8001dfd8 5a400073 .. and stops at 00000003 00180000 .. (x03); 80000003 40000001 .. is generic.  Kit 463's A / B frames, p all 0 / 1, then kit 476's
s9 <- e1 copy:
  14f9 / 14ff _<f>_<p>: the word alone.
Read 292 bytes.  Wipe first.

    python3 -I mk507.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WORDS = [
    (0x0000000300180000, [0x00000003, 0x00180000, 0x18CEE000, 0xC9000007, 0x0000580C, 0x00F1C000]),
    (0x8000000340000001, [0x80000003, 0x40000001, 0x180CE000, 0x84800006, 0x00004004, 0x001DC000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w + [K.NOP] + mk476.E1S9, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out507"))
