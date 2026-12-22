"""Five-hundred-and-forty-sixth round: AAC packet 1 from 0x1A2C.

With 0x19F0's p8 set (kit 544) x17 takes 0x19F4 to 0x1A2C and stops at 0x1A2E (60b5396d, ptst p8
with row 001, relation 10: no rule).  Kit 463's frames and dump:
  1a2e_a<i>_b<j>: s7 <- V[i], s4 <- V[j] over frame A, p 0, then 0x1A2E: a >= b by the row, if
    s7 and s4 are its operands.
  1a2e_<f>_<p>: the word alone.
  1f66 / 1f57 / d055 _p<k>, k 1, 2: only p<k> set before 9ca5d6f5 20a38c00, 9ca5d6d5 20a39400 (s5:
    kit 545 has 1 with p clear, 0 with all set) and 9c85d055 20838c00 (s4).
  <q>_A_0, <q>_B_1, <q>_e (s9 <- e1): the image's words from 0x1A2C, branches left out.
Read 292 bytes.  Wipe first.

    python3 -I mk546.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk545  # noqa: E402

V = [0, 5, 0xF, 0xFFFFFB]
PTST = [0x60B5396D]
WORDS = [
    (0x1A2C, [0x40E001EE, 0x00346600]),
    (0x1A2F, [0x4000000E, 0x08748700]),
    (0x1A31, [0x4600000E, 0x78060770]),
    (0x1A33, [0x4600000E, 0x78040660]),
    (0x1A3E, [0x1DBB8391, 0x802F1570]),
    (0x1A42, [0x3FC00012, 0x22080038]),
    (0x1A48, [0x000059C0, 0xC5340008, 0x00030243, 0x00000001, 0x00100000, 0x06000000, 0x0000D002]),
    (0x1A4F, [0x20C5D7EF, 0x20000024]),
    (0x1A55, [0x1C000016, 0x00150008, 0xFC100000]),
    (0x1A58, [0x43A00012, 0x34080000]),
    (0x1A68, [0x1CE293CE, 0x00A40008]),
    (0x1A6C, [0x60082000, 0x8BD2AA06]),
    (0x1A6F, [0x16E29474, 0x42382CD8]),
    (0x1A88, [0xE4D40000, 0x00000003, 0xC0000001, 0x00000000, 0x06000000, 0x0000C002]),
    (0x1A8F, [0x2D25D9CF, 0x20000202]),
    (0x1A94, [0x0045D139, 0x22142000, 0x01C20020, 0x00000000]),
    (0x1A98, [0x2245D10F, 0x20438202]),
    (0x1A9A, [0x2445D0EF, 0x20438202]),
    (0x1A9C, [0x9C45D175, 0x20438C00]),
    (0x1A9E, [0x0045D0B9, 0x48010008, 0x00004202, 0x62510000]),
    (0x1AA2, [0x0045D0D9, 0x48010008, 0x00004202, 0x62518000]),
    (0x1AA6, [0x0045D079, 0x48010008, 0x00004202, 0x62528000]),
    (0x1AAA, [0x0045D099, 0x48010008, 0x00004202, 0x62520000]),
    (0x1AAE, [0x40429E6F, 0x20438064]),
    (0x1AB5, [0x0884C804, 0x20000501, 0x00020000, 0x10000000, 0x00020000, 0x03C40000]),
    (0x1ABB, [0x00064214, 0x884B2008, 0x25E08002]),
    (0x1AC0, [0x88A73804, 0x00C80508, 0x18040000, 0x08080000, 0x00000000, 0x03040000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("1a2e_a%d_b%d" % (i, j), mk463.kit(K.asm(*K.load24(7, a), *K.load24(4, b)) + [K.NOP] + PTST, False, 0))
            for i, a in enumerate(V) for j, b in enumerate(V)]
    rows += [("1a2e_%s_%d" % (f, p), mk463.kit(PTST, f == "B", p)) for f in "AB" for p in (0, 1)]
    rows += [("%s_p%d" % (n, k), mk545.only(k, w)) for n, w in mk545.S5 + [("d055", [0x9C85D055, 0x20838C00])] for k in (1, 2)]
    for q, w in WORDS:
        rows += [("%04x_A_0" % q, mk463.kit(w, False, 0)), ("%04x_B_1" % q, mk463.kit(w, True, 1)),
                 ("%04x_e" % q, mk463.kit(w + [K.NOP] + mk476.E1S9, False, 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out546"))
