"""Seventy-seventh round: does 428215af 20838202 store into Y?

An AAC decoder runs 0x2074 9c85d055 20838c00 (Y:[e1] <- s4, then e1 <- 0x2E82, s4 <- 1) and then
0x2076 428215af 20838202 (mk45: s4 <- R1, e2 <- 0x10AD; "a store it may make is unmeasured").  A
later ytst of Y:0x2E82 gives p1 = 0 on silicon, so Y:0x2E82 is odd by then: a Y:[e1] <- s4 store
at 0x2076 would put the 1 there.  Y:0x7E0..0x7E7 preset 0x5A5A, e1 = 0x7E2, s4 = 0x123, R1 = 0x456.
Slots 0..7 = Y:0x7E0..0x7E7, slots 8 / 9 / 10 (out pairs) = s4, e1, e2 (28 bytes).
  w2076        the word alone
  w2074_2076   0x2074's word then 0x2076's (e1 <- #0x2E82 is replaced by the kit's e1: the first
               store lands at Y:0x7E2, then e1 = 0x2E82 and the second store, if any, goes there),
               so also: slot 11 (pair) = Y:0x2E82 via ldy

    python3 -I mk77.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W2074 = [0x9C85D055, 0x20838C00]
W2076 = [0x428215AF, 0x20838202]
CELLS = range(0x7E0, 0x7E8)


def kit(words, peek_2e82):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in CELLS:
        w += K.store(9, a) + [K.NOP]
    w += K.store(9, 0x2E82) + [K.NOP]
    w += K.asm("ldi s4, #0x123", "rimm R1, #0x456", "lde e1, #0x7e2") + [K.NOP, K.NOP] + words + [K.NOP, K.NOP, K.NOP]
    w += K.out_s(4, 8) + K.out_e(1, 9) + K.out_e(2, 10)
    for k, a in enumerate(CELLS):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    if peek_2e82:
        w += K.asm("lde e15, #0x2e82") + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.out_s(9, 11)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "w2076", kit(W2076, True))
        f.write("1 w2076 one 48\n")
        K.write(out, "w2074_2076", kit(W2074 + W2076, True))
        f.write("2 w2074_2076 one 48\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out77"))
