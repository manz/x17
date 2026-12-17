"""Is x0e an `alu d, a, b, #code` plus an `ldi h, #imm` in one 2-syllable bundle, for every code?

x0e (fact 221) is measured at code 0x0E (add) and 0x10 (sub), m = 0, mux 1 (head <- #imm) and
mux 7 (own-psel-imm / -sub / -r).  Here each file is one code (0x23 skipped: another form) at
m = 0, mux 1, and five 24-bit operand pairs (s1 = a, s2 = b, loaded wide).  Per pair i:
  x0e s7, #0x1a5, #code, s5, s1, s2, #0, #1, #0   -> slot 3i     (S[18] = 0)
  x0e s8, #0x1a5, #code, s9, s1, s2, #0, #1, #1   -> slot 3i + 1 (S[18] = 1), s9's value
  alu s6, s1, s2, #code                           -> slot 3i + 2
then s7 and s8 (both should be 0x1A5) in slots 15 and 16.  Read 68 bytes.

    python3 -I mk.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

PAIRS = [(0x123456, 0x000004), (-0x123456, 0x000003), (0x7FFFFF, 0x000001), (-0x800000, 0x000010),
         (0x001234, -0x000567)]


def words(code):
    w = K.seeds()
    for i, (a, b) in enumerate(PAIRS):
        w += K.asm(*(K.load24(1, a) + K.load24(2, b))) + [K.NOP]
        w += K.asm("x0e s7, #0x1a5, #%#x, s5, s1, s2, #0, #1, #0" % code,
                   "x0e s8, #0x1a5, #%#x, s9, s1, s2, #0, #1, #1" % code,
                   "alu s6, s1, s2, #%d" % code) + [K.NOP]
        w += K.out_s(5, 3 * i) + K.out_s(9, 3 * i + 1) + K.out_s(6, 3 * i + 2)
    return w + K.out_s(7, 15) + K.out_s(8, 16)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for code in range(64):
            if code == 0x23:
                continue
            K.write(out, "x0e_%02x" % code, words(code))
            f.write("x0e_%02x code %#x\n" % (code, code))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
