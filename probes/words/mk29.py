"""Twenty-ninth round: where a bcc with wide delay slots lands.

mk27: a decoder loop's bcc p10 #0x1FD (ca0101d0 000501fd, head bit 30 set) with a 4-syllable and a
1-syllable bundle in its delay slots branched back past the bundle x17 lands on (q - 11).  Here 16
one-syllable `alu s10, s10, s13, #14` (s13 = 1) precede the bcc; p10 is set, the delay slots
clear it (x18.pclr p10, 4 syllables) and hold a nop, so the bcc is taken once.  s10 then counts
16 + (q - L) for a landing at L, and the run falls through to the readout (slot 0 = s10).
  land_h1    the bcc as is (x17's rule: L = q - 11, s10 = 27; counted from after the delay
             slots: L = q - 9, s10 = 25)
  land_h0    head bit 30 cleared (8a0101d0)
  land_n1    delay slots two one-syllable bundles (nop, nop) with p10 cleared before the bcc by
             an x18.pclr ahead of the sled: not taken, s10 = 16 (control)
Read 4 bytes.

    python3 -I mk29.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

PCLR10 = K.asm("x18.pclr p10")


def file(head, taken=True):
    w = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0")
    w += K.asm("x18.pset p10" if taken else "x18.pclr p10") + [K.NOP, K.NOP]
    w += K.asm(*["alu s10, s10, s13, #14"] * 16)
    w += [head, 0x000501FD] + (PCLR10 + [K.NOP] if taken else [K.NOP, K.NOP])
    return K.program(w + [K.NOP, K.NOP] + K.out_s(10, 0))


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("land_h1", file(0xCA0101D0)), ("land_h0", file(0x8A0101D0)), ("land_n1", file(0xCA0101D0, False))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, data) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out29"))
