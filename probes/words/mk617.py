"""Six-hundred-and-seventeenth round: the window grouping loop, a run of words (mk616's words).

80280a87 arms the halt deadline, so a kit cannot run it and dump: here it goes as 40280a87.
  g<c>_<b>    the whole chain in the route's frame, <c> windows, seven grouping bits <b>, registers.
  m<c>_<b>    the same, then the Y cells.
  n<c>_<b>    the same without 80280a87's place taken (a NOP there), registers.
  t<k>_<b>    the chain cut before 00000817 30004008 .. (k = 0), after it (1), after 40e00087 (2), 502e6ca7 (3), 00040450 40174000 (4).
  j_p<k>      00000817 30004008 .. with p<k> alone set (p0: none), then a sled of ldi: which words it jumps over.
  j_e<v>_<p>  the same with e4 = v, p all p.
  f_<r>       1f6009d7 00050400 .., seeds A, register r = 0x0E.
  f_s3_<v>    1f6009d7 00050400 .., s3 = v.
  h_S         80280a87 as 40280a87, seeds S; h0_S as 00280a87.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk617.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk616 as M  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

WORDS = dict(M.CHAIN)
LOOP = WORDS[0x0000081730004008]
SOFT = [0x40280A87]
GROUPS = (0x7F, 0, 0x55, 0x2A, 0x3F, 0x7E, 0x40, 1)


def stream(bits):
    """max_sfb 0xE, the seven bits, then 01 10 ..: a marked rest."""
    head = (0xE << 7 | bits) << 5 | 0b01100
    return head.to_bytes(2, "big") + bytes([0x5A, 0x33]) * 64


def frame(count):
    f = ["lde e%d, #%#x" % (i, v) for i, v in enumerate(M.E, 1)] + ["rimm R%d, #%#x" % (i, v) for i, v in enumerate(M.R, 1)]
    f += ["lda A%d, #%#x" % (i, v) for i, v in enumerate(M.A, 1)]
    w = M.plant() + K.asm(*K.load24(9, count)) + K.store(9, 0x12A5) + [K.NOP] + K.asm(*f)
    for i, v in enumerate(M.S, 1):
        w += K.asm("ldi s%d, #%#x" % (i, v))
    return ENABLE + DELAY + w + K.asm(*K.p_all(0)) + [K.NOP]


def chain(count, arm, last=None, mem=False):
    words = []
    for q, ws in M.CHAIN:
        words += arm if q == 0x80280A87 else ws
        if q == last:
            break
    return frame(count) + words + M.close(M.cells() if mem else C.dump_a()[0])


def sled(setup, p, only=None):
    head = C.seeds(False) + (K.asm(*setup) if setup else []) + K.asm(*K.p_all(p))
    if only:
        head = C.seeds(False) + K.asm(*K.p_all(0)) + K.asm(*K.p_all(1, [i for i in range(1, 16) if i != only]))
    marks = K.asm(*["ldi s%d, #%#x" % (i, 0x700 + i) for i in range(1, 13)])
    return ENABLE + DELAY + head + [K.NOP] + LOOP + marks + M.close(C.dump_a()[0])


def rows():
    out = []
    for c, bits in [(8, b) for b in GROUPS] + [(1, 0x7F), (2, 0x7F), (4, 0x7F), (4, 0)]:
        out += [("g%d_%02x" % (c, bits), chain(c, SOFT), stream(bits)), ("m%d_%02x" % (c, bits), chain(c, SOFT, mem=True), stream(bits))]
    out += [("n8_%02x" % b, chain(8, [K.NOP]), stream(b)) for b in GROUPS[:3]]
    for k, q in enumerate((0x4400040D01, 0x0000081730004008, 0x40E00087, 0x502E6CA7, 0x0004045040174000)):
        out += [("t%d_%02x" % (k, b), chain(8, SOFT, q), stream(b)) for b in (0x7F, 0)]
    out += [("j_p%d" % k, sled((), 0, k), PAT) for k in range(0, 9)]
    out += [("j_e%x_%d" % (v, p), sled(("lde e4, #%#x" % v,), p), PAT) for v in (0, 1, 2, 0x8000) for p in (0, 1)]
    q = WORDS[0x1F6009D700050400]
    for r in ("s1", "s2", "s3", "s4", "e2", "e4", "e5", "e6", "R3", "R5", "R6", "A1", "A3", "A5"):
        op = {"s": "ldi", "e": "lde", "R": "rimm", "A": "lda"}[r[0]]
        out.append(("f_" + r, M.single(q, False, 0, ("%s %s, #0xe" % (op, r),)), PAT))
    out += [("f_s3_%x" % v, M.single(q, False, 0, K.load24(3, v)), PAT) for v in (0, 0xF, 0x10, 0x11, 0x33, 0x34, 0x40, 0x7FFF, 0x8000)]
    out += [("%s_%s" % (n, s), M.single(w, s == "B", 0), PAT) for n, w in (("h", SOFT), ("h0", [0x00280A87])) for s in "AB"]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, data) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(data)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out617"))
