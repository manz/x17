"""Four-hundred-and-sixth round: 04000019 00058c00 ..'s p6 test on its loaded word.

04000019 00058c00 .. (x19 04000019 00058c00 00000008 29d20000) loads R12 <- Y:[e4] and writes p6 (1515 has it
set; kit 405 / ck36: cleared).  Loaded word -> p6 over kits 365, 404, 405 and the route: 0x323,
0x191, 0xE971, 0x176C -> 1; 0x540, 0 -> 0.  "word & m != 0" fits for m = 7, 0xF, 0x1F or 0x3F.
Here Y:[0x400] <- V, e4 = 0x400, p all 1, gen.py seeds otherwise; census.py's _a frame.
  v_V      V = 0, 1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x8000.
Read 292 bytes.  Wipe first.

    python3 -I mk406.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0400001900058C00 = [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]
VS = (0, 1, 2, 4, 8, 0x10, 0x20, 0x40, 0x80, 0x8000)


def kit(v):
    pre = K.asm(*K.load24(2, v)) + [K.NOP] + K.store(2, 0x400) + [K.NOP]
    w = pre + C.seeds(False) + K.asm("lde e4, #0x400", *K.p_all(1)) + [K.NOP] + W0400001900058C00 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate(VS, 1):
            name = "v_%x" % v
            K.write(out, name, kit(v))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out406"))
