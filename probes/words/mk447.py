"""Four-hundred-and-forty-seventh round: 1537's x16 jumps, one in the other's second slot.

Kit 446: a br in a taken br's first or second slot is queued (the first target runs for the
second's slots).  1537 read 800217b6 01180020 .. (x16 800217b6 01180020 80004400, +0x22 on p6) with 800216b6 01180020 ..
(+6) in its second slot as a cancel, from ck21; 4c021626 / 00400030 26380000 (the first target) repeat 4c021626 /
00400010 26380000's lde / ldi2.st but for one immediate, so that read is open.  Here the same x16 words, with
S2[21:9] set to the layout's offsets, from p all 1, gen.py's seeds, markers ldi sK, #q:
  q0..2   J1 -> q20           q3      marker s3 (slot 1)
  q4..6   J2 -> q10 (slot 2)  q7..9   markers s7, s8, s9
  q10..12 markers s10..s12    q13 br -> D, q14 / q15 markers s1 (#14), s15
  q16..19 nops                q20..22 markers s2, s4, s5, q23 br -> D, q24 marker s6
Queued: s3, s2, s4, s10..s12, s1, s15.  Cancel (x17): s3, s7, s8, s10..s12, s1, s15.
Read 292 bytes.  Wipe first.

    python3 -I mk447.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402


def x16j(head, off):
    return [head, 0x01180020, 0x80000000 | (off << 9)]


def br(n):
    return 0x04000008 | (n << 11)


def mark(k, v):
    return K.asm("ldi s%d, #%d" % (k, v))[0]


def kit():
    w = C.seeds(False) + K.asm(*K.p_all(1)) + [K.NOP]
    for k in range(2, 16):
        if k != 13:
            w += K.asm("ldi s%d, #0" % k)
    w += [K.NOP]
    body = x16j(0x800217B6, 20) + [mark(3, 3)] + x16j(0x800216B6, 6)
    body += [mark(7, 7), mark(8, 8), mark(9, 9), mark(10, 10), mark(11, 11), mark(12, 12), br(25 - 13),
             mark(1, 14), mark(15, 15)] + [K.NOP] * 4
    body += [mark(2, 20), mark(4, 21), mark(5, 22), br(25 - 23), mark(6, 24)]
    assert len(body) == 25
    dump, _ = C.dump_a()
    return w + body + dump + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "x16", kit())
    with open(os.path.join(out, "INDEX"), "w") as f:
        f.write("1 x16 one 292\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out447"))
