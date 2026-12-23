"""Four-hundred-and-seventy-third round: what 00000002 80002028 .. writes to A17.

ck72: A17 is 0x11C3 at 00000002 80002028 ..'s arrival and 0x800 at 10003004 4000ed00 ..'s, and 00000002 80002028 ..'s six words fill the
span.  Each row plants A17 = 0x1234, runs 00000002 80002028 .., then 18f001c4 2000f501 .. (A8 <- A17 - 1, kit 470), so
the A8 cell is 00000002 80002028 ..'s A17 - 1.  Frames: kit 463's A / B (p all 0) and kit 471's one-bit seeds
u / v.  Read 292 bytes.  Wipe first.

    python3 -I mk473.py [OUTDIR]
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

D11 = [0x00000002, 0x80002028, 0x00A204A4, 0x08000006, 0x00080200, 0x00C00E00]
D1D = [0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80]


def kit(b, mul):
    w = mk463.xplants(b) + mk461.plant(b) + C.seeds(b) + K.asm(*K.p_all(0))
    if mul:
        for k in range(1, 16):
            w += K.asm(*K.load24(k, mul << (k - 1)))
    w += K.asm("lda A17, #0x1234") + [K.NOP] + D11 + [K.NOP] + D1D + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("A", kit(False, 0)), ("B", kit(True, 0)), ("u", kit(False, 1)), ("v", kit(False, 3))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out473"))
