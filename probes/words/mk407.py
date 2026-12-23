"""Four-hundred-and-seventh round: is 04000019 00058c00 ..'s p6 an X-side test.

Kit 406: p6 = 1 whatever Y:[e4] (R12) holds, V = 0 included; kit 405 (p6 0) differed in also
presetting X:[0x100k] = 0x700 + 0x10k at every A_k = 0x100k.  1544's family sets p from a zero X
read.  Here EC8 alone, p all 1, e4 = 0x400 with Y:[0x400] = 0x540, gen.py seeds otherwise.
  a_V      A_k = 0x100k (k 1..15), X:[0x100k] = V for k = 0..15.
  z_V      gen.py A seeds, X:[0] = V only (A0 reads 0).
V = 0, 1, 0x800000.  census.py's _a frame.  Read 292 bytes.  Wipe first.

    python3 -I mk407.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0400001900058C00 = [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]


def xput(addr, v):
    return K.asm("lda A1, #%#x" % addr, *K.load24(2, v)) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]


def kit(v, every):
    pre = K.asm("ldi s2, #0x540") + [K.NOP] + K.store(2, 0x400) + [K.NOP]
    pre += sum((xput(0x100 * k, v) for k in range(16)), []) if every else xput(0, v)
    setup = ["lde e4, #0x400"] + (["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)] if every else [])
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + W0400001900058C00 + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for tag, every in (("a", True), ("z", False)):
            for v in (0, 1, 0x800000):
                i += 1
                name = "%s_%x" % (tag, v)
                K.write(out, name, kit(v, every))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out407"))
