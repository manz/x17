"""P ceiling probe: store-and-halt blocks at q0/0x40/0x80/0x3FC0; the list then writes
+0x988 = E and +0x98C = 1.  sm1run's own +0x984 arm runs q0 after (Y:0x700)."""
import struct, subprocess, sys, tempfile, os
X17 = os.environ.get("X17", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../zig-out/bin/x17"))
PROG, LANE, NOP = 0x22020000, 0x4000, 0x40000005
def asm(*lines):
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(lines) + "\n")
    out = subprocess.run([X17, "asm", f.name], check=True, capture_output=True, text=True).stdout
    os.unlink(f.name)
    return [int(w, 16) for w in out.split()]
def store(k, addr):  # gen.py's measured st.y + wr pair
    return [0x44000006 | addr << 5, NOP, 0x2007C00F, 0x20038000 | k << 21]
HALT = asm("x17.halt")
LDI = {m: asm(f"ldi s1, #{m:#x}") for m in (0x111, 0x222, 0x333, 0x444)}
BLOCKS = {0x0: (0x111, 0x700), 0x40: (0x222, 0x702), 0x80: (0x333, 0x703), 0x3FC0: (0x444, 0x704)}
q = {}
for at, (m, a) in BLOCKS.items():
    for i, w in enumerate(LDI[m] + store(1, a) + HALT):
        q[at + i] = w
rows = 2 * (max(q) // 8) + 2
lanes = [[0] * rows for _ in range(4)]
for k, w in q.items():
    lanes[(k % 8) // 2][2 * (k // 8) + k % 2] = w
runs = b"".join(struct.pack("<II", PROG + l * LANE, 4 * rows | 4 << 28) + struct.pack(f"<{rows}I", *lanes[l]) for l in range(4))
yclr = struct.pack("<II", 0x22038000 + 2 * 0x700, 0x20 | 2 << 28) + b"\0" * 0x20
for E in [int(x, 0) for x in sys.argv[1:]]:
    reg = struct.pack("<III", 0x38500988, 4 | 4 << 28, E) + struct.pack("<III", 0x3850098C, 4 | 4 << 28, 1)
    open(f"e{E:04x}.bin", "wb").write(struct.pack("<I", 7) + runs + yclr + reg)
print(len(runs), [hex(w) for w in LDI[0x111] + HALT])
