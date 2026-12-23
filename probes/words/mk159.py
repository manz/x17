"""Hundred-and-fifty-ninth round: where the st.sel pairs at 20029e8f 20658001 / 20029eaf 20b38001 store (1384).

20029e8f 20658001 20029e8f 20658001 (st.sel Y:0x14F4, second: s3 at e2) and 20029eaf 20b38001 20029eaf 20b38001 (Y:0x14F5,
s5 at e9).  x17 stores Y:[e<w[20:17]>] <- s<w[24:21]> and writes e0 = e1 <- the head address; in the
program silicon left e1 0 and put 20029eaf 20b38001's value at Y:0x14F4, the previous head's address.
W3 is a third pair: head Y:0x14F6, second s7 at e9 (20029ecf 20f38001).
Each file: seeds (s3 0x323, s5 0x523, s7 0x723; e2 0x1020, e9 0x1090); Y zeroed at every peek
cell below, the sentinel Y:0x1500 last (each zeroing store is lde e1 + the st.wr pair, so the last one
leaves e1 = 0x1500); lde e1, #0x1234, two nops; the words; three nops; slots
0..5 = e1, e2, e9, s3, s5, s7.  Read 24 bytes, then peek Y at
0, 0x1020, 0x1090, 0x1234, 0x14F4, 0x14F5, 0x14F6, 0x1500.
  w1        20029e8f 20658001 alone
  w2        20029eaf 20b38001 alone
  w12       20029e8f 20658001, 20029eaf 20b38001
  w12_gap   20029e8f 20658001, three nops, 20029eaf 20b38001 (a pipeline step or a latch)
  w123      20029e8f 20658001, 20029eaf 20b38001, W3

    python3 -I mk159.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W1 = [0x20029E8F, 0x20658001]
W2 = [0x20029EAF, 0x20B38001]
W3 = [0x20029ECF, 0x20F38001]
PEEK = (0, 0x1020, 0x1090, 0x1234, 0x14F4, 0x14F5, 0x14F6, 0x1500)
CASES = (("w1", W1), ("w2", W2), ("w12", W1 + W2), ("w12_gap", W1 + [K.NOP] * 3 + W2), ("w123", W1 + W2 + W3))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def zero_y():
    w = []
    for a in PEEK:  # 0x1500 last: the sentinel a store one behind would land on
        w += K.store(0, a) + [K.NOP]
    return w


def kit(body):
    w = K.seeds() + zero_y() + K.asm("lde e1, #0x1234") + [K.NOP, K.NOP]
    w += body + [K.NOP, K.NOP, K.NOP]
    # e1 first (every out_s reloads it), then e2 / e9 through s9, which the s reads skip.
    w += copy_e(1, 9) + K.out_s(9, 0)
    w += K.out_s(3, 3) + K.out_s(5, 4) + K.out_s(7, 5)
    return w + K.out_e(2, 1) + K.out_e(9, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body) in enumerate(CASES, 1):
            K.write(out, name, kit(body))
            f.write("%d %s one 24\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out159"))
