"""Shared pieces for the straight-line silicon kits: seeds, result stores to X, replay lists.

Each kit stores result i as two Y halfwords and halts: Y:0x700 + 2i = bits 15:0, Y:0x701 + 2i =
bits 23:8, through the st.y + wr pair memory-limits read back.  The host reads them with
`sm1run -r 0x22038E00 <4 * n>` (Y:a at 0x22038000 + 2a); value = hi << 8 | lo & 0xFF.
X stores land at 0x22030000 + 4a; a host whose sm1run -r reads after the restore that ends a
run sees X zero-filled (Y survives it), so results go through Y, which every host reads back.
Seeds (gen.seeds): s_k = 0x100k + 0x23, e_k = 0x1000 + 0x10k, A_k = 0x200 + 0x10k, R_k = 0x3000 + k.
"""
import functools
import os
import struct
import subprocess
import tempfile

X17 = os.environ.get("X17", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../zig-out/bin/x17"))
PROG, LANE = 0x22020000, 0x4000
NOP = 0x40000005
YOUT = 0x700
YREAD = 0x22038000 + 2 * YOUT
M24 = 0xFFFFFF


def asm(*lines):
    return list(_asm(lines))


@functools.lru_cache(maxsize=None)
def _asm(lines):
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(lines) + "\n")
    try:
        out = subprocess.run([X17, "asm", f.name], check=True, capture_output=True, text=True).stdout
    finally:
        os.unlink(f.name)
    return [int(w, 16) for w in out.split()]


def image_q(lines):
    """Assemble through `x17 image` (keeps .org rows) -> {q: word} of the nonzero syllables."""
    d = tempfile.mkdtemp()
    src, img = os.path.join(d, "k.sm"), os.path.join(d, "k.x17i")
    try:
        with open(src, "w") as f:
            f.write("\n".join(lines) + "\n")
        subprocess.run([X17, "image", "-o", img, src], check=True, capture_output=True, text=True)
        b = open(img, "rb").read()
    finally:
        for f in (src, img):
            if os.path.exists(f):
                os.unlink(f)
        os.rmdir(d)
    assert b[:4] == b"X17I"
    kind, pas, _, addr, rows = struct.unpack_from("<BBHII", b, 8)
    assert (kind, pas, addr) == (1, 0, 0), (kind, pas, addr)
    words = struct.unpack_from("<%dI" % (rows * 4), b, 20)
    q = {}
    for r in range(rows):
        for lane in range(4):
            w = words[4 * r + lane]
            if w:
                q[8 * (r // 2) + 2 * lane + r % 2] = w
    return q


def seeds():
    """forms/gen.py's seeds, one asm call."""
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #%#x" % (k, 0x100 * k + 0x23), "lde e%d, #%#x" % (k, 0x1000 + 0x10 * k),
                  "lda A%d, #%#x" % (k, 0x200 + 0x10 * k), "rimm R%d, #%#x" % (k, 0x3000 + k)]
    return asm(*lines)


def load24(reg, v):
    """asm lines putting the 24-bit value v in s<reg>, s13 as scratch (forms/pack.py's)."""
    v &= 0xFFFFFF
    sv = v - 0x1000000 if v & 0x800000 else v
    if -0x8000 <= sv < 0x8000:
        return ["ldi s%d, #%d" % (reg, sv)]
    hi, lo = v >> 16, v & 0xFFFF
    lines = ["ldi s%d, #%d" % (reg, hi), "ldi s13, #-16", "alu s%d, s13, s%d, #6" % (reg, reg)]
    if lo:
        lo_s = lo - 0x10000 if lo & 0x8000 else lo
        if lo_s < 0:
            lines = ["ldi s%d, #%d" % (reg, hi + 1), "ldi s13, #-16", "alu s%d, s13, s%d, #6" % (reg, reg)]
        lines += ["ldi s13, #%d" % lo_s, "alu s%d, s%d, s13, #14" % (reg, reg)]
    return lines


def _runs(q, base, q0):
    rows = min(2 * ((max(q) - q0) // 8) + 2 + 6, 0x1000)
    lanes = [[0] * rows for _ in range(4)]
    for k, w in q.items():
        k -= q0
        lanes[(k % 8) // 2][2 * (k // 8) + k % 2] = w
    return [struct.pack("<II", base + l * LANE, 4 * rows | 4 << 28) + struct.pack("<%dI" % rows, *lanes[l])
            for l in range(4)]


def lanes_bin(q):
    """{q: word} -> replay list: one run per lane at 0x22020000 + lane * 0x4000 (q < 0x4000) and,
    for code at q 0x4000.., at 0x22030000 + lane * 0x4000 (X and Y's SRAM, chapter 12), each with
    six zero rows after the program (a halt 0..1 syllables after an older one hangs, fact 1196)."""
    lo = {k: w for k, w in q.items() if k < 0x4000}
    hi = {k: w for k, w in q.items() if k >= 0x4000}
    runs = (_runs(lo, PROG, 0) if lo else []) + (_runs(hi, 0x22030000, 0x4000) if hi else [])
    return struct.pack("<I", len(runs)) + b"".join(runs)


def store(k, addr):
    """Y:[e1 = addr] <- s_k: lde e1, then the measured st.y + wr pair (forms/gen.py's)."""
    return [0x44000006 | addr << 5, NOP, 0x2007C00F, 0x20038000 | k << 21]


def out_s(k, slot):
    """Result slot <- s_k: bits 15:0 at Y:0x700 + 2 slot, bits 23:8 (s14 <- s_k >> 8, s13 as the
    count) at Y:0x701 + 2 slot.  k must not be 13 or 14; e1 is overwritten."""
    w = store(k, YOUT + 2 * slot) + [NOP]
    w += asm("ldi s13, #8", "alu s14, s13, s%d, #6" % k) + [NOP]
    return w + store(14, YOUT + 2 * slot + 1) + [NOP]


def value(lo, hi):
    """The 24-bit result from its two halfwords."""
    return (hi & 0xFFFF) << 8 | (lo & 0xFF)


def out_e(k, slot):
    """s9 <- e_k (gen.dump's copy), then out_s."""
    return [0x2D25D9CF, 0x20000004 | k << 5, NOP] + out_s(9, slot)


def out_p(k, slot):
    """s12 <- p_k (gen.dump's copy; writes A13 too), then out_s."""
    return [0x9D82942E, 0x00240006 | k << 24, NOP] + out_s(12, slot)


def out_r(k, slot):
    """s10 <- R_k (gen.dump's copy), then out_s."""
    return [0x2D45D9CF & ~(0xF << 25) | k << 25, 0x20000202, NOP] + out_s(10, slot)


def out_a(k, slot):
    """R6 <- A_k, s10 <- R6 (gen.dump's copy), then out_s.  k = 1..15."""
    return [k << 28 | 0x01500017, 0x40000000, 0x400000C0, NOP, 0x2D45D9CF, 0x20000202, NOP] + out_s(10, slot)


def p_all(value, skip=()):
    """asm lines setting p1..p15 to value (x18.pset / x18.pclr), leaving the indices in skip."""
    op = "x18.pset" if value else "x18.pclr"
    return ["%s p%d" % (op, k) for k in range(1, 16) if k not in skip]


def program(words):
    """Straight words from q 0 -> replay list bytes (gen.Prog adds the zero rows after)."""
    return lanes_bin(dict(enumerate(list(words) + asm("x17.halt"))))


def write(out, name, words):
    with open(os.path.join(out, name + ".bin"), "wb") as f:
        f.write(program(words))


def sx24(v):
    v &= M24
    return v - 0x1000000 if v & 0x800000 else v
