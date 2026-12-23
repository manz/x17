"""Five-hundred-and-fifty-fourth round: 00000003 00300120 .. / 190281e3 00180118 .. load s6 from Y, and the loop with packet 1's p.

Kit 553: 00000003 00300120 .. left s6 = 0x0A03, the kit's plant at Y:[old e3]; 1402 / 1403 read 0 over zeroed Y.
Its route rows never dumped: p9 set needs 1e000019 500d0603 .. after the loop (1411), so the words run together
here.  Kit 463's frame A and dump:
  a16_<v> / a1c_<v>: the word alone, p all 0, Y at old e3 (0x1030) / old e4 (0x1040) as named:
    pos (kit's 0x0A03 / 0x0A04), n3 (0x8123 at e3), n4 (0x8456 at e4).
  seq_<p>_<E>: Y:[0x2A70 + i] = 0x1100 + i (i < 0x40), e3 0x2A70, e4 E, A6 0x480, p set, then 00000003 00300120 ..,
    190281e3 00180118 .., 990281e3 a0000119 .., 1e000019 500d0603 .., 4036300a, 86000019 00061214 ...  prog: 1411's p with p9; route: packet 1's p (p11, p15 too);
    n11 / n15: route without that one.  E 5, 0x20.
  neg_5: seq_route_5 with Y 0x8100 + i.
Read 292 bytes.  Wipe first.

    python3 -I mk554.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk187 import PROG_P, W_0000000300300120, W_190281E300180118, W_990281E3A0000119  # noqa: E402
from mk191 import half  # noqa: E402
from mk192 import W_1E000019500D0603, W_4036300A, W_8600001900061214  # noqa: E402
from mk553 import ROUTE  # noqa: E402

SEQ = W_0000000300300120 + W_190281E300180118 + W_990281E3A0000119 + W_1E000019500D0603 + W_4036300A + W_8600001900061214


def alone(word, cells):
    plant = [w for a, v in cells for w in K.asm(*K.load24(9, v)) + K.store(9, a) + [K.NOP]]
    return mk463.kit(plant + K.asm("ldi s9, #0x923") + [K.NOP] * 2 + word, False, 0)


def seq(ps, e4, base):
    plant = [w for i in range(0x40) for w in half(0x2A70 + i, base + i)]
    pre = K.asm("lda A6, #0x480", "lde e3, #0x2a70", "lde e4, #%#x" % e4, *["x18.pset p%d" % k for k in ps])
    return plant + mk463.kit(pre + [K.NOP] * 4 + SEQ, False, 0)


def rows():
    out = []
    for n, w in (("0000000300300120", W_0000000300300120), ("190281e300180118", W_190281E300180118)):
        out += [(n + "_pos", alone(w, [])), (n + "_n3", alone(w, [(0x1030, 0x8123)])), (n + "_n4", alone(w, [(0x1040, 0x8456)]))]
    sets = (("route", ROUTE), ("prog", PROG_P + (9,)), ("n11", tuple(k for k in ROUTE if k != 11)), ("n15", tuple(k for k in ROUTE if k != 15)))
    out += [("seq_%s_%x" % (n, e), seq(p, e, 0x1100)) for n, p in sets for e in (5, 0x20)]
    return out + [("neg_5", seq(ROUTE, 5, 0x8100))]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out554"))
