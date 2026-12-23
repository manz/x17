"""Three-hundred-and-ninety-fourth round: what 00400018 19c28000 .. leaves that 00000162 00000000 ..'s p2 reads.

Kit 393: CA2 -> CA6 and CA2 nop CA6 set p2, CA6 alone (any e7) and C9E -> CA6 do not.  00400018 19c28000 ..
(00400018 19c28000 0002a500 0e003800) writes e7 <- e7 + R7 and s2 <- X:[A5].  census.py's _a
frame, gen.py seeds (e7 0x1070, A5 0x250), p all 0.
  r7_V        R7 <- V - 0x1070, so CA2's e7 = V (0, 1, 2, 0x8000, 0xFFFF, 0x4078), then CA6.
  lde         CA2, lde e7 <- 0, CA6.
  xv_V        X:[0x250] <- V (0, 1, 0x91, 0x800000), then CA2, CA6.
Read 292 bytes.  Wipe first.

    python3 -I mk394.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0040001819C28000 = [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800]
W00000162000000000004400038000000 = [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC]


def kit(words, extra=(), pre=()):
    w = list(pre) + C.seeds(False) + K.asm(*extra, *K.p_all(0)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def xstore(v):
    return K.asm(*K.load24(2, v), "lda A1, #0x250", "stx A1, s2") + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("r7_%x" % v, W0040001819C28000 + W00000162000000000004400038000000, ("rimm R7, #%#x" % ((v - 0x1070) & 0xFFFF),), ()) for v in (0, 1, 2, 0x8000, 0xFFFF, 0x4078)]
    rows.append(("lde", W0040001819C28000 + K.asm("lde e7, #0x0") + W00000162000000000004400038000000, (), ()))
    rows += [("xv_%x" % v, W0040001819C28000 + W00000162000000000004400038000000, (), xstore(v)) for v in (0, 1, 0x91, 0x800000)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, extra, pre) in enumerate(rows, 1):
            K.write(out, name, kit(words, extra, pre))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out394"))
