"""Four-hundred-and-eighty-first round: what 00200019 12543003 .. sets p7 from.

Kit 475: 00200019 12543003 .. (00200019 12543003 3ecc0330 0a030000, s1 <- Y:[e5] << 8, e5 += 1) set p7 from
p all 0 with Y:[e5] = 0x0A05 / 0x0D05; 1616 read it as p7 <- (Y:[e5] != 0).  On the route it
reads the packet byte 0x7E and silicon's 40000003 1fc80001 .. then falls through (p7 0), so the rule is not
that.  Kit 463's A frame, p all 0, with Y:[e5] = Y:[0x1050] planted to V (row V_<v>).
Read 292 bytes.  Wipe first.

    python3 -I mk481.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import census as C  # noqa: E402
import mk463  # noqa: E402

W0020001912543003 = [0x00200019, 0x12543003, 0x3ECC0330, 0x0A030000]
VALUES = [0x0000, 0x0001, 0x007E, 0x0080, 0x00E2, 0x00FF, 0x0100, 0x0200, 0x0400, 0x0800, 0x1000, 0x7FFF, 0x8000, 0xFFFF, 0x0A05]


def kit(v):
    plant = []
    for k in range(1, 16):
        plant += K.asm(*K.load24(9, v if k == 5 else 0x0A00 + k)) + K.store(9, 0x1000 + 0x10 * k) + [K.NOP]
    w = mk463.xplants(False) + plant + C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP] + W0020001912543003 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("V_%04x" % v, kit(v)) for v in VALUES]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out481"))
