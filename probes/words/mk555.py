"""Five-hundred-and-fifty-fifth round: where packet 1 leaves 0x18C5 .. 0x18D6, and s11 at 0x692 .. 0x69E.

Silicon takes 0x82D's jump to 0x18C5 with p1 set but never reaches 0x18D8 in packet 1, though it does
in packet 0 with x17's same A8 = 1.  0x18C9 jumps + 0x1A (to 0x18E3) on p1 set, so 0x18C5 may leave
p1 set (tst cond 29 on A8, 1521, measured only at A8 = 0x280).  A row whose dump is cut short jumped.
Kit 463's frame A and dump:
  c5_A<V>: 0x18C5 alone, p1 set, A8 = V: 0, 1, 2, 0x7FFF, 0x8000, 0xFFFF.
  c5_n_A<V>: the same from p all 0, V 0, 1.
  c9_p1 / c9_p0: 0x18C9 alone, p1 set / clear.
  cf / d0 / d6: 0x18CF, 0x18D0, 0x18D6 alone; _p1: with p1 set.
And x17 keeps s11 (2) over 0x692 .. 0x69E where silicon has 0 by 0x6A0:
  s_<q>: each word alone, frame A; s_<q>_p: p all 1.
Read 292 bytes.  Wipe first.

    python3 -I mk555.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk545  # noqa: E402
import mk550  # noqa: E402

C5 = [0x23A00032, 0x22780000]
C9 = [0x00000003, 0x00680000, 0x18000000, 0x40180000, 0x00000818, 0x30204000]
REST = (("cf", [0xCAA0010B]), ("d0", [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000]),
        ("d6", [0x80A00010, 0xA80A0000]))
S11 = ((0x692, [0x0005DA93, 0x284CC500]), (0x694, [0x4140024A]), (0x695, [0xC0156410, 0x40140129]), (0x697, [0x40200667]),
       (0x698, [0x00000002, 0x00000000, 0x0000A000, 0x91880000, 0x00004001, 0x00001800]), (0x69E, [0xA0142010, 0x40440274]))


def rows():
    out = [("c5_A%04x" % v, mk545.only(1, mk550.lda(8, v) + C5)) for v in (1, 0, 2, 0x7FFF, 0x8000, 0xFFFF)]
    out += [("c5_n_A%04x" % v, mk463.kit(mk550.lda(8, v) + C5, False, 0)) for v in (0, 1)]
    out += [("c9_p1", mk545.only(1, C9)), ("c9_p0", mk463.kit(C9, False, 0))]
    for n, w in REST:
        out += [(n, mk463.kit(w, False, 0)), (n + "_p1", mk545.only(1, w))]
    for q, w in S11:
        out += [("s_%x" % q, mk463.kit(w, False, 0)), ("s_%x_p" % q, mk463.kit(w, False, 1))]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out555"))
