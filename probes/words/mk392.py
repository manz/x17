"""Three-hundred-and-ninety-second round: where the route sets p2 after 00000162 00000000 ...

Kit 391: seq C9E CA2 CA6 CAC CAE CB0 CB2 ends with p2 = 1; CA6 CAC CAE and each word alone do
not.  9c04e955 2200298b 9c04e955 2200298b is x15pt with p1 <- p1 AND p5 (fact 921's field S[28:25]); 0bcd20b2 23b80068
sets p1, 0bc000d2 2af80388 p5.  census.py's _a frame, gen.py seeds.
  cb0_AB       9c04e955 2200298b alone, p all 0 then p1 <- A, p5 <- B: p2 = A AND B would name a second dest.
  seq_N_P      route words in order, p all P:
                 5 CA6 CAC CAE CB0        6 C9E CA2 CA6        7 C9E CA2 CA6 CAC CAE CB0
Read 292 bytes.  Wipe first.

    python3 -I mk392.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W = {
    0x00028A3866740000: [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380],
    0x0040001819C28000: [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800],
    0x00000162000000000004400038000000: [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC],
    0x0BCD20B223B80068: [0x0BCD20B2, 0x23B80068],
    0x0BC000D22AF80388: [0x0BC000D2, 0x2AF80388],
    0x9C04E9552200298B: [0x9C04E955, 0x2200298B],
}
SEQ = {5: (0x00000162000000000004400038000000, 0x0BCD20B223B80068, 0x0BC000D22AF80388, 0x9C04E9552200298B), 6: (0x00028A3866740000, 0x0040001819C28000, 0x00000162000000000004400038000000), 7: (0x00028A3866740000, 0x0040001819C28000, 0x00000162000000000004400038000000, 0x0BCD20B223B80068, 0x0BC000D22AF80388, 0x9C04E9552200298B)}


def kit(words, plines):
    w = C.seeds(False) + K.asm(*plines) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for a in (0, 1):
        for b in (0, 1):
            pl = K.p_all(0) + (["x18.pset p1"] if a else []) + (["x18.pset p5"] if b else [])
            rows.append(("cb0_%d%d" % (a, b), W[0x9C04E9552200298B], pl))
    for n, s in SEQ.items():
        for p in (0, 1):
            rows.append(("seq_%d_%d" % (n, p), [x for q in s for x in W[q]], K.p_all(p)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, pl) in enumerate(rows, 1):
            K.write(out, name, kit(words, pl))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out392"))
