"""Hundred-and-seventy-second round: where the word at 80000010 30f87c05 80000010 30f87c05 goes (1396).

x17 jumps it to q + 0x14 (00400010 a0076560).  Silicon's post-detour leg instead reaches 60156610 4014012a..0x9C0 with
00000018 00040180 ..'s state; no field of the word encodes that target (q - 0xF25 .. q - 0xF23).  966's ldi2 rule
(S[14] = 1: q + 4 sext14(S[13:0])) would give q - 0xFEC, but S[28:15] != 0 here.
Frame (mk165's): the word at kit q J = 0x1400, its two slots ldi s3, #1; ldi s4, #1 (both preset 0);
then the fall-through exit (s9 <- 0xF).  Landing pads, each a nop sled into ldi s9, #tag and a jump
to the common readout:
  tag 0xD  q J - 0xFEC (966's rule; sled from J - 0xFF8)
  tag 0xA  q J - 0xF25 .. J - 0xF23 (silicon's 60156610 4014012a..0x9C0, relative; sled from J - 0xF30)
  tag 0xC  q a run of words (the same, absolute; sled from 0x9B0)
  tag 0xB  q J + 0x14 (x17's; sled from J + 0x10)
Each sled has a catch-all before it, tag 0x10 + its pad's; 0x1F catches landings past 0xB.
Readout: slots 0..2 = s3, s4, s9.  12 bytes.
  p_prog   x17's p at 80000010 30f87c05 (p0, p2..p4, p6, p8..p10, p12..p14)
  p_all    p all 1
  p_none   p all 0

    python3 -I mk172.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x80000010, 0x30F87C05]
J = 0x1400
PROG_P = (2, 3, 4, 6, 8, 9, 10, 12, 13, 14)
CASES = (("p_prog", 0, PROG_P), ("p_all", 1, ()), ("p_none", 0, ()))


def jmp17(off):
    """1248's mode 17: always to q + imm (16 bits), two slots."""
    assert 0 < off < 0x8000
    return [0x4000000B | 17 << 21 | off << 5, K.NOP, K.NOP]


def tagged(w, tag, common):
    w += K.asm("ldi s9, #%d" % tag)
    w += jmp17(common - len(w))


def pad(w, start, at, tag, common):
    """A catch-all (tag 0x10 + tag) for landings before start, then the sled start..at into tag."""
    assert len(w) + 8 <= start, (hex(len(w)), hex(start))
    w += [K.NOP] * (start - 5 - len(w))
    tagged(w, 0x10 + tag, common)
    w += [K.NOP] * (at - len(w))
    tagged(w, tag, common)


def kit(p, ps):
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", *K.p_all(p), *["x18.pset p%d" % k for k in ps]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    common = J + 0x40
    w += jmp17(J - 4 - len(w))
    pad(w, J - 0xFF8, J - 0xFEC + 1, 0xD, common)
    pad(w, J - 0xF30, J - 0xF22, 0xA, common)
    pad(w, 0x9B0, 0x9C1, 0xC, common)
    w += [K.NOP] * (J - 4 - len(w))
    w += [K.NOP, K.NOP, K.NOP, K.NOP]
    assert len(w) == J
    w += W + K.asm("ldi s3, #1") + K.asm("ldi s4, #1")
    tagged(w, 0xF, common)
    pad(w, J + 0x10, J + 0x15, 0xB, common)
    w += [K.NOP] * (common - 5 - len(w))
    tagged(w, 0x1F, common)
    w += [K.NOP] * (common - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, p, ps) in enumerate(CASES, 1):
            K.write(out, name, kit(p, ps))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out172"))
