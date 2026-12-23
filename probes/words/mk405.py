"""Four-hundred-and-fifth round: what clears p6 in a run of words.

ck33-ck35: p6 is 1 at a014c810 4014013b and 0 at 98851016 00000530 .. on silicon's run-2 path (x17 keeps 1), and 00000003 07880000 ..
jumps on p6 (1500): silicon falls through there, x17 jumps to 00007ff6 01180032 ...  Kit 404 ran these words
alone from p all 1 with gen.py / shifted seeds and none cleared p6, so its writer depends on a
value: here kit 402's presets (Y:[0x100k] <- 0x500 + 0x10k, X:[0x100k] <- 0x700 + 0x10k,
e_k = A_k = 0x100k) and p all 1, R_k = R.  census.py's _a frame.
  QQQQ_R    the word at 0xQQQQ alone, R_k = R (0, 0x100).
Read 292 bytes.  Wipe first.

    python3 -I mk405.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = [
    (0xA014C8104014013B, [0xA014C810, 0x4014013B]),
    (0x109468904016010B, [0x10946890, 0x4016010B]),
    (0x1200000C01, [0x1200000C]),
    (0x0400001900058C00, [0x04000019, 0x00058C00, 0x00000008, 0x29D20000]),
    (0x609E101700000D32, [0x609E1017, 0x00000D32, 0x6001E004]),
    (0x8192208B, [0x8192208B]),
    (0xC014C810401402A6, [0xC014C810, 0x401402A6]),
    (0x42E00027, [0x42E00027]),
    (0x9885101600000530, [0x98851016, 0x00000530, 0x60032000]),
]


def kit(words, r):
    pre = []
    for k in range(16):
        pre += K.asm("ldi s2, #%d" % (0x500 + 0x10 * k)) + [K.NOP] + K.store(2, 0x100 * k) + [K.NOP]
        pre += K.asm("lda A1, #%#x" % (0x100 * k), "ldi s2, #%d" % (0x700 + 0x10 * k)) + [K.NOP]
        pre += K.asm("stx A1, s2") + [K.NOP]
    setup = ["lde e%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["lda A%d, #%#x" % (k, 0x100 * k) for k in range(1, 16)]
    setup += ["rimm R%d, #%#x" % (k, r) for k in range(1, 16)]
    w = pre + C.seeds(False) + K.asm(*setup, *K.p_all(1)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, words in WORDS:
            for r in (0, 0x100):
                i += 1
                name = "%04x_%x" % (q, r)
                K.write(out, name, kit(words, r))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out405"))
