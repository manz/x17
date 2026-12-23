"""Ninetieth round: does a call open a link that a later x00 return uses?

Return word: 00000000 00000000 00004000 00000005 00000020 80000010 00000000 (x00 control 5).
Kit layout (word index = kit q):
  q 0      br p0 to the setup at q 0x300, two nops
  q 201ff84f 20030000  empty-link pad: s11 <- 0xE, slot 0 <- s11, halt (a bare return parked there in a kit)
  q 0x300  setup: seeds, p all 0, s11 <- 0
  q J      (0x3A0) the call, two nop delay bundles, then the link pad: s11 <- 0xA, slot 0, halt
  q T      the call's target: the return word, two nops, then s11 <- 0xB, slot 0, halt
Slot 0 reads 0xA if the return came back past the call's delay bundles (a link), 0xE if it
found none, 0xB if the return did not jump.  8 bytes.
  j4        jmp mode 4 (4080000b | T << 5), T = 0x400: the measured call (967), the control
  x16own    80029d76 01200000 with S2 803c9400's target field S2[21:9] set to 0x400, T = 0x400
  x16word   80029d76 01200000 803c9400 as is, T = S2[21:9] = 0x1E4A
  ret       the return word alone at q J (no call)

    python3 -I mk90.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

RET = [0x00000000, 0x00000000, 0x00004000, 0x00000005, 0x00000020, 0x80000010, 0x00000000]
SETUP, EMPTY, J = 0x300, 0x1CD, 0x3A0


def pad(tag):
    return K.asm("ldi s11, #%d" % tag) + [K.NOP] + K.out_s(11, 0) + K.asm("x17.halt")


def at(w, q):
    assert len(w) <= q, (hex(len(w)), hex(q))
    return w + [K.NOP] * (q - len(w))


def kit(call, target):
    w = [0x00000008 | SETUP << 11, K.NOP, K.NOP]
    w = at(w, EMPTY) + pad(0xE)
    w = at(w, SETUP) + K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s11, #0")
    w = at(w, J) + call + [K.NOP, K.NOP] + pad(0xA)
    if target is not None:
        w = at(w, target) + RET + [K.NOP, K.NOP] + pad(0xB)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    s2own = (0x803C9400 & ~(0x1FFF << 9)) | (0x400 << 9)
    files = [
        ("j4", [0x4080000B | 0x400 << 5], 0x400),
        ("x16own", [0x80029D76, 0x01200000, s2own], 0x400),
        ("x16word", [0x80029D76, 0x01200000, 0x803C9400], 0x1E4A),
        ("ret", RET, None),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, call, target) in enumerate(files, 1):
            K.write(out, name, kit(call, target))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out90"))
