"""Is x0e an `alu d, a, b, #code` plus an `ldi h, #imm` in one 2-syllable bundle, for every code?

x0e (fact 221) is measured at code 0x0E (add) and 0x10 (sub), m = 0, mux 1 (head <- #imm) and
mux 7 (own-psel-imm / -sub / -r).  Here each file is one code (0x23 skipped: another form) at
m = 0, mux 1, and five 24-bit operand pairs (s1 = a, s2 = b, loaded wide).  Per pair i:
  x0e s8, #0x1a5, #code, s9, s1, s2, #0, #1, #1   -> slot 2i      (S[18] = 1, as 221's gates)
  alu s6, s1, s2, #code                           -> slot 2i + 1
then s8 (0x1A5 if the head write lands) in slot 10.  Read 44 bytes.
The first run (e0b4710) also ran S[18] = 0 first and every file hung at that bundle (q 0x52):
s18z_a / s18z_b take it apart: s18z_a is the code-0x0E x0e with S[18] = 0 alone after the seeds
(expected to hang), s18z_b the same bundle with S[18] = 1 (expected to run; slot 0 = s5).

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
        w += K.asm("x0e s8, #0x1a5, #%#x, s9, s1, s2, #0, #1, #1" % code,
                   "alu s6, s1, s2, #%d" % code) + [K.NOP]
        w += K.out_s(9, 2 * i) + K.out_s(6, 2 * i + 1)
    return w + K.out_s(8, 10)


def s18z(bit):
    w = K.seeds() + K.asm("x0e s7, #0x1a5, #0xe, s5, s1, s2, #0, #1, #%d" % bit) + [K.NOP]
    return w + K.out_s(5, 0) + K.out_s(7, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for code in range(64):
            if code == 0x23:
                continue
            K.write(out, "x0e_%02x" % code, words(code))
            f.write("x0e_%02x code %#x\n" % (code, code))
        for tag, bit in (("a", 0), ("b", 1)):
            K.write(out, "s18z_" + tag, s18z(bit))
            f.write("s18z_%s S[18] = %d\n" % (tag, bit))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
