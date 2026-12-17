"""Twenty-first round: what the stopx does to e1, and why kits holding 0014c210 40180008 store nothing.

mk20: after x17.stopx (001fbff7 31308000 a0000002, head imm 0xFDFF) the decoder's st1 Y:[e1] <- s1 in
its shadow did not store at the old e1, while an st1 through e2 did.  If the stop sets e1 <- 0xFDFF
the st1 lands at Y:0xFDFF (host 0x2203FFFE in the stock table).
  stopx_e1   e1 = 0x700, s1 = 0x800, Y:0x700 and Y:0xFDFF seeded 0x5A5A; the stopx, then st1
             Y:[e1] <- s1.  Read Y:0x700 (dump) and peek 0x2203FFFE after the run.
  stopx_e1c  the same with s1 = 0x1234 stored by the stop and s1 = 0x0800 by the st1 (ldi in the
             first shadow slot): tells the stop's store from the st1's at either address.
mk18, mk19 and mk20's files with 0014c210 40180008 in them stored nothing at all, not even their
markers before the word.  Here a marker is stored first (Y:0x700 = 0x1111) and then:
  w_after    the program halts; the word sits 16 syllables after the halt, never executed
  w_head     the word with its second replaced by a fall-through (40180001): its head ALU only
  w_second   head 00000010 with the word's second 40180008: the branch only
  w_exact    the word itself, then Y:0x702 = 0x2222 at the fall-through and at q + 0x20
Read 8 bytes each.

    python3 -I mk21.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

STOPX = [0x001FBFF7, 0x31308000, 0xA0000002]
ST1_S1E1 = [0x40400628]


def seed(addrs, v=0x5A5A):
    w = K.asm("ldi s9, #%#x" % v)
    for a in addrs:
        w += K.store(9, a) + [K.NOP]
    return w


def stopx(split):
    w = K.seeds() + seed((0x700, 0x701, 0x702, 0x703, 0xFDFF))
    w += K.asm("ldi s1, #%#x" % (0x1234 if split else 0x800), "lde e1, #0x700") + [K.NOP, K.NOP]
    w += STOPX + (K.asm("ldi s1, #0x800") if split else []) + ST1_S1E1 + [K.NOP] * 8
    return K.program(w)


def word_file(word, after=False):
    w = K.seeds() + seed((0x701, 0x702, 0x703)) + K.asm("ldi s9, #0x1111") + K.store(9, 0x700) + [K.NOP]
    if after:
        return K.program(w + K.asm("x17.halt") + [K.NOP] * 16 + word + [K.NOP] * 4)
    at = len(w) + 2
    w += [K.NOP, K.NOP] + word + [K.NOP, K.NOP]
    w += K.asm("ldi s9, #0x2222") + K.store(9, 0x702) + [K.NOP]
    w += [K.NOP] * (at + 0x20 - len(w))
    return K.program(w + K.asm("ldi s9, #0x2222") + K.store(9, 0x702) + [K.NOP])


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("stopx_e1", stopx(False)), ("stopx_e1c", stopx(True)),
             ("w_after", word_file([0x0014C210, 0x40180008], True)),
             ("w_head", word_file([0x0014C210, 0x40180001])),
             ("w_second", word_file([0x00000010, 0x40180008])),
             ("w_exact", word_file([0x0014C210, 0x40180008]))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, data) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 8%s\n" % (i, name, " peek 0x2203FFFE" if name.startswith("stopx") else ""))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out21"))
