"""Single-word probe frames: seed s/e/A/R, run one bundle, dump s/e/A/p to Y, halt."""
import os
import struct
import subprocess
import tempfile

X17 = os.environ.get("X17", os.path.join(os.path.dirname(__file__), "../../zig-out/bin/x17"))
PROG, LANE = 0x22020000, 0x4000
NOP = 0x40000005


def asm(*lines):
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(lines) + "\n")
    try:
        out = subprocess.run([X17, "asm", f.name], check=True, capture_output=True, text=True).stdout
    finally:
        os.unlink(f.name)
    return [int(w, 16) for w in out.split()]


def lde_e1(addr):
    return 0x44000006 | addr << 5


def store(k, addr):
    """Y:[e1 = addr] <- s_k (the measured st.y + wr pair)."""
    return [lde_e1(addr), NOP, 0x2007C00F, 0x20038000 | k << 21]


def jmp(frm, to):
    off = (to - frm) & 0xFFFF
    return [0x4020000B | off << 5, NOP, NOP]


def seeds():
    w = []
    for k in range(1, 16):
        w += asm(f"ldi s{k}, #{0x100 * k + 0x23:#x}", f"lde e{k}, #{0x1000 + 0x10 * k:#x}",
                 f"lda A{k}, #{0x200 + 0x10 * k:#x}", f"rimm R{k}, #{0x3000 + k:#x}")
    return w


def dump():
    w = [0x2DE5D9CF, 0x20000024, NOP]                      # s15 <- e1
    for k in range(1, 16):
        w += store(k, 0x700 + k)
    for k in range(2, 16):                                  # s9 <- e_k
        w += [0x2D25D9CF, 0x20000004 | k << 5, NOP] + store(9, 0x710 + k)
    for k in range(1, 16):                                  # s10 <- R_k
        w += [0x2D45D9CF & ~(0xF << 25) | k << 25, 0x20000202, NOP] + store(10, 0x740 + k)
    for k in range(1, 16):                                  # R6 <- A_k, s10 <- R6
        w += [k << 28 | 0x01500017, 0x40000000, 0x400000C0, NOP, 0x2D45D9CF, 0x20000202, NOP]
        w += store(10, 0x720 + k)
    for k in range(1, 16):                                  # s12 <- p_k (writes A13 too)
        w += [0x9D82942E, 0x00240006 | k << 24, NOP] + store(12, 0x730 + k)
    return w + asm("x17.halt")


class Prog:
    def __init__(self):
        self.q = {}

    def put(self, at, words):
        for i, w in enumerate(words):
            assert at + i not in self.q, f"overlap at q {at + i:#x}"
            self.q[at + i] = w
        return at + len(words)

    def bin(self):
        # Six zero rows past the program clear what an older one left in the
        # fetch window: a halt 0..1 syllables after ours hangs (fact 1196).
        rows = min(2 * (max(self.q) // 8) + 2 + 6, 0x1000)
        lanes = [[0] * rows for _ in range(4)]
        for q, w in self.q.items():
            lanes[(q % 8) // 2][2 * (q // 8) + q % 2] = w
        runs = b"".join(struct.pack("<II", PROG + l * LANE, 4 * rows | 4 << 28)
                        + struct.pack(f"<{rows}I", *lanes[l]) for l in range(4))
        return struct.pack("<I", 4) + runs


def xseeded(word, base):
    """seeds, then X:[A_k] = base + k for k = 1..15 (s15 as the scratch, reseeded), the word,
    then the dump."""
    p = Prog()
    w = seeds()
    for k in range(1, 16):
        w += asm("ldi s15, #%#x" % (base + k), "stx A%d, s15" % k)
    w += asm("ldi s15, #0xF23") + [NOP, NOP] + word + [NOP, NOP]
    end = p.put(0, w)
    d = end + 3
    p.put(end, jmp(end, d))
    p.put(d, dump())
    return p


def straight(word, pre=()):
    """seeds, `pre` (extra asm lines), the word, two nops, jump to the dump."""
    p = Prog()
    s = seeds() + (asm(*pre) if pre else [])
    end = p.put(0, s + word + [NOP, NOP])
    d = end + 3
    p.put(end, jmp(end, d))
    p.put(d, dump())
    return p


STREAM_ON = asm("ldi s12, #1", "ldi s14, #4", "ld0e.sen #0x300, #3", "ldi s3, #4", "ldi s4, #1") + \
    store(3, 0xFD95) + store(4, 0xFFC2) + store(4, 0xFFC0)
