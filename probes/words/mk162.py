"""Hundred-and-sixty-second round: what 1356's 40600034 4a000010 does with its stream bit (1389).

x17 (1356, mk128 on an FF stream) reads one bit into s3 and sets p1.  In the AAC program at 0x1F8A
silicon set p1 but left s3 = 1 where the bit at the cursor (18) was 0.
Each file: mk128's stream enable, seeds (s1 0x123, s3 0x323, e1 0x1010, e2 0x1020), p all 0 then
p1 = P; the word right after the enable (cursor 0); two nops; x03.tap0 s11, #13 (mk128's cursor
probe: the next bits after the word); slots 0..5 = s3, s1, e1, e2, p1, s11.  Read 24 bytes.
  zero_p0 / zero_p1   stream all 00
  one_p0 / one_p1     stream all FF
  pat_p0              stream 6a c3 5e 91 repeated: s11 shows where the cursor stopped

    python3 -I mk162.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

ENABLE = K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]
WORD = [0x40600034, 0x4A000010]
PAT = bytes([0x6A, 0xC3, 0x5E, 0x91])
CASES = (("zero_p0", b"\x00", 0), ("zero_p1", b"\x00", 1), ("one_p0", b"\xff", 0), ("one_p1", b"\xff", 1),
         ("pat_p0", PAT, 0))


def kit(p1):
    w = ENABLE + K.seeds() + K.asm(*K.p_all(0), *(["x18.pset p1"] if p1 else [])) + [K.NOP, K.NOP]
    w += WORD + [K.NOP, K.NOP] + K.asm("x03.tap0 s11, #13, s0, s0, s0") + [K.NOP, K.NOP]
    # e1 first (every out_s reloads it), through s9.
    w += [(0x2D25D9CF & ~(0xF << 21)) | 9 << 21, 0x20000004 | 1 << 5, K.NOP] + K.out_s(9, 2)
    w += K.out_s(3, 0) + K.out_s(1, 1) + K.out_s(11, 5)
    return w + K.out_e(2, 3) + K.out_p(1, 4)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, unit, p1) in enumerate(CASES, 1):
            K.write(out, name, kit(p1))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(unit * (256 // len(unit)))
            f.write("%d %s one 24\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out162"))
