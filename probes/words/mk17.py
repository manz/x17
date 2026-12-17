"""Seventeenth round: what ends the k = 1 stop's cycle, and where does the run go?

On silicon a decoder reaches the x17sty stop with k = 1 under p1 (00000017 20010109 60003800) and
completes its packet; with its two shadow bundles replaced it spins (1254).  Its words after the
stop: bcc p12, #0x20 (00000010 a0062220), a nop, lde e2, #0x108e (480211c6), bcc p12, #0
(00200030 64460800).  Here those words run at S = 0x100 with p1 = 1, e2 = 0x7E0, s1 = 0x1234 and
Y:0x7E0..0x7E3 = 0x5A5A.  Markers (Y:0x700 = slot 0), each setting s10 and jumping to the same readback
(OUT, q 0x400) and halt:
  past the four words (S + 9)       0x00A3
  S + 3 + 4 * 0x20 (x17's target)   0x00A1
  that + 0x18                       0x00A2
  S + 3 + 0x20                      0x00A4
Readback: slot 1..4 = Y:0x7E0..0x7E3, slot 5 = e2, slot 6 = s1.
  stop_p12    p12 = 1 (as the decoder)
  stop_p12c   p12 = 0
  stop_nops   the four words replaced by nops: the spin control (expect a timeout)
  stwr        e1 = 0x7E9, s4 = 0x4444, Y:0x7E8 = Y:0x7E9 = 0x5A5A; `lde e1, #0x7e8` then at once the
              st.wr 2000008f 20838000; slot 1 = Y:0x7E8, slot 2 = Y:0x7E9 (x17: 0x4444 at 0x7E8)
Read 16 bytes (slots 0..7, low halves; stwr: 0..2).

    python3 -I mk17.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

S = 0x100
OUT = 0x400
STOP = [0x00000017, 0x20010109, 0x60003800]
SHADOW = [0x00000010, 0xA0062220, 0x40000005, 0x480211C6, 0x00200030, 0x64460800]
STWR = [0x2000008F, 0x20838000]


def ld(slot, addr):
    """slot <- Y:[addr] (low half), through e15 and s9."""
    w = K.asm("lde e15, #%#x" % addr) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP]
    return w + K.store(9, K.YOUT + slot) + [K.NOP]


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def marker(at, v):
    return K.asm("ldi s10, #%#x" % v) + [jmp1(at + 1, OUT), K.NOP, K.NOP]


def readout():
    w = K.store(10, K.YOUT) + [K.NOP]
    w += [0x2D25D9CF, 0x20000004 | 2 << 5, K.NOP] + K.store(9, K.YOUT + 5) + [K.NOP]  # s9 <- e2
    w += K.store(1, K.YOUT + 6) + [K.NOP]
    for k in range(4):
        w += ld(1 + k, 0x7E0 + k)
    return w + K.asm("x17.halt") + [K.NOP, K.NOP]


def seed_y(addrs):
    w = K.asm("ldi s9, #0x5a5a")
    for a in addrs:
        w += K.store(9, a) + [K.NOP]
    return w


def stop_image(shadow, p12):
    q = {}
    pre = K.seeds() + seed_y(range(0x7E0, 0x7E4)) + K.asm("ldi s1, #0x1234", "lde e2, #0x7e0")
    pre += K.asm("x18.pset p1", "x18.pset p12" if p12 else "x18.pclr p12") + [K.NOP, K.NOP]
    pre += [0x4020000B | ((S - len(pre)) & 0xFFFF) << 5, K.NOP, K.NOP]  # jmp mode 1 to S
    assert len(pre) < S
    q.update(enumerate(pre))
    body = STOP + shadow
    q.update((S + i, w) for i, w in enumerate(body + marker(S + len(body), 0xA3)))
    for at, v in ((S + 3 + 4 * 0x20, 0xA1), (S + 3 + 4 * 0x20 + 0x18, 0xA2), (S + 3 + 0x20, 0xA4)):
        q.update((at + i, w) for i, w in enumerate(marker(at, v)))
    q.update((OUT + i, w) for i, w in enumerate(readout()))
    return K.lanes_bin(q)


def stwr_image():
    w = K.seeds() + seed_y((0x7E8, 0x7E9)) + K.asm("ldi s4, #0x4444", "lde e1, #0x7e9") + [K.NOP, K.NOP]
    w += K.asm("lde e1, #0x7e8") + STWR + [K.NOP, K.NOP]
    for k, a in enumerate((0x7E8, 0x7E9)):
        w += ld(1 + k, a)
    w += K.asm("ldi s10, #0xa5") + K.store(10, K.YOUT) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("stop_p12", stop_image(SHADOW, True)), ("stop_p12c", stop_image(SHADOW, False)),
             ("stop_nops", stop_image([K.NOP] * 4, True)), ("stwr", stwr_image()))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, data) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out17"))
