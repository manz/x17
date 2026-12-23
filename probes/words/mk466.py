"""Four-hundred-and-sixty-sixth round: which p 154118d9 1fc80003 .. jumps on.

Kit 465: 154118d9 1fc80003 .. (x19 154118d9 1fc80003 80d80001 c0060000) jumps with p all 1, falls through with
p all 0 (s2 <- 0, A12 += 1).  w1[28:18] = -14 would land on b4000017 b802a016 .., the loop head whose e2 count
writes p1 (1601).  Kit 463's A frame with only p_K set (pK), K = 1..15, and p all 0 (none).
A jump shows as unwritten cells.  Read 292 bytes.  Wipe first.

    python3 -I mk466.py [OUTDIR]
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

C9A = [0x154118D9, 0x1FC80003, 0x80D80001, 0xC0060000]


def kit(k):
    w = mk463.xplants(False) + mk461.plant(False) + C.seeds(False) + K.asm(*K.p_all(0))
    if k:
        w += K.asm("x18.pset p%d" % k)
    w += [K.NOP] + C9A + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("none", kit(0))] + [("p%d" % k, kit(k)) for k in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out466"))
