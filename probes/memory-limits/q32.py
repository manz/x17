"""Q32: does a descriptor table the host writes itself take effect?  Block at q0x40 stores
c1000034 3200016a to Y:0x2F00 and 0x333 to Y:0x2F10 (unmapped in mode 0) and 0x111 to Y:0x700 (mapped)."""
import struct, sys
sys.argv = [sys.argv[0]]
exec(open("mk.py").read().split("HALT = ")[0])
HALT = asm("x17.halt")
body = asm("ldi s1, #0x111") + store(1, 0x700) + asm("ldi s1, #0x222") + store(1, 0x2F00) \
     + asm("ldi s1, #0x333") + store(1, 0x2F10) + HALT
q = {0x40 + i: w for i, w in enumerate(body)}
q.update({i: w for i, w in enumerate(HALT)})
rows = 2 * (max(q) // 8) + 2
lanes = [[0] * rows for _ in range(4)]
for k, w in q.items():
    lanes[(k % 8) // 2][2 * (k // 8) + k % 2] = w
runs = [struct.pack("<II", PROG + l * LANE, 4 * rows | 4 << 28) + struct.pack(f"<{rows}I", *lanes[l]) for l in range(4)]
def clr(a): return struct.pack("<II", 0x22038000 + 2 * a, 2 | 2 << 28) + b"\0\0"
runs += [clr(0x700), clr(0x2F00), clr(0x2F10)]
def reg(o, v): return struct.pack("<III", 0x38500000 + o, 4 | 4 << 28, v)
arm = [reg(0x988, 0x40), reg(0x98C, 1)]
for name, tab in (("ctl", []), ("raised", [reg(0x960, 0xC600DE00), reg(0x964, 0)])):
    r = runs + tab + arm
    open(f"q32{name}.bin", "wb").write(struct.pack("<I", len(r)) + b"".join(r))
print("ok")
