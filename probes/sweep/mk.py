"""Sweep: one bundle under test per file, run from the seeded state, then every register dumped.

Input: a list of bundles, one a line: `name hex hex ...` (# starts a comment).  Each becomes
name.bin: kitlib seeds, two nops, the bundle, two nops, the dump, halt.  A refused bundle is
paired with the known one it differs from, so the two dumps give what the changed bits do.

Dump (kitlib result slots, Y:0x700 + 2 slot = bits 15:0, 0x701 + 2 slot = bits 23:8):
  0..11 s1..s12, 12 s15 (holds e1, copied first), 13 s13 and 14 s14 (bits 15:0 only, both
  halfwords alike), 15..28 e2..e15, 29..43 R1..R15, 44..58 A1..A15, 59..73 p1..p15.
  74 marker: 2fa00012 2c080000 before the bundle, 0x600D once the dump ends; 75 the file's index, so a
  readback left over from an earlier file shows.
A file that wedges or reads back the seeds says as much as one that changes them.

    python3 -I mk.py LIST [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

NAMES = (["s%d" % k for k in range(1, 13)] + ["e1", "s13", "s14"] + ["e%d" % k for k in range(2, 16)]
         + ["R%d" % k for k in range(1, 16)] + ["A%d" % k for k in range(1, 16)]
         + ["p%d" % k for k in range(1, 16)])
MARK, INDEX = len(NAMES), len(NAMES) + 1
SLOTS = len(NAMES) + 2


def mark(slot, v):
    """Y:0x700 + 2 slot (both halfwords) <- v, s15 as scratch."""
    w = K.asm("ldi s15, #%#x" % v)
    return w + K.store(15, K.YOUT + 2 * slot) + K.store(15, K.YOUT + 2 * slot + 1) + [K.NOP]


def dump(with_a=True):
    """with_a=False leaves out the A copies, which x17 does not run (to check the rest there)."""
    w = [0x2DE5D9CF, 0x20000024, K.NOP]                     # s15 <- e1 (forms/gen.py's dump)
    slot = NAMES.index
    for k in (13, 14):
        w += K.store(k, K.YOUT + 2 * slot("s%d" % k)) + [K.NOP]
        w += K.store(k, K.YOUT + 2 * slot("s%d" % k) + 1) + [K.NOP]
    for k in range(1, 13):
        w += K.out_s(k, slot("s%d" % k))
    w += K.out_s(15, slot("e1"))
    for k in range(2, 16):
        w += K.out_e(k, slot("e%d" % k))
    for k in range(1, 16):                                  # R before A: out_a goes through R6
        w += K.out_r(k, slot("R%d" % k))
    for k in range(1, 16) if with_a else ():                # A before p: out_p writes A13
        w += K.out_a(k, slot("A%d" % k))
    for k in range(1, 16):
        w += K.out_p(k, slot("p%d" % k))
    return w + mark(MARK, 0x600D)


def probe(bundle, tail, index=0):
    return (mark(INDEX, index) + mark(MARK, 0xBAD) + K.seeds() + [K.NOP, K.NOP] + list(bundle)
            + [K.NOP, K.NOP] + tail)


def bundles(path):
    for line in open(path):
        line = line.split("#")[0].split()
        if line:
            yield line[0], [int(x, 16) for x in line[1:]]


def main(path, out):
    os.makedirs(out, exist_ok=True)
    tail = dump()
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b) in enumerate(bundles(path), 1):
            K.write(out, name, probe(b, tail, i))
            f.write("%d %s %s\n" % (i, name, " ".join("%08x" % x for x in b)))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
