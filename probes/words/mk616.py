"""Six-hundred-and-sixteenth round: the short window header, a run of words.

00000016 01000040 .. jumps to 18952416 03304501 .., which reads a 4-bit max_sfb and seven grouping bits; x17 never went there.
  <q>_S_P     one word, seeds S (A, B), p all P.
  <q>_<b>     a word that reads the stream, p 0, the stream all bytes b.
  1f76_r<v>   04000019 00044400 .. with R2 = v, p 0.
  1f7f_p<k>   00000016 01000040 .. with p<k> alone set: it jumps away on its predicate.
  c<n>_<i>    the first n words of 18952416 03304501 .. to 40000005 in the route's frame, stream STREAMS[i].
  c<n>m_<i>   the same, then the Y cells in place of the registers.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk616.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

CHAIN = [
    (0x1895241603304501, [0x18952416, 0x03304501, 0x60002000]),
    (0x0C22485044160000, [0x0C224850, 0x44160000]),
    (0x1A40002C, [0x1A40002C]),
    (0x1F6009D700050400, [0x1F6009D7, 0x00050400, 0x46000006]),
    (0x04008808, [0x04008808]),
    (0x4C2000A7, [0x4C2000A7]),
    (0x401444104014014D, [0x40144410, 0x4014014D]),
    (0x80280A87, [0x80280A87]),
    (0x402008A7, [0x402008A7]),
    (0x4400040D01, [0x4400040D]),
    (0x0000081730004008, [0x00000817, 0x30004008, 0x4001C400]),
    (0x40E00087, [0x40E00087]),
    (0x502E6CA7, [0x502E6CA7]),
    (0x0004045040174000, [0x00040450, 0x40174000]),
    (0x46DFFF0B, [0x46DFFF0B]),
    (0x482400C7, [0x482400C7]),
    (0x40000005151, [0x40000005]),
]
JUMPS = (0x04008808, 0x46DFFF0B)
READERS = (0x1895241603304501, 0x4400040D01)
FLAG = [0x04000019, 0x00044400, 0x00000008, 0x27B00000]
JUMP = [0x00000016, 0x01000040, 0x20008A1C]
STREAMS = [bytes([0xEF, 0xEF, 0xF0, 0x2E]) * 64, bytes(256), b"\xff" * 256, bytes([0xE5, 0x5A, 0xA5, 0x5A]) * 64, bytes([0x15, 0x33]) * 128]
E = [0x14F7, 0x13C2, 0x13BF, 0, 0x14EC, 0x2A, 0, 0, 0, 0, 0xC, 0xFFFF, 0, 0xD, 0]
R = [0, 0, 1, 0x18, 0xC00, 0, 0xC, 0x1451, 0x38, 0, 0, 4, 2, 0, 0x26]
A = [0x1498, 0x144E, 0x118D, 1, 0xCFF, 0xA7F, 0xF01, 0x14AB, 0x1461, 0x440, 0, 0, 1, 0x1460, 1]
S = [0, 0, 1, 4, 0, 0, 0, 1, 0, 0, 2, 0, 0, 0, 0]
CELLS = [*range(0x14D0, 0x14E0), *range(0x13BC, 0x13C8), *range(0x12A0, 0x12AC), *range(0x14EA, 0x14F0), *range(0x1494, 0x149C)]


def plant():
    """Every cell read back holds its own mark, so that a store shows."""
    out = []
    for a in CELLS:
        out += K.asm(*K.load24(9, 0x4000 | a)) + K.store(9, a) + [K.NOP]
    return out


def close(body):
    return [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def single(words, shift, p, extra=()):
    head = C.seeds(shift) + (K.asm(*extra) if extra else [])
    return ENABLE + DELAY + head + K.asm(*K.p_all(p)) + [K.NOP] + words + close(C.dump_a()[0])


def one_p(k):
    skip = [i for i in range(1, 16) if i != k]
    return ENABLE + DELAY + C.seeds(False) + K.asm(*K.p_all(0)) + K.asm(*K.p_all(1, skip)) + [K.NOP] + JUMP + close(C.dump_a()[0])


def cells():
    body = []
    for i, a in enumerate(CELLS):
        body += K.asm("lde e1, #%#x" % a) + [K.NOP] + K.asm("ldy.r s0, e1, R1") + [K.NOP] * 3 + K.out_r(1, i)
    return body + C.marker(len(CELLS))


def chain(n, mem):
    f = ["lde e%d, #%#x" % (i, v) for i, v in enumerate(E, 1)] + ["rimm R%d, #%#x" % (i, v) for i, v in enumerate(R, 1)]
    f += ["lda A%d, #%#x" % (i, v) for i, v in enumerate(A, 1)]
    w = plant() + K.asm(*f)
    for i, v in enumerate(S, 1):
        w += K.asm("ldi s%d, #%#x" % (i, v))
    words = [x for _, ws in CHAIN[:n] for x in ws]
    return ENABLE + DELAY + w + K.asm(*K.p_all(0)) + [K.NOP] + words + close(cells() if mem else C.dump_a()[0])


def rows():
    out = []
    for q, w in CHAIN[:-1]:
        if q in READERS:
            out += [("%04x_%02x" % (q, b), single(w, False, 0), bytes([b]) * 256) for b in (0, 0x55, 0xAA, 0xFF)]
        if q not in JUMPS:
            out += [("%04x_%s_%d" % (q, s, p), single(w, s == "B", p), PAT) for s in "AB" for p in (0, 1)]
    out += [("0400001900044400_r%d" % i, single(FLAG, False, 0, ("rimm R2, #%#x" % v,)), PAT) for i, v in enumerate((0, 1, 2, 0x7FFF, 0x8000, 0xFFFF))]
    out += [("0000001601000040_p%d" % k, one_p(k), PAT) for k in range(1, 16)]
    for n in (1, 2, 3, 4, 7, 9, len(CHAIN)):
        out += [("c%d_%d" % (n, i), chain(n, False), s) for i, s in enumerate(STREAMS)]
    out += [("c%dm_%d" % (len(CHAIN), i), chain(len(CHAIN), True), s) for i, s in enumerate(STREAMS)]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, stream) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out616"))
