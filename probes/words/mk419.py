"""Four-hundred-and-nineteenth round: what makes 08856819 00004502 .. write p7.

08856819 00004502 .. (x19 08856819 00004502 b801f103 89d20001) wrote p7 <- 0 in kits 365 / 404 from p all 0 and
all 1 (1556); on the route silicon leaves p7 = 1 after it (ck43, ck37 ee2n1), where x17 reads
X:[0] through it.  Guess: p7 <- (its X read == 0), as 1544's x02.  census.py's _a frame, gen.py
seeds, then A_k = 0x100k (k = 1 .. 15), p all 0:
  nz        X:[0x100k] = 0x700 + 0x10k for every k
  z         X:[0x100k] = 0 for every k
  z_K       X:[0x100K] = 0, the others 0x700 + 0x10k: the zero row names the A it reads
Read 292 bytes.  Wipe first.

    python3 -I mk419.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0885681900004502 = [0x08856819, 0x00004502, 0xB801F103, 0x89D20001]


def kit(zero):
    pre = []
    for k in range(1, 16):
        v = 0 if k in zero else 0x700 + 0x10 * k
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%#x" % v) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    setup = K.asm(*["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)], *K.p_all(0))
    body, _ = C.dump_a()
    return pre + C.seeds(False) + setup + [K.NOP] + W0885681900004502 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("nz", kit(())), ("z", kit(range(1, 16)))]
    rows += [("z_%d" % k, kit((k,))) for k in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out419"))
