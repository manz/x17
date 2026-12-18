"""Round two: an x0e whose ALU operand is its own head register.

1241 measured x0e's ALU with operands (s1, s2) distinct from the head register (s8).  A decoder
relies on the head register being read old by the ALU, as A or as B.  Each file, per row: seed
the head register H and the other operand, run the x0e (head <- #imm, mux 1, S[18] = 1), then
slot 2i = the ALU dest, slot 2i + 1 = H (the immediate if the head write landed).
  a_asrrs   x0e s15, #8, #ASRRS, s9, s15, s10   A = head: s15 = -8 / 3 / 0x123, s10 = 0x400000 / -0x1234 / 7
  b_add     x0e s10, #16, #ADD, s8, s11, s10    B = head: s10 = -8 / 0x7FFFF0 / 0x123, s11 = 0x100 / 0x20 / -1
  ab_add    x0e s12, #0x6363, #ADD, s9, s12, s12   both = head
  imm_ffff  x0e s4, #0xFFFF, #ADD, s9, s1, s2      head <- 0xFFFF: 0x00FFFF or 0xFFFFFF
  imm_8435  x0e s5, #0x8435, #ADD, s9, s1, s2      head <- 0x8435: 0x008435 or 0xFF8435
Read 24 bytes (three rows, two slots each; the imm files' head slot holds the immediate each row).

    python3 -I mk2.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

ADD, ASRRS = 0x0E, 0x07
CASES = {
    "a_asrrs": ("x0e s15, #8, #%#x, s9, s15, s10, #0, #1, #1" % ASRRS, 15, 9, 10,
                ((-8, 0x400000), (3, -0x1234), (0x123, 7))),
    "b_add": ("x0e s10, #16, #%#x, s8, s11, s10, #0, #1, #1" % ADD, 10, 8, 11,
              ((-8, 0x100), (0x7FFFF0, 0x20), (0x123, -1))),
    "ab_add": ("x0e s12, #0x6363, #%#x, s9, s12, s12, #0, #1, #1" % ADD, 12, 9, None,
               ((-8, None), (0x400001, None), (0x123, None))),
    # Immediates with bit 15 set: the head register zero- or sign-extended (operands distinct).
    "imm_ffff": ("x0e s4, #0xffff, #%#x, s9, s1, s2, #0, #1, #1" % ADD, 4, 9, None,
                 ((0x123, None), (-1, None), (0, None))),
    "imm_8435": ("x0e s5, #0x8435, #%#x, s9, s1, s2, #0, #1, #1" % ADD, 5, 9, None,
                 ((0x123, None), (-1, None), (0, None))),
}


def words(line, h, d, other, rows):
    w = K.seeds()
    for i, (hv, ov) in enumerate(rows):
        w += K.asm(*K.load24(h, hv))
        if other is not None:
            w += K.asm(*K.load24(other, ov))
        w += [K.NOP] + K.asm(line) + [K.NOP]
        w += K.out_s(d, 2 * i) + K.out_s(h, 2 * i + 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, args) in enumerate(CASES.items(), 1):
            K.write(out, name, words(*args))
            f.write("%d %s one 24\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out2"))
