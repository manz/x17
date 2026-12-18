"""Seventy-fifth round: an AAC word that stalls alone, with the stream fed.

80029d76 01200000 803c9400 (x16, S1 class 000, S2 class 100; x17 has no rule) stalls in a bare kit
(mk74) and, in the decoder, leaves Y:0x14D4 = 1.  If it reads stream bits, feeding the stream lets
it run.  Each NAME.bin comes with NAME.stream (raw bytes, for sm1run -s).  The enable is the
decoder's: ldi s12, #1; ldi s14, #4; ld0e.sen (c400000e e02500c6).
  getb_ctl   control: enable, then x16.getb of 8 bits into A15, 8 into A13, 4 into A11.  Slots 0 / 1
             / 2 = A15, A13, A11 (12 bytes).  Stream 12 34 56 78 9A BC DE F0 repeated: MSB-first
             bytes give 0x12, 0x34, 0x5.
  w4cd_mix / w4cd_ff / w4cd_00   enable, mk74's decoder state, Y:0x14C0..0x14FF preset 0x5A5A, the
             word, then a getb of 8 bits into A15 (where the stream stands after it).  Slots 0..63 =
             Y:0x14C0..0x14FF (one cell each), slots 32 / 33 (as out_a pairs, Y:0x740..0x743) = A1,
             A15 (136 bytes).  Streams: the pattern above, all 0xFF, all 0x00.

    python3 -I mk75.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W4CD = [0x80029D76, 0x01200000, 0x803C9400]
CELLS = range(0x14C0, 0x1500)
D4CD = {"e1": 0x10B3, "e2": 0x13BE, "e3": 0x14F7, "e5": 2, "R4": 0x18, "R5": 0xC00, "R6": 4, "R8": 0x1451, "R11": 4, "R12": 4, "s4": 4, "s8": 1}
PATTERN = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32


def getb(a_odd, bits):
    """x16.getb: A<a_odd> <- the next `bits` stream bits (A index 2 * S1[3:0] + 1)."""
    return [0xC0000016, 0x00040000 | (a_odd - 1) // 2, 0xE0000000 | (bits - 1) << 4]


def enable():
    return K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]


def regs(d):
    return K.asm(*["%s %s, #%#x" % ({"e": "lde", "R": "rimm", "s": "ldi"}[k[0]], k, v) for k, v in d.items()])


def ctl():
    w = K.seeds() + enable() + getb(15, 8) + [K.NOP] + getb(13, 8) + [K.NOP] + getb(11, 4) + [K.NOP, K.NOP]
    return w + K.out_a(15, 0) + K.out_a(13, 1) + K.out_a(11, 2)


def w4cd():
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in CELLS:
        w += K.store(9, a) + [K.NOP]
    w += enable() + K.asm(*K.p_all(0)) + regs(D4CD) + [K.NOP, K.NOP] + W4CD + [K.NOP, K.NOP, K.NOP]
    w += getb(15, 8) + [K.NOP, K.NOP]
    for k, a in enumerate(CELLS):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    return w + K.out_a(1, 32) + K.out_a(15, 33)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("getb_ctl", ctl(), PATTERN, 12), ("w4cd_mix", w4cd(), PATTERN, 136),
             ("w4cd_ff", w4cd(), b"\xff" * 256, 136), ("w4cd_00", w4cd(), b"\x00" * 256, 136)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, stream, n) in enumerate(files, 1):
            K.write(out, name, words)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out75"))
