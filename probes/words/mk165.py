"""Hundred-and-sixty-fifth round: where the jmp 4462130b (mode 3 on p1, imm 0x1098) lands (1392).

x17 takes it to q + 0x1098 when p1 is set.  In the program at 4462130b (p1 set) silicon reached
neither q + 0x1098 (23a00032 22780000) nor the fall-through.  1042: a packet-0 call landed at its bare imm.
Frame (mk88's): the word at kit q J, its two slots ldi s3, #1; ldi s4, #1 (s3, s4 preset 0); then
the fall-through exit (s9 <- 0xF).  Landing pads, each a nop sled into ldi s9, #tag and a br to the
common readout:
  tag 0xA  q 0x1098 (bare imm; sled from 0x1088)
  tag 0xB  q J + 0x1098 (x17's; sled from J + 0x1088)
  tag 0xC  q J + 0x10B0 (past x17's; sled from J + 0x10A4)
Each sled has a catch-all before it, tag 0x10 + its pad's (0x1A: between the fall-through and 0x1088,
0x1B, 0x1C likewise; 0x1F: past 0xC).  Readout: slots 0..2 = s3, s4, s9.  12 bytes.
  p_prog   the program's p (p1..p4, p6, p8..p10, p12 set)
  p_none   p all 0 (mode 3 on p1 clear: falls through in x17)

    python3 -I mk165.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x4462130B]
PROG_P = (1, 2, 3, 4, 6, 8, 9, 10, 12)


def br(off):
    """Short forward br (sx11 offset, as kitlib's kits measured)."""
    assert 0 < off < 0x400
    return [0x00000008 | off << 11, K.NOP, K.NOP]


def jmp17(off):
    """1248's mode 17: always to q + imm (16 bits), two slots."""
    assert 0 < off < 0x8000
    return [0x4000000B | 17 << 21 | off << 5, K.NOP, K.NOP]


def tagged(w, tag, common):
    q = len(w) + 1
    w += K.asm("ldi s9, #%d" % tag) + br(common - q)


def pad(w, start, at, tag, common):
    """A catch-all (tag 0x10 + tag) for landings before start, then the sled start..at into tag."""
    assert len(w) + 8 <= start, (hex(len(w)), hex(start))
    w += [K.NOP] * (start - 4 - len(w))
    tagged(w, 0x10 + tag, common)
    w += [K.NOP] * (at - len(w))
    tagged(w, tag, common)


def kit(ps):
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", *K.p_all(0), *["x18.pset p%d" % k for k in ps]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    j = len(w)
    w += W + K.asm("ldi s3, #1") + K.asm("ldi s4, #1")
    w += K.asm("ldi s9, #0xf") + [K.NOP]
    common = j + 0x1200
    w += jmp17(common - len(w))
    pad(w, 0x1088, 0x1098, 0xA, common)
    pad(w, j + 0x1088, j + 0x1098, 0xB, common)
    pad(w, j + 0x10A4, j + 0x10B0, 0xC, common)
    w += [K.NOP] * (common - 4 - len(w))
    tagged(w, 0x1F, common)
    w += [K.NOP] * (common - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate((("p_prog", PROG_P), ("p_none", ())), 1):
            K.write(out, name, kit(ps))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out165"))
