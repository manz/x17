"""Four-hundred-and-forty-sixth round: a taken br in a taken br's first or second delay slot.

0c003808 (br p3 +7) has 0c001808 (br p3 +3) in its first slot; x17 cancels the first jump (1537,
measured with the second jump in the second slot) and runs 44025506 / cb00006b, where ck52's s8 says
silicon did not.  Markers (ldi sK, #K) show which bundles ran, from p all 1 and gen.py's seeds:
  q0       br #1 -> q10
  q1 / q2  br #1 -> q4 (slot1: at q1, q2 a marker; slot2: q1 a marker, at q2)
  q3 .. q6 markers s3 .. s6
  q7       br #1 -> D, q8 / q9 markers s8, s9 (its slots)
  q10..q12 markers s10 .. s12, then D (census.py's _a dump)
x17 (cancel): s4 .. s6, no s10.  Both live, first then second: s10, s11, then s4 ..  First only:
s10 .. s12, no s4.
Read 292 bytes.  Wipe first.

    python3 -I mk446.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402


def br(n):
    return 0x04000008 | (n << 11)


def mark(k):
    return K.asm("ldi s%d, #%d" % (k, k))[0]


def kit(slot):
    w = C.seeds(False) + K.asm(*K.p_all(1)) + [K.NOP]
    for k in range(2, 13):
        w += K.asm("ldi s%d, #0" % k)
    w += [K.NOP]
    second = 1 if slot == 1 else 2
    body = []
    for q in range(13):
        if q == 0:
            body.append(br(10))
        elif q == second:
            body.append(br(4 - q))
        elif q == 7:
            body.append(br(13 - 7))
        else:
            body.append(mark(q))
    dump, _ = C.dump_a()
    return w + body + dump + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, slot in enumerate((1, 2), 1):
            name = "slot%d" % slot
            K.write(out, name, kit(slot))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out446"))
