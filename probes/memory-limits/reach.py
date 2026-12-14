"""How far a host table reaches.  q0x40 block: store mark 0x1000+i to each Y test address
and 0x2000+j to each X test address, then read every address back (plus the low aliases a & 0x3FFF
for Y, a & 0x1FFF for X) into Y:0x780.. (Y) and Y:0x7C0.. (X).  Configs vary entries 2/3/10/11."""
import struct, sys
sys.argv = [sys.argv[0]]
exec(open("mk.py").read().split("HALT = ")[0])
HALT = asm("x17.halt")
YS = [0x3000, 0x3800, 0x3F00, 0x3F7F, 0x4000, 0x4100, 0x5000, 0x8000, 0xC100, 0xFC00]
YR = YS + [0x0100, 0x1000]                      # aliases of 0x4100/0xC100 and 0x5000
XS = [0x1C00, 0x1FFF, 0x2000, 0x2100, 0x3000, 0x4100, 0x8100]
XR = XS + [0x0100, 0x1000]                      # aliases of 0x2100/0x4100/0x8100 (0x1FFF mask) and 0x3000
w = []
for i, a in enumerate(YS):
    w += asm(f"ldi s1, #{0x1000 + i:#x}") + store(1, a)
for j, a in enumerate(XS):
    w += asm(f"ldi s2, #{0x2000 + j:#x}", f"lda A1, #{a:#x}", "stx A1, s2")
w += [NOP, NOP]
for i, a in enumerate(YR):
    w += asm(f"lde e6, #{a:#x}") + [NOP, NOP] + asm("ldy s4, e6") + [NOP, NOP] + store(4, 0x780 + i)
for j, a in enumerate(XR):
    w += asm(f"lda A1, #{a:#x}", "xld10 s0, #1, #0, s1, #0") + [NOP] + store(1, 0x7C0 + j)
w += HALT
q = {0x40 + i: x for i, x in enumerate(w)}
q.update({i: x for i, x in enumerate(HALT)})
rows = 2 * (max(q) // 8) + 2
lanes = [[0] * rows for _ in range(4)]
for k, x in q.items():
    lanes[(k % 8) // 2][2 * (k // 8) + k % 2] = x
runs = [struct.pack("<II", PROG + l * LANE, 4 * rows | 4 << 28) + struct.pack(f"<{rows}I", *lanes[l]) for l in range(4)]
runs.append(struct.pack("<II", 0x22038000 + 2 * 0x780, 0x80 | 2 << 28) + b"\0" * 0x80)   # results
for a in (0x0100, 0x1000):
    runs.append(struct.pack("<II", 0x22038000 + 2 * a, 2 | 2 << 28) + b"\0\0")
    runs.append(struct.pack("<II", 0x22030000 + 4 * a, 4 | 4 << 28) + b"\0" * 4)
def reg(o, v): return struct.pack("<III", 0x38500000 + o, 4 | 4 << 28, v)
def ent(first, last, flags): return flags | last << 9 | first
CFG = {
    "m0":    [],                                                        # stock mode 0
    "y7e":   [reg(0x960, ent(0, 0x7E, 0xC6000000)), reg(0x964, 0)],     # Y 0..0x3F7F
    "y1ff":  [reg(0x960, ent(0, 0x1FF, 0xC6000000)), reg(0x964, 0)],    # Y 0..0xFFFF
    "x3f":   [reg(0x940, ent(0, 0x3F, 0x84000000))],                    # X 0..0x1FFF
    "x1ff":  [reg(0x940, ent(0, 0x1FF, 0x84000000))],                   # X 0..0xFFFF
}
arm = [reg(0x988, 0x40), reg(0x98C, 1)]
for name, tab in CFG.items():
    r = runs + tab + arm
    open(f"r_{name}.bin", "wb").write(struct.pack("<I", len(r)) + b"".join(r))
print(len(w), "syllables;", list(CFG))
