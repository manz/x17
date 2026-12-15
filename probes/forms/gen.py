"""Single-word probes: seed s/e/A, run one bundle, dump s/e/A/p to Y, halt.

Each probe is written as a host replay list (u32 run count; per run u32 addr,
u32 len | width << 28, bytes), one run per lane.  The dump is the same for every
probe; `ctrl` runs it with no word under test, so its readback is the seeds.

Y block (16 bits a word), read Y:0x700..0x74F:
  0x700 + k  s_k, k = 1..14     0x70F  e1 (copied through s15 before any store)
  0x710 + k  e_k, k = 2..15     0x720 + k  A_k, k = 1..15     0x730 + k  p_k, k = 1..15
  0x740 + k  R_k, k = 1..15
Seeds: s_k = 0x100k + 0x23, e_k = 0x1000 + 0x10k, A_k = 0x200 + 0x10k, R_k = 0x3000 + k.

    python3 -I gen.py OUTDIR
"""
import os
import struct
import subprocess
import sys
import tempfile

X17 = os.environ.get("X17", os.path.join(os.path.dirname(__file__), "../../zig-out/bin/x17"))
PROG, LANE = 0x22020000, 0x4000
NOP = 0x40000005
DUMP_Q = 0x40          # the dump starts here; seeds and the word under test sit below it or far above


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


LOOP10D8 = [0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B, 0x3282AD57, 0x9802A076, 0xC6044D01,
            0x4F8181D0, 0x000381FF, 0x5405DB10, 0xE00C5A9A, 0x5D1D016D]


X1BC = [0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000]


SEQ13B4 = [0xCAC0002B, 0x42829446, 0x4036A00A, 0xC405D7E6, 0x40002229, 0x71A00027, 0x2CC5D9CF,
           0x20000202, 0x41800628, 0x4405D9C6, 0x4180022A, 0x81AC0D2C, 0x3400B008, 0x4405D9A6,
           0x4180022A]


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


def xseeded2(word, base):
    """seeds, A16..A19 = 0x680 + 0x10 i, X:[A_k] = base + k for k = 1..19, p1..p15 cleared, the
    word, then the dump."""
    p = Prog()
    w = seeds()
    for k in range(16, 20):
        w += asm("lda A%d, #%#x" % (k, 0x680 + 0x10 * (k - 16)))
    for k in range(1, 20):
        w += asm("ldi s15, #%#x" % (base + k), "stx A%d, s15" % k)
    for k in range(1, 16):
        w += asm("ptst p%d, s5, #1, #0x0B" % k)
    w += asm("ldi s15, #0xF23") + [NOP, NOP] + word + [NOP, NOP]
    end = p.put(0, w)
    d = end + 3
    p.put(end, jmp(end, d))
    p.put(d, dump())
    return p


def yseeded(word, post=(), pre=()):
    """seeds, then Y:[e_k] = 0xE200 + k for k = 1..15 and X:[A17 = 0x600] = 0x5A5A (s15 as the
    scratch, reseeded), the word, then s3 <- X:0x600 and s4 <- X:[A17] before the dump."""
    p = Prog()
    w = seeds()
    for k in range(1, 16):
        w += asm("ldi s15, #%#x" % (0xE200 + k)) + store(15, 0x1000 + 0x10 * k)
    w += asm("ldi s15, #0x5A5A", "lda A17, #0x600", "stx A17, s15",
             "ldi s15, #0xF23", "lde e1, #0x1010", *pre) + [NOP, NOP]
    w += word + [NOP, NOP] + asm("lda A1, #0x600", "xld10 s0, #1, #0, s3, #0",
                                 "xld10 s0, #1, #0, s4, #4", *post)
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


def branch(w1, landing_off):
    """seeds, jump to the word at W = 0x2000; fall-through marks s14 = 0xFA11, the
    landing W + landing_off marks s14 = 0x1A4D; both jump to the dump."""
    p = Prog()
    end = p.put(0, seeds())
    W = 0x2000
    p.put(end, jmp(end, W))
    d = end + 3
    p.put(d, dump())
    at = p.put(W, [0x08029590, w1, NOP, NOP])
    at = p.put(at, asm("ldi s14, #0xFA11"))
    p.put(at, jmp(at, d))
    L = W + landing_off
    at = p.put(L, asm("ldi s14, #0x1A4D"))
    p.put(at, jmp(at, d))
    return p


def flow(words, pre=(), marks=()):
    """seeds, `pre`, a jump to the bundle at W = 0x2000, two nops; fall-through marks
    s14 = 0xFA11.  Each address in `marks` marks s14 = 0x1A4D + its index; all go to the dump."""
    p = Prog()
    end = p.put(0, seeds() + (asm(*pre) if pre else []))
    W = 0x2000
    p.put(end, jmp(end, W))
    d = end + 3
    p.put(d, dump())
    at = p.put(W, list(words) + [NOP, NOP])
    at = p.put(at, asm("ldi s14, #0xFA11"))
    p.put(at, jmp(at, d))
    for i, m in enumerate(marks):
        at = p.put(m, asm("ldi s14, #%#x" % (0x1A4D + i)))
        p.put(at, jmp(at, d))
    return p


INC14 = 0x40000005 | 14 << 15 | 13 << 11 | 14 << 26   # alu s14 <- s13 + s14 (op 0), s13 = 1


def sled(word, pred=14, val=1, W=0x400, top=0x500):
    """Find a jump's landing: every free q from just past the dump to `top` is an s14
    increment, in two segments around W, each ending in `ldi s12, #seg` and a jump
    to the dump.  The word under test at W runs with p<pred> = val, s14 = 0, s12 = 0; its delay
    slots are two nops and the second segment starts at W + 3.  A landing at q in segment
    `seg` reads s14 = end(seg) - q, so q = end(seg) - s14."""
    p = Prog()
    end = p.put(0, seeds() + asm("ldi s13, #1", "ldi s14, #0", "ldi s12, #0",
                                   "ptst p%d, s5, #1, #%s" % (pred, "0x0F" if val else "0x0B")))
    p.put(end, jmp(end, W))
    d = end + 3
    dend = p.put(d, dump())
    p.put(W, [word, NOP, NOP])
    ends = {}
    for seg, (lo, hi) in enumerate([((dend + 7) & ~7, W), (W + 3, top)], 1):
        tail = asm("ldi s12, #%d" % seg)
        stop = hi - len(tail) - 3
        p.put(lo, [INC14] * (stop - lo))
        at = p.put(stop, tail)
        p.put(at, jmp(at, d))
        ends[seg] = stop
    print("sled", hex(W), "dump end", hex(dend), "ends", {k: hex(v) for k, v in ends.items()}, file=sys.stderr)
    return p


STREAM_ON = asm("ldi s12, #1", "ldi s14, #4", "ld0e.sen #0x300, #3", "ldi s3, #4", "ldi s4, #1") + \
    store(3, 0xFD95) + store(4, 0xFFC2) + store(4, 0xFFC0)
REGS_IN_SLED = tuple("lde e%d, #%#x" % (k, 0x100 + 0x10 * k) for k in range(2, 16)) + \
    tuple("rimm R%d, #%#x" % (k, 0x300 + 0x10 * k) for k in range(1, 16))


def sled_low(word, pred=14, val=1, W=0x400, top=0x500, S=0x600, pre=(), pre_words=()):
    """sled() with the low q as sled too, for base + imm targets: q 0 jumps to the seeds at S
    (then the dump), so q 3..0x3FB is segment 0 (s12 = 0), and W + 3..top segment 1.  A
    landing at q in segment `seg` reads s14 = end(seg) - q."""
    p = Prog()
    p.put(0, jmp(0, S))
    end = p.put(S, seeds() + list(pre_words) + asm(*pre, "ldi s13, #1", "ldi s14, #0", "ldi s12, #7",
                                 "ptst p%d, s5, #1, #%s" % (pred, "0x0F" if val else "0x0B")))
    p.put(end, jmp(end, W))
    d = end + 3
    dend = p.put(d, dump())
    wend = p.put(W, (list(word) if isinstance(word, (list, tuple)) else [word]) + [NOP, NOP])
    ends = {}
    for seg, (lo, hi) in enumerate([(3, W), (wend, top)]):
        tail = asm("ldi s12, #%d" % seg)
        stop = hi - len(tail) - 3
        p.put(lo, [INC14] * (stop - lo))
        at = p.put(stop, tail)
        p.put(at, jmp(at, d))
        ends[seg] = stop
    print("sled_low dump end", hex(dend), "ends", {k: hex(v) for k, v in ends.items()}, file=sys.stderr)
    return p


def stream_unit(block=0x300, enable=True, delay=1000, kick=False):
    """The input stream unit: fill X:block-8..block+0x17 and X:0x14A0..0x14AF with 0x5A5A,
    run ld0e.sen #block, #3 (s12 = 1, s14 = 4; with `enable` False s12 = 0), wait `delay`
    nops, then copy each watched X word to Y: low 16 bits at Y:0x750 + i, bits 23:8 at
    Y:0x780 + i (i = 0..0x1F for block-8.., 0x20..0x2F for 0x14A0..).  Read Y:0x700..0x7AF."""
    watch = list(range(block - 8, block + 0x18)) + list(range(0x14A0, 0x14B0))
    p = Prog()
    w = asm("ldi s2, #0x5A5A")
    for a in watch:
        w += asm("lda A1, #%#x" % a, "stx A1, s2")
    w += asm("ldi s12, #%d" % (1 if enable else 0), "ldi s14, #4", "ld0e.sen #%#x, #3" % block)
    if kick:
        # the decoder's high-window stores before its q 0x1CF poll: Y:0xFD95 <- 4, then
        # Y:0xFFC2 <- 1 and Y:0xFFC0 <- 1 (st1 of s13 = 1)
        w += asm("ldi s3, #4", "ldi s4, #1") + store(3, 0xFD95) + store(4, 0xFFC2) + store(4, 0xFFC0)
    w += [NOP] * delay
    w += asm("ldi s11, #8")
    for i, a in enumerate(watch):
        w += asm("lda A1, #%#x" % a, "xld10 s0, #1, #0, s1, #0")
        w += store(1, 0x750 + i)
        w += asm("alu s10, s11, s1, #6")
        w += store(10, 0x780 + i)
    w += asm("x17.halt")
    p.put(0, w)
    return p


def y_sweep(enable=True, kick=True, delay=1000):
    """The high Y window after the stream enable (+ the decoder's kick): read Y:0xFF80..0xFFFF,
    Y:0xFD80..0xFDBF, then Y:0xFFC1 and Y:0xFFC3 16 times each (a FIFO pops), storing read i
    at Y:0x800 + i (224 words).  Read Y:0x800..0x8DF: -r 0x22039000 448."""
    reads = list(range(0xFF80, 0x10000)) + list(range(0xFD80, 0xFDC0)) + [0xFFC1] * 16 + [0xFFC3] * 16
    p = Prog()
    w = asm("ldi s12, #%d" % (1 if enable else 0), "ldi s14, #4", "ld0e.sen #0x300, #3")
    if kick:
        w += asm("ldi s3, #4", "ldi s4, #1") + store(3, 0xFD95) + store(4, 0xFFC2) + store(4, 0xFFC0)
    w += [NOP] * delay
    for i, a in enumerate(reads):
        w += asm("lde e2, #%#x" % a, "yld10 s1, e2") + store(1, 0x800 + i)
    w += asm("x17.halt")
    p.put(0, w)
    return p


def call4(word=None, T=0x1000):
    """a call at q 0x800 (jmp mode 4 to absolute 0x1000 unless `word` is given, with target
    T at base 0); the stub marks s14 = 0x0A40, then an x00 control 5.  Back after the call's
    delay slots: s13 = 0x0BAC (a call); past the control 5: s13 = 0x0F11 (a plain jump)."""
    p = Prog()
    end = p.put(0, seeds())
    J = 0x800
    p.put(end, jmp(end, J))
    d = end + 3
    p.put(d, dump())
    at = p.put(J, (word or [0x4080000B | T << 5]) + [NOP, NOP])
    at = p.put(at, asm("ldi s13, #0x0BAC"))
    p.put(at, jmp(at, d))
    at = p.put(T, asm("ldi s14, #0x0A40", "x00.ctl #0, #5") + [NOP, NOP])
    at = p.put(at, asm("ldi s13, #0x0F11"))
    p.put(at, jmp(at, d))
    return p


def cret(word, pred, val, T=0x1000):
    """Is `word` a conditional return?  p<pred> = val, then a call at q 0x800 to T; the stub
    runs `word` and two nops, marks s14 = 0xFA11 and returns with an x00 control 5.  Back after
    the call: s13 = 0x0BAC; s14 = 0xFA11 means `word` fell through, s14 still at its seed
    (0x0E23) means `word` returned."""
    p = Prog()
    end = p.put(0, seeds() + asm("ptst p%d, s5, #1, #%s" % (pred, "0x0F" if val else "0x0B")))
    J = 0x800
    p.put(end, jmp(end, J))
    d = end + 3
    p.put(d, dump())
    at = p.put(J, [0x4080000B | T << 5, NOP, NOP])
    at = p.put(at, asm("ldi s13, #0x0BAC"))
    p.put(at, jmp(at, d))
    at = p.put(T, [word, NOP, NOP] + asm("ldi s14, #0xFA11", "x00.ctl #0, #5") + [NOP, NOP])
    at = p.put(at, asm("ldi s13, #0x0F11"))
    p.put(at, jmp(at, d))
    return p


def yread(addr, delay=1000):
    """One read of Y:addr after the stream enable, the decoder's kick and `delay` nops,
    stored at Y:0x800 (preset 0xB00B first).  Readback -r 0x22039000 2."""
    p = Prog()
    w = asm("ldi s5, #0xB00B") + store(5, 0x800)
    w += asm("ldi s12, #1", "ldi s14, #4", "ld0e.sen #0x300, #3")
    w += asm("ldi s3, #4", "ldi s4, #1") + store(3, 0xFD95) + store(4, 0xFFC2) + store(4, 0xFFC0)
    w += [NOP] * delay
    w += asm("lde e2, #%#x" % addr, "yld10 s1, e2") + store(1, 0x800)
    w += asm("x17.halt")
    p.put(0, w)
    return p


def dslot(word, pred=None, val=1, land=9, slots=(0x43000628, 0x43000648), e1=0x730, extra=()):
    """Does a taken jump run its delay bundles?  Y:0x730 and Y:0x740 are cleared, e1 = 0x730,
    e2 = 0x740, s12 = 0x1234; at W = 0x400 the word, then st1 Y:[e1] <- s12 (slot 1) and
    st1 Y:[e2] <- s12 (slot 2), then s14 = 0xFA11 (fall-through) and the dump; the landing
    W + `land` marks s14 = 0x1A4D.  Slot 1 ran: Y:0x730 = 0x1234; slot 2: Y:0x740 = 0x1234."""
    p = Prog()
    pre = seeds() + asm("ldi s12, #0x1234") + store(0, 0x730) + store(0, 0x740) + store(0, 0x750)
    pre += asm("lde e2, #0x740", "lde e1, #%#x" % e1)
    if pred is not None:
        pre += asm("ptst p%d, s5, #1, #%s" % (pred, "0x0F" if val else "0x0B"))
    for x in extra:
        pre += [x] if isinstance(x, int) else asm(x)
    end = p.put(0, pre)
    W = 0x400
    p.put(end, jmp(end, W))
    d = end + 3
    p.put(d, dump())
    at = p.put(W, ([word] if word is not None else []) + list(slots))
    at = p.put(at, asm("ldi s14, #0xFA11"))
    p.put(at, jmp(at, d))
    at = p.put(W + land, asm("ldi s14, #0x1A4D"))
    p.put(at, jmp(at, d))
    return p


def a16_probe(yval, word=(0x8018202B,)):
    """A16 exposure (fact 1088 form, dest A16): A16 = 0xCDE, Y:0x700 = yval, X:0xABC/0xBCD/0xCDE
    cleared, e1 = 0x700, the word, then stx A16, s15 (s15 = 0x5A5A).  s3/s4/s5 <- X:0xABC,
    X:0xBCD, X:0xCDE before the dump: the 0x5A5A shows where A16 pointed."""
    p = Prog()
    w = seeds()
    w += asm("ldi s15, #%#x" % yval) + store(15, 0x700)
    w += asm("ldi s14, #0")
    for a in (0xABC, 0xBCD, 0xCDE):
        w += asm("lda A1, #%#x" % a, "stx A1, s14")
    w += asm("lda A16, #0xcde", "ldi s15, #0x5a5a", "lde e1, #0x700") + [NOP, NOP]
    w += list(word) + [NOP, NOP] + asm("stx A16, s15") + [NOP, NOP]
    for k, a in ((3, 0xABC), (4, 0xBCD), (5, 0xCDE)):
        w += asm("lda A1, #%#x" % a, "xld10 s0, #1, #0, s%d, #0" % k)
    end = p.put(0, w)
    d = end + 3
    p.put(end, jmp(end, d))
    p.put(d, dump())
    return p


def yzero_probe(word, pre=()):
    """seeds, Y:0x750..0x7FF cleared (s15 = 0), `pre`, the word, two nops, the dump.  Read
    Y:0x700..0x7FF: a store the word makes above the dump block shows as a nonzero cell."""
    p = Prog()
    w = seeds() + asm("ldi s15, #0")
    for a in range(0x750, 0x800):
        w += store(15, a)
    w += asm("ldi s15, #0xf23", "lde e1, #0x1010", *pre) + [NOP, NOP] + list(word) + [NOP, NOP]
    end = p.put(0, w)
    d = end + 3
    p.put(end, jmp(end, d))
    p.put(d, dump())
    return p


P_WORDS2 = (("6e8", [0x00000FF9, 0x00240000, 0x17010993, 0x04000000]), ("6ec", [0x40A00127]),
            ("6f0", [0x40ACC047]), ("6f1", [0x402C44C7]))
def call_probe(word, pre=()):
    """seeds, `pre`, a call (jmp mode 4, absolute) to the word at W = 0x2000.  The call's return
    point C + 3 marks s14 = 0xCA11; the word's fall-through (after two nops) marks s14 = 0xFA11;
    both go to the dump.  A conditional return taken reads 0xCA11."""
    p = Prog()
    W = 0x2000
    end = p.put(0, seeds() + (asm(*pre) if pre else []))
    C = end
    at = p.put(C, [0x40800000 | W << 5 | 0x0B, NOP, NOP])
    d = 0x3000
    at = p.put(at, asm("ldi s14, #0xCA11"))
    p.put(at, jmp(at, d))
    at = p.put(W, list(word) + [NOP, NOP] + asm("ldi s14, #0xFA11"))
    p.put(at, jmp(at, d))
    p.put(d, dump())
    return p


F25 = [0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143]
P_WORDS3 = (("f0e", [0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470]),
            ("f15", [0x40171012, 0x2BAD8CD2]))
P_WORDS4 = (("6f6", [0x00000000, 0x03380048, 0x00000000, 0x80000003, 0x10106120, 0x06000030, 0x00000000]),
            ("6ff", [0x0000000F, 0xA0202810]), ("701", [0x80000018, 0x60000001, 0x3414D409, 0xA053D500]),
            ("712", [0x00200018, 0xA0001001, 0x3410D209, 0xA0013880]), ("717", [0x27C401F2, 0x22F80068]),
            ("71a", [0x27C00012, 0x22080060]))
# The band-record path between ptst p7 and the branch on p7 (own code): which one writes p7.
P_WORDS5 = (("gf24", [0x02C0E012, 0xA0000006]),
            ("gf28", [0x02C0E012, 0xA0000002]),
            ("gf2c", [0x02C0E012, 0xA0000004]),
            ("gf32", [0x00000017, 0xA8036800, 0x68001202]),
            ("gf36", [0x80000018, 0x00001008, 0x60000000, 0xA0266E80]),
            ("gf3a", [0x00000002, 0x0000A000, 0x00180000, 0x0000000C, 0x00182810, 0x00004200]),
            ("gf40", [0x00000002, 0x0000A000, 0x00180DA4, 0x0000000C, 0x00182818, 0x00004200]),
            ("gf46", [0x00000002, 0x0000A000, 0x00180000, 0x0000000C, 0x4DD82808, 0x00004341]),
            ("gf4c", [0x4C000018, 0x00010500, 0x00004014, 0x61D53805]),
            ("gf50", [0x00000002, 0x0000A000, 0x001815A2, 0x0000000C, 0x6D582848, 0x00004201]),
            ("gf56", [0x000000E2, 0x0000A000, 0x00000000, 0x00000000, 0x99402800, 0x00004201]),
            ("gf5d", [0x4C000018, 0x00010400, 0x00004010, 0x61D53805]),
            ("gf61", [0x00000002, 0x0000A000, 0x0000058C, 0x00000000, 0x2D002800, 0x00004201]),
            ("gf67", [0x000000E2, 0x0000A000, 0x00000000, 0x00000000, 0xA9002800, 0x00004202]),
            ("gf6d", [0x00000002, 0x4000A000, 0x00100394, 0x00000008, 0xD8102800, 0x00004740]),
            ("gf73", [0x00000002, 0x6000A000, 0x00480000, 0x00000004, 0x68082800, 0x00004742]),
            ("gf79", [0x807ACF2C]),
            ("gf7b", [0x00000002, 0x2000A000, 0x00100000, 0x00000008, 0x00102800, 0x00004600]),
            ("gf81", [0x00000002, 0x2000A000, 0x00480001, 0x00000004, 0x00082800, 0x00004600]),
            ("gf94", [0x00000018, 0x0B000008, 0x0002AC00, 0x18040000]),
            ("gfa4", [0x08000017, 0x00060600, 0x5A000000]),
            ("gfa7", [0x00000019, 0x0800B900, 0x00002008, 0x6D900000]),
            ("gfab", [0x02C0E012, 0xA0000007]),
            ("gfad", [0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006838, 0x00140102]),
            ("gfb4", [0x00000017, 0xA8035800, 0x64001202]),
            ("gfb7", [0x00000017, 0xA8035000, 0x6A001202]),
            ("gfba", [0x00000002, 0x00000000, 0x00840000, 0x00000006, 0x00000000, 0x00000000]),
            ("gfc0", [0x80000018, 0x00001008, 0x60000000, 0xA0215200]),
            ("gfc4", [0x00000002, 0x00000000, 0x00860000, 0x00000002, 0x00000000, 0x02000000]))
PCLR = tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16))
PSET = tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16))
# G3 0xFAD x03.agu A6, A14 as is, with w2[16:13] = 5, and with w4[6:3] = 5.
AGU7 = ([0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006838, 0x00140102],
        [0x00000003, 0x00000002, 0x0140A000, 0x0400180E, 0x00006838, 0x00140102],
        [0x00000003, 0x00000002, 0x0140E000, 0x0400180E, 0x00006828, 0x00140102])
MIN1 = [0x4C000018, 0x00010500, 0x00004014, 0x61D53805]
P_WORDS = (("18f9", [0x00000018, 0xC9800020, 0x004180EE, 0x0C000101]), ("716", [0x8014A1AB]),
           ("751", [0xE848E1AC]), ("756", [0x300001D6, 0x00A04306, 0x60002103]), ("772", [0xC0C006E8]))
# every s/e/R reseeded away from seeds(): s_k = 0x7000 - 0x111k, e_k = 0x2400 + 0x31k, R_k = 0x0500 + 0x23k
RESEED = tuple("ldi s%d, #%#x" % (k, 0x7000 - 0x111 * k) for k in range(1, 15)) + \
    tuple("lde e%d, #%#x" % (k, 0x2400 + 0x31 * k) for k in range(1, 16)) + \
    tuple("rimm R%d, #%#x" % (k, 0x500 + 0x23 * k) for k in range(1, 16))


BBD = (0x80000019, 0x60004200, 0x0101A701, 0x89D58000)


PROBES = {
    "ctrl": straight([]),
    "p1": straight([0x4DB98385]),
    "p2": straight([0x40000016, 0x00140002, 0xE0100030]),
    "p3a": branch(0x20007A1C, -0x1790),
    "p3b": branch(0x20007FFE, -8),
    "p3c": branch(0x20000004, 16),
    "p4": straight([0x9260000E, 0x9086E907]),
    "p4b": straight(asm("ldi s9, #0x100") + [0x9260000E, 0x9086E907]),
    "p4c": straight(asm("ldi s9, #-5") + [0x9260000E, 0x9086E907]),
    "p5": call4(),
    "p6": straight([0x38029D36, 0x00158700, 0xF2370077]),
    "p7": straight([0x8602688E, 0x90350307]),
    "p8": straight([0x4A810325]),
    "p9": straight([0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000]),
    "p10": straight([0x20003017, 0x600105D1, 0x61FE7800]),
    "p11": straight([0xFFFFF802, 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600]),
    "p12a": straight([0x68F3A96D], ("ldi s5, #0x100", "ldi s12, #0x200")),
    "p12b": straight([0x68F3A96D], ("ldi s5, #0x200", "ldi s12, #0x200")),
    "p12c": straight([0x68F3A96D], ("ldi s5, #0x300", "ldi s12, #0x200")),
    "p12d": straight([0x68F3A96D], ("ldi s5, #-0x100", "ldi s12, #0x100")),
    "p13": straight([0x00000019, 0x5AD00000, 0x04040000, 0xA2000037]),
    "p8b": straight([0x4A810325], ("ldi s2, #0x100",)),
    "p8c": straight([0x4A810325], ("ldi s2, #0x4000",)),
    "p8d": straight([0x4A810325], ("ldi s2, #-1",)),
    "p8e": straight([0x4A810325], ("ldi s2, #0x8",)),
    "p8f": straight([0x4A810325], ("ldi s2, #0",)),
    "p9e": straight([0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], ("ldi s2, #-4", "ldi s1, #0x1234")),
    "p9b": straight([0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], ("ldi s2, #4", "ldi s1, #0x1234")),
    "p9c": straight([0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], ("ldi s2, #8", "ldi s1, #0x7000")),
    "p9d": straight([0xC54090D9, 0x40000003, 0x20DE0000, 0xC0178000], ("ldi s2, #4", "ldi s1, #-0x100")),
    "p11b": straight([0xFFFFF802, 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600, NOP, NOP]
                     + asm("ldi s11, #8", "alu s10, s11, s9, #6")),
    "p11c": straight([0x0091A002, 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600, NOP, NOP]
                     + asm("ldi s11, #8", "alu s10, s11, s9, #6")),
    "p11d": straight([0x04000002, 0x20000007, 0x00000001, 0x00000000, 0x00163048, 0x00000600, NOP, NOP]
                     + asm("ldi s11, #8", "alu s10, s11, s9, #6")),
    "p12e": straight([0x68F3A96D], ("ldi s5, #0x100", "ldi s12, #0x200", "ptst p10, s5, #1, #0x0B")),
    "p12f": straight([0x68F3A96D], ("ldi s5, #0x200", "ldi s12, #0x200", "ptst p10, s5, #1, #0x0B")),
    "p12g": straight([0x68F3A96D], ("ldi s5, #0x300", "ldi s12, #0x200", "ptst p10, s5, #1, #0x0B")),
    "p12h": straight([0x68F3A96D], ("ldi s5, #-0x100", "ldi s12, #0x100", "ptst p10, s5, #1, #0x0B")),
    "p12z": straight([], ("ldi s5, #0x300", "ptst p10, s5, #1, #0x0B")),
    # q 999: jmp mode 15, p14, offset 4 moved to 0x1000; marks at base + 0x1000 and W + 0x1000
    "p15a": flow([0x79E2000B], ("ptst p14, s5, #1, #0x0B",), (0x1000, 0x3000)),
    "p15b": flow([0x79E2000B], ("ptst p14, s5, #1, #0x0F",), (0x1000, 0x3000)),
    # q 444: x00 ctl 0x0F
    "p16": flow([0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000]),
    # q 461: stY class 001, S[16:15] = 10
    "p17": straight([0x201FF84F, 0x20030000]),
    # q 997: x0e mux 0, S[23:21] = 7 on p10
    "p18a": straight([0x4000000E, 0x0AF48000], ("ptst p10, s5, #1, #0x0B",)),
    "p18b": straight([0x4000000E, 0x0AF48000], ("ptst p10, s5, #1, #0x0F",)),
    # the same with head dest s1 (h[24:21] = 1) so the value shows
    "p18c": straight([0x4020000E, 0x0AF48000], ("ptst p10, s5, #1, #0x0B",)),
    "p18d": straight([0x4020000E, 0x0AF48000], ("ptst p10, s5, #1, #0x0F",)),
    # q 5085: ystm with S[18] = 0
    "p19": straight([0x0014C210, 0x40180008]),
    # q 999's mode 15 jump taken: its own word (offset 4) and offset 0x40
    "p20a": sled(0x79E0008B),
    "p20b": sled(0x79E0080B),
    "p20c": sled(0x79E0008B, 14, 0),
    # q 1623: jmp mode 12 on p9, offset +6
    "p21a": sled(0x658000CB, 9, 0),
    "p21b": sled(0x658000CB, 9, 1),
    # q 4321: yld10 with an s3 side write, S[6:3] = 3
    "p22": straight([0x5405DB10, 0xE00C5A9A]),
    # q 0x1C8: st1 43400628 vs its bit-22-clear twin 43000628, into Y:0x730 (free in the dump)
    "p23a": straight([0x43000628], ("lde e1, #0x730",)),
    "p23b": straight([0x43400628], ("lde e1, #0x730",)),
    # base + imm landings: low q is sled
    "p24a": sled_low(0x79E0008B),
    "p24b": sled_low(0x79E0080B),
    "p24c": sled_low(0x79E0008B, 14, 0),
    "p24d": sled_low(0x658000CB, 9, 0),
    # register-held targets: e_k = 0x100 + 0x10k, R_k = 0x300 + 0x10k, A_k = 0x200 + 0x10k
    # (the seeds) all inside segment 0, so s14 = 0x3FC - target names the register
    "p25a": sled_low(0x79E0008B, pre=REGS_IN_SLED),
    "p25b": sled_low(0x658000CB, 9, 0, pre=REGS_IN_SLED),
    # is a taken 15 / 12 a wait on the stream?  enable + kick first, run with -s FILE -a
    "p26a": sled_low(0x79E0008B, pre_words=STREAM_ON),
    "p26b": sled_low(0x658000CB, 9, 0, pre_words=STREAM_ON),
    # the R4 chain into q 0x3E3's p14 <- (R4 == 0): each bundle alone on the seeds (R4 = 0x3004)
    "c3df": straight([0x2200000C]),
    "c3c9": straight([0x000009C2, 0x00000018, 0x0001C000, 0x00200000, 0x00000868, 0xC0020024]),
    "c3bc": straight([0x00080410, 0x80804000]),
    "c386": straight([0x20004017, 0x28002500, 0x00001400]),
    "c36d": straight([0x00000062, 0x00000000, 0x00000000, 0x00200000, 0x64000828, 0xC00000A2]),
    # the pair as the image runs it: 0x3C9's bundle, then the rli
    "c3c9df": straight([0x000009C2, 0x00000018, 0x0001C000, 0x00200000, 0x00000868, 0xC0020024, NOP, 0x2200000C]),
    # q 0x1CF 40000228: a test of X:[A13] into p9?  A13 = 0x300, X:0x300 preset, p9 cleared
    **{"w%s" % name: straight([0x40000228], ("ldi s2, #%#x" % v, "lda A1, #0x300", "stx A1, s2",
                                             "lda A13, #0x300", "ptst p9, s5, #1, #0x0B"))
       for name, v in (("0", 0), ("1", 1), ("m", -1), ("8k", 0x4000))},
    # the same with p9 set first: does it clear?
    "w0s": straight([0x40000228], ("ldi s2, #0", "lda A1, #0x300", "stx A1, s2",
                                   "lda A13, #0x300", "ptst p9, s5, #1, #0x0F")),
    # A13 = 0x14A6 after the stream enable + kick (run with -s FILE -a)
    "wst": straight(STREAM_ON + [NOP] * 200 + asm("lda A13, #0x14A6") + [0x40000228],
                    ("ptst p9, s5, #1, #0x0B",)),
    # delay slots of taken branches (fact 980): br 1c004808 (p7, +9), jmp 587d0eab with
    # offset +0x20 (p6), and the dump's own jmp (mode 1, +0x20)
    "ds_br1": dslot(0x1C004808, 7, 1, 9),
    "ds_br0": dslot(0x1C004808, 7, 0, 9),
    "ds_j1": dslot(0x5860040b, 6, 1, 0x20),
    "ds_j0": dslot(0x5860040b, 6, 0, 0x20),
    # slot 1 = lde e1, #0x730, slot 2 = st1 Y:[e1] <- s12, with e1 preset to 0x750 (the live
    # canary's shape); ds_line_lde runs the same pair with no branch
    "ds_br1_lde": dslot(0x1C004808, 7, 1, 9, (0x44000006 | 0x730 << 5, 0x43000628), 0x750),
    "ds_line_lde": dslot(None, None, 1, 9, (0x44000006 | 0x730 << 5, 0x43000628), 0x750),
    # 0x3E2's class-011 jmp 7862ce0b (mode 3, p14) with its offset set to +0x20
    "ds_k1": dslot(0x7860040b, 14, 1, 0x20),
    "ds_k0": dslot(0x7860040b, 14, 0, 0x20),
    # q 999's mode 15 with +0x20 (79E0040B): do its slots store before the hang?  Y:0x730 /
    # Y:0x740 survive a timeout, so read them even if it times out
    "ds_m15": dslot(0x79E0040B, 14, 1, 0x20),
    "ds_m15c": dslot(0x79E0040B, 14, 0, 0x20),
    # q 0x3D4 ptst p14, s0, #0xb, #0xb with p14 set first: does it clear p14 (x17: yes)?
    "pt3d4": straight([0x7975016D], ("ptst p14, s5, #1, #0x0F",)),
    # q 444's x00 ctl 0x0F as a call to base + w1[31:18] = base + 1: in the low sled a landing
    # at q 1 runs q 1, q 2 (nops) and segment 0 from q 3: s12 = 0, s14 = 0x3F9
    "p16l": sled_low([0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000], 14, 0),
    # q 444's x00 ctl 0x0F after the stream enable + kick: does stream data (-s FILE -a) release it?
    "p16s": flow(STREAM_ON + [0x00A55800, 0x00500000, 0x00443800, 0x00D0000F, 0xD021A020, 0x06000036, 0x00000000]),
    # 0x3D4's ptst is row 010 (b = s12) rel 2: x17 reads p14 <- (s12 < 0).  p14 cleared first,
    # s12 = seed 0x0C23 / -5 / 0
    "pt3d4c": straight([0x7975016D], ("ptst p14, s5, #1, #0x0B",)),
    "pt3d4n": straight([0x7975016D], ("ldi s12, #-5", "ptst p14, s5, #1, #0x0B")),
    "pt3d4z": straight([0x7975016D], ("ldi s12, #0", "ptst p14, s5, #1, #0x0B")),
    "pt3d4ns": straight([0x7975016D], ("ldi s12, #-5", "ptst p14, s5, #1, #0x0F")),
    # 0x1A58 43a00012 34080000: x17 sets p10 <- 1; p10 cleared / set first
    "x12p0": straight([0x43A00012, 0x34080000], ("ptst p10, s5, #1, #0x0B",)),
    "x12p1": straight([0x43A00012, 0x34080000], ("ptst p10, s5, #1, #0x0F",)),
    # 0x1A60 6ac0000b: jmp class 011, mode 22, p10, offset 0.  dslot with offset +0x20
    # (6AC0040B), p10 = 1 / 0; the low sled with the image offset (0) and +0x40 (6AC0080B)
    "ds22a": dslot(0x6AC0040B, 10, 1, 0x20),
    "ds22b": dslot(0x6AC0040B, 10, 0, 0x20),
    "sl22": sled_low(0x6AC0000B, 10, 1),
    "sl22x": sled_low(0x6AC0080B, 10, 1),
    # 0x10D8's x18 length: three of its words, then ldi s14 = 0x3333.  4 words: the ldi is its
    # w3 (s14 stays seed 0x0E23); 3 words: s14 = 0x3333.  len18f: all four, then the ldi
    "len18": straight([0x1CA00018, 0x0013E306, 0x80000000] + asm("ldi s14, #0x3333")),
    "len18f": straight([0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B] + asm("ldi s14, #0x3333")),
    # 0x10E3 5d1d016d: ptst p7, row 010 (b = s0), rel 10, head[19] = 1 (981's 7975016d had
    # b = s12, head[19] = 0).  p7 set / cleared first; e19: head[19] cleared, p7 set first
    "pt10e3s": straight([0x5D1D016D], ("ptst p7, s5, #1, #0x0F",)),
    "pt10e3c": straight([0x5D1D016D], ("ptst p7, s5, #1, #0x0B",)),
    "pt10e3e19": straight([0x5D15016D], ("ptst p7, s5, #1, #0x0F",)),
    # 0x10DB a006002b alone as a head (low5 0x0B, high3 101)
    "a6h": straight([0xA006002B]),
    # 0x13B1 718000cb: jmp mode 12 on p12, +6.  Taken (p clear) with +0x20 (7180040B); control p set
    "ds_m12": dslot(0x7180040B, 12, 0, 0x20),
    "ds_m12c": dslot(0x7180040B, 12, 1, 0x20),
    # 0x10D8..0x10E3 as one block (x18, 0x10DC, bcc -1 on p7 with its two slots, the ptst):
    # the bcc lands on the x18's last word as in the decoder.  p7 set / cleared first
    "lp10d8s": straight(LOOP10D8, ("ptst p7, s5, #1, #0x0F",)),
    "lp10d8c": straight(LOOP10D8, ("ptst p7, s5, #1, #0x0B",)),
    # the loop's parts alone, p7 cleared / set first: the x18 (jump part on p7, +4 in x17) and
    # 0x10DC; which writes p7, and does the x18 jump leave the straight line
    "x18p0": straight(LOOP10D8[:4], ("ptst p7, s5, #1, #0x0B",)),
    "x18p1": straight(LOOP10D8[:4], ("ptst p7, s5, #1, #0x0F",)),
    "dcp0": straight(LOOP10D8[4:7], ("ptst p7, s5, #1, #0x0B",)),
    "dcp1": straight(LOOP10D8[4:7], ("ptst p7, s5, #1, #0x0F",)),
    # 0x10DC: p7 against the e4 count it steps (p7 cleared first, e4 = 2 / 1 / 0), the p
    # dest field S1[7:4] = 7 -> 5, and head[24:21] = 4 -> 3 (e3 the counter?)
    "dce2": straight(LOOP10D8[4:7], ("lde e4, #2", "ptst p7, s5, #1, #0x0B")),
    "dce1": straight(LOOP10D8[4:7], ("lde e4, #1", "ptst p7, s5, #1, #0x0B")),
    "dce0": straight(LOOP10D8[4:7], ("lde e4, #0", "ptst p7, s5, #1, #0x0B")),
    "dcp5": straight([0x3282AD57, 0x9802A056, 0xC6044D01], ("ptst p5, s5, #1, #0x0B", "ptst p7, s5, #1, #0x0B")),
    "dch3": straight([0x3262AD57, 0x9802A076, 0xC6044D01], ("ptst p7, s5, #1, #0x0B",)),
    # 0x115A x17 S1[22:20] = 010 in the straight frame (the dump is the marker past its
    # shadow); run plain and with a stream queued
    "w115a": straight([0x00029DD7, 0x38208000, 0xA0355202]),
    # 0x1BC's x00 ctl 0x0F (w4[31:28] = 13) in the straight frame, p13 cleared / set first
    # (every earlier frame had p13 = 1); 0x13C9 f2e0000b alone
    # 0x157 and 0x15D alone, Y:[e_k] = 0xE200 + k and X:[A17] seeded (see yseeded)
    "y157": yseeded([0x7B368AAA]),
    "y15d": yseeded([0x01C21036, 0xE0951C00, 0xF8967100]),
    # y15d, then X:0x640 <- s14 for its full 24 bits (peek X:0x640 after the run)
    "y15dx": yseeded([0x01C21036, 0xE0951C00, 0xF8967100], ("lda A2, #0x640", "stx A2, s14")),
    # 0x189 with X:[A_k] = 0xFFF000 + k (negative) / 0x100 + k (positive): p row and s2
    "x189n": xseeded([0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001], 0xF000),
    # the same with A16..A19 seeded too and p1..p15 cleared first
    "x189n2": xseeded2([0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001], 0xF000),
    "x189p2": xseeded2([0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001], 0x0100),
    # 0x194 (2 words) with s2 negative / positive and p10 preset 0 / 1 (only p10 touched)
    **{"x194%s%d" % (sg, pv): straight([0xE402958F, 0xB8500002],
                                       ("ldi s2, #%#x" % sv, "ptst p10, s5, #1, #%#x" % (0x0F if pv else 0x0B)))
       for sg, sv in (("n", 0xF002), ("p", 0x0102)) for pv in (0, 1)},
    # 0x19F (the x00 that should take the body every live packet) on p10 = 0 / 1: landing sled
    **{"x19f%d" % v: sled_low([0x00A55000, 0x01D00080, 0x00540000, 0x00B00003, 0xA8600000,
                               0x0700000A, 0x000E8004], 10, v) for v in (0, 1)},
    # 0x1331 (plog-like) on p6 / p12 presets
    **{"x1331_%d%d" % (a, b): straight([0x300BB1CB], ("ptst p6, s5, #1, #%#x" % (0x0F if a else 0x0B),
                                                      "ptst p12, s5, #1, #%#x" % (0x0F if b else 0x0B)))
       for a in (0, 1) for b in (0, 1)},
    # 0x160 (reads Y:0x1081 in play) on p10 = 0 / 1, Y:[e_k] seeded
    **{"x160_%d" % v: yseeded([0x000003F9, 0x0C0C5000, 0x003A9000, 0x92000000],
                              pre=("ptst p10, s5, #1, #%#x" % (0x0F if v else 0x0B),)) for v in (0, 1)},
    # 0x189 with p6 = 1: x17 says p10 <- !p10 (code 14, f 2, gate p6)
    **{"x189t%d" % v: straight([0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001],
                               ("ptst p6, s5, #1, #0x0F", "ptst p10, s5, #1, #%#x" % (0x0F if v else 0x0B)))
       for v in (0, 1)},
    # 0x10C6 / 0x10CB: does either jump (live skips 0x10CE..0x10D7)?  Landing sleds, p14 = v
    **{"x10c6s%d" % v: sled_low([0x00007FF6, 0x01180032, 0x80002400], 14, v) for v in (0, 1)},
    **{"x10c1s%d" % v: sled_low([0x00000017, 0x00028039, 0x61915008], 14, v) for v in (0, 1)},
    # the three detour words with every p but p2 preset to v (p2 kept 1, the frame needs it)
    **{"%sa%d" % (nm, v): sled_low(w, 14, v, pre=tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if v else 0x0B)
                                                       for k in range(1, 16) if k not in (2, 14)))
       for nm, w in (("x10c1", [0x00000017, 0x00028039, 0x61915008]),
                     ("x10c6", [0x00007FF6, 0x01180032, 0x80002400]),
                     ("x10cb", [0x005001D7, 0x8002A060, 0xC0005401])) for v in (0, 1)},
    # bisect the jump's p: probe b sets p_k = bit b of k (k = 1..15, p2 kept 1, p14 the pred)
    **{"%sb%d" % (nm, b): sled_low(w, 14, (14 >> b) & 1,
                                   pre=tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if (k >> b) & 1 else 0x0B)
                                             for k in range(1, 16) if k not in (2, 14)))
       for nm, w in (("x10c1", [0x00000017, 0x00028039, 0x61915008]),
                     ("x10c6", [0x00007FF6, 0x01180032, 0x80002400])) for b in range(4)},
    # field splits: p5-only presets with the p field moved to 5; all-p-1 with the offset moved
    **{nm: sled_low(w, 14, 0, pre=tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if k == 5 else 0x0B)
                                       for k in range(1, 16) if k not in (2, 14)))
       for nm, w in (("f10c1p", [0x00000017, 0x00028029, 0x61915008]),        # s1[5:3] = 5
                     ("f10c6p", [0x00007FF6, 0x01140032, 0x80002400]))},      # w1[21:18] = 5
    **{nm: sled_low(w, 14, 1, pre=tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16) if k not in (2, 14)))
       for nm, w in (("f10c1o", [0x00000017, 0x00028039, (0x61915008 & ~(0x3FF << 14)) | 0x3F0 << 14]),  # s2[23:14] = -0x10
                     ("f10c6o1", [0x00007FF6, 0x01180030, 0x80002400]),       # w1[4:0] = 0x10
                     ("f10c6o2", [0x00007FF6, 0x01180032, 0x80002000]))},     # w2[13:9] = 0x10
    # stream consumption (run with -s stream64.bin): getb 3 bits -> A15, the word, getb 12
    # bits -> A11.  stream64 starts 11 22 33 ..: A15 = 0; A11 = the 12 bits after 3 + n consumed
    **{"sc_%s" % nm: straight(STREAM_ON + [NOP] * 200 + [0xC0000016, 0x00040007, 0xE0000020] + w
                              + [0xC0000016, 0x00040005, 0xE00000B0])
       for nm, w in (("base", []), ("19e7", [0x3FC00012, 0x30080030]), ("19e9", [0x3FC00012, 0x26080028]),
                     ("1a42", [0x3FC00012, 0x22080038]), ("423", [0x3FC00012, 0x2C080000]),
                     ("1a48", [0x000059C0, 0xC5340008, 0x00030243, 0x00000001, 0x00100000, 0x06000000, 0x0000D002]),
                     ("b95", [0xC08294E6]), ("b98", [0x9C05D7F5, 0x300003E0]),
                     ("13ad", [0x2989D1CB]), ("13ae", [0x687E0E4B]),
                     ("45f", [0x00000419, 0x53304000, 0x81008701, 0x81E78000]),
                     # field splits: w1[27:24] -> 5, w1[23:20] -> 5, w1[15:12] -> 2, w2[11:8] -> 3
                     ("45f_a", [0x00000419, 0x55304000, 0x81008701, 0x81E78000]),
                     ("45f_b", [0x00000419, 0x53504000, 0x81008701, 0x81E78000]),
                     ("45f_c", [0x00000419, 0x53302000, 0x81008701, 0x81E78000]),
                     ("45f_d", [0x00000419, 0x53304000, 0x81008301, 0x81E78000]))},
    # 0x45F alone: seeds only, and X:[A_k] tagged 0x100 + k
    # 0x46D (x17 S1 class 011, S2 class 100: no x17 rule): seeds, X tags, Y tags, jump sleds
    "x46d": straight([0xA0200017, 0x60300002, 0x80202004]),
    "x46dx": xseeded([0xA0200017, 0x60300002, 0x80202004], 0x0100),
    "x46dy": yseeded([0xA0200017, 0x60300002, 0x80202004]),
    **{"x46ds%d" % v: sled_low([0xA0200017, 0x60300002, 0x80202004], 14, v,
                               pre=tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if v else 0x0B)
                                         for k in range(1, 16) if k not in (2, 14))) for v in (0, 1)},
    # 0x46D jumps W + 0xA on any p: split the candidate offset fields
    **{"x46d_%s" % nm: sled_low(w, 14, 1) for nm, w in (
        ("h6", [0x60200017, 0x60300002, 0x80202004]),     # head[31:28] A -> 6
        ("hc", [0xC0200017, 0x60300002, 0x80202004]),     # head[31:28] A -> C
        ("s1", [0xA0200017, 0x60300004, 0x80202004]),     # S1[3:0] 2 -> 4
        ("s2", [0xA0200017, 0x60300002, 0x80202008]))},   # S2[3:0] 4 -> 8
    # 0x46D as a loop: R1 (0x46C sets R1 = 2 before it) preset 1 / 2 / 3, and R2 = 3 with R1 = 0.
    # Body W+3..W+9 holds 2 nops + 5 INC14: each extra pass adds 5 to s14 over 0xF2
    **{"x46dr%s" % nm: sled_low([0xA0200017, 0x60300002, 0x80202004], 14, 1, pre=pre) for nm, pre in (
        ("1", ("rimm R1, #1",)), ("2", ("rimm R1, #2",)), ("3", ("rimm R1, #3",)),
        ("q", ("rimm R1, #0", "rimm R2, #3")))},
    # 0x1F68 x17sty, R mux 5 with op h[10:5] = 0xE (unmeasured) beside the Y store
    # Y:[e1] <- s5: e1 = 0x7A0 (cleared first), s1 = a; after, s3 <- Y:0x7A0.  Read R1 and s3.
    **{"x1f68_%s" % nm: straight(store(0, 0x7A0) + asm("lde e1, #0x7A0", "ldi s1, #%#x" % a) + [NOP, NOP]
                                 + [0x800001D7, 0xA8008800, 0x62001A0A] + [NOP, NOP]
                                 + asm("lde e2, #0x7A0", "yld10 s3, e2"))
       for nm, a in (("a", 0x0123), ("b", 0xF0F0), ("c", 0x0001))},
    # 0x5ED x17rsub op 2 (unmeasured; op 0 is 872/878): R2 = 5 / 0 / -1 with p1 preset
    # against the expected cond-13 (R2 >= 0) result, s3 = 7
    **{"x5ed_%s" % nm: straight([0xABA00017, 0x0310A812, 0x26000104],
                                ("rimm R2, #%#x" % r, "ldi s3, #7", "ptst p1, s5, #1, #%#x" % pp))
       for nm, r, pp in (("p", 5, 0x0B), ("z", 0, 0x0B), ("n", 0xFFFF, 0x0F))},
    # 0x208D pair: R6 <- Y:[e2] by fact 828's rule, but the lookups after it add R1.
    # Y:[e2 = 0x1020] = 0xE202: which R takes it; split S[14:11] (1 -> 0) and S[22] (1 -> 0)
    **{"x208d%s" % nm: yseeded([0x00200030, s1]) for nm, s1 in (
        ("", 0x64460800), ("_b11", 0x64460000), ("_b22", 0x64060800), ("_r2", 0x64461000))},
    # 0x679 x17ms with S2 mux 1 (unmeasured): s1 <- ? from Y:[e9] (S1[28] fresh), Y:[e9] <- s1,
    # A6 <- #0x14B0, p9 <- ? (cond source unknown).  Y:[e9 = 0x1090] = 0xE209; after, s5 <- Y:[e9].
    # R1 = seed / 0 / -1 for the p9 condition
    **{"x679y%s" % nm: yseeded([0x1C229617, 0x11048A93, 0xA0000002], post=("yld10 s5, e9",), pre=pre)
       for nm, pre in (("", ()), ("_r0", ("rimm R1, #0",)), ("_rn", ("rimm R1, #0xFFFF",)))},
    # 0x68E x19: sc_68e gave e2 0x1020 -> 0xE01C = e2 - R4 (16-bit).  Vary R4, R2, e2
    **{"x68e%s" % nm: straight([0x20000019, 0x49E803A9, 0x00000000, 0xE4000001], pre)
       for nm, pre in (("", ()), ("_r4", ("rimm R4, #0x10",)), ("_r2", ("rimm R2, #0x10",)),
                       ("_e2", ("lde e2, #0x2000", "rimm R4, #1")))},
    # 0x6A0 x17e, S1[23:20] = 8 (481: rows run, arm or stop); the original hangs.  S1[23:20] = 0
    # shows the slots (expect e3 <- #0x11D4); 1 / 2 / 4 one-hot for which value stops
    **{"x6a0_%s" % nm: straight([0x00023A97, s1, 0x80030300]) for nm, s1 in (
        ("c0", 0x0006CA00), ("c1", 0x0016CA00), ("c2", 0x0026CA00), ("c4", 0x0046CA00))},
    # 0x6A3 x19 (sibling of 0x68E): sc gave s1 <- 0x1F70, e2 + 1.  Y:[e_k] = 0xE200+k; e2 moved to
    # e3's word (0xE203) in _e3 to tie the read to e2
    **{"x6a3y%s" % nm: yseeded([0x00000019, 0x00100129, 0x00000400, 0xE4000403], pre=pre)
       for nm, pre in (("", ()), ("_e3", ("lde e2, #0x1030",)))},
    # 0xBEF x15pt, lut 2 with S[7] = 0 (unmeasured): p3 <- f(p8, p7); beside it Y:[e2] <- s7 and
    # e3 <- #0x13C5.  The four (p8, p7) pairs, p3 preset to the opposite of AND
    **{"xbef_%d%d" % (a, b): straight([0x9C0278B5, 0x26E5BA41],
                                      ("ptst p8, s5, #1, #%#x" % (0x0F if a else 0x0B),
                                       "ptst p7, s5, #1, #%#x" % (0x0F if b else 0x0B),
                                       "ptst p3, s5, #1, #%#x" % (0x0B if a and b else 0x0F)))
       for a in (0, 1) for b in (0, 1)},
    # 0xC73 x19imm fn 11 (unmeasured): e3 <- f(x = e3, y = R5, i = 4) (y - i: 0x3001 / 0x000C);
    # R8 <- Y:[e3] (891) = 0xE203 in this frame
    **{"xc73y%s" % nm: yseeded([0x6A000019, 0x00070816, 0x00022008, 0x27D38000], pre=pre)
       for nm, pre in (("", ()), ("_r5", ("rimm R5, #0x10",)), ("_e3", ("lde e3, #0x1040",)))},
    # 0x2079 st.wr #4, e1, s4: x17 stores Y:[e1]; live has the value one word up.  e1 = 0x7A0,
    # Y:0x79F..0x7A1 cleared, s4 = 0x4321; after: s3 <- Y:0x79F, s5 <- Y:0x7A0, s6 <- Y:0x7A1
    "xstwr": straight(store(0, 0x79F) + store(0, 0x7A0) + store(0, 0x7A1)
                      + asm("lde e1, #0x7A0", "ldi s4, #0x4321") + [NOP, NOP]
                      + [0x2000008F, 0x20838000] + [NOP, NOP]
                      + asm("lde e2, #0x79F", "yld10 s3, e2", "lde e2, #0x7A0", "yld10 s5, e2",
                            "lde e2, #0x7A1", "yld10 s6, e2")),
    # xstwr's control: no st.wr word.  Shows what store(0, a)'s s0 source writes (0x400 seen)
    "xstwr_c": straight(store(0, 0x79F) + store(0, 0x7A0) + store(0, 0x7A1)
                        + asm("lde e1, #0x7A0", "ldi s4, #0x4321") + [NOP, NOP] + [NOP, NOP]
                        + asm("lde e2, #0x79F", "yld10 s3, e2", "lde e2, #0x7A0", "yld10 s5, e2",
                              "lde e2, #0x7A1", "yld10 s6, e2")),
    # the 0xBDD..0xEB6 loop's bundles with every p but p2 preset 1: live leaves the loop (0xC88,
    # 0xEB7 run) so something clears p4 or p6; play's rules write neither
    **{"lp%s" % nm: straight(w, tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16) if k != 2))
       for nm, w in (
           ("bdd", [0x88004804, 0x00000581, 0x0000C000, 0xCAE00000, 0x00004002, 0x03000000]),
           ("bf3", [0x00001802, 0x00000000, 0x06C2E000, 0x18100000, 0x0000F028, 0x00841000]),
           ("bf9", [0xA4054D8F, 0x30006C00]),
           ("bfb", [0x00A729C0, 0x00000018, 0xB380C100, 0x00C00000, 0x3C100000, 0x06000000, 0x00000000]),
           ("c02", [0x00000003, 0x00000000, 0x0798E000, 0x1860000C, 0x0002C000, 0x00200120]),
           ("c08", [0x9C029C95, 0x30004219]),
           ("c0c", [0x882151C1, 0x00000541, 0x0380C0C0, 0x40000000, 0x00000060, 0x00001800, 0x00000000]),
           ("c4e", [0x236C8672, 0x26180100]),
           ("c51", [0x80025416, 0x01180019, 0x80004000]),
           ("eaf", [0x00E268D6, 0x02845006, 0xE10AA400]))},
    # the rest of the loop's pass, every p but p2 preset v: which bundle writes p4 or p6
    **{"lw%x_%d" % (q, v): straight(w, tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if v else 0x0B)
                                            for k in range(1, 16) if k != 2))
       for q, w in (
           (0xBE3, [0x58E5D94F, 0x2E006CA4]), (0xBE5, [0x0005D913, 0x38A00B00]),
           (0xBE7, [0x40002AA9]), (0xBE8, [0x432F80A7]), (0xBE9, [0x30162670, 0x54160000]),
           (0xBEB, [0x18000019, 0x00045000, 0x00000008, 0x27A00000]),
           (0xBF1, [0x00E00014, 0xB26D4703]), (0xC0A, [0x31166670, 0x46160000]),
           (0xC13, [0xE0F42670, 0x42160030]), (0xC16, [0xA4000010, 0xAA46000C]),
           (0xC18, [0x410002AA]), (0xC4C, [0x8014206B]), (0xC4D, [0x4C0215A6]),
           (0xC50, [0x4100026A]), (0xC54, [0x10000014, 0x826C8705]),
           (0xC56, [0x4154A670, 0x48160000]), (0xC71, [0x20F4A070, 0x406E0000]),
           (0xC73, [0x6A000019, 0x00070816, 0x00022008, 0x27D38000]),
           (0xC77, [0xA0000019, 0x00040600, 0x80002028, 0x27E08000]),
           (0xC7B, [0x00600057, 0x00048000, 0x8A040300]),
           (0xC85, [0x4025D96F, 0x20000044]), (0xC87, [0x40400648]), (0xEAB, [0x4C05D966]),
           (0xEAC, [0x40003269]), (0xEAD, [0x0005D953, 0x23200700]),
           (0xEB5, [0x40002A69]), (0xEB6, [0x41A40227]))
       for v in (0, 1)},
    "lpctl0": straight([NOP], tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16) if k != 2)),
    # 0xC73's p4 (1035): R5 (its AGU y, e3 <- R5 - 4) over 4 / 5 / 3 / 0 / 0x8004, straight (Y unset)
    # and yseeded (Y:[e3 = 0x1030] = 0xE203, the R8 load), p4 preset 1; preset 0 on R5 = 5 / 3
    **{"c73p_%x_%s%d" % (r, fr, pp): (straight if fr == "s" else yseeded)(
        [0x6A000019, 0x00070816, 0x00022008, 0x27D38000],
        **{"pre": ("rimm R5, #%#x" % r, "ptst p4, s5, #1, #%#x" % (0x0F if pp else 0x0B))})
       for fr in ("s", "y") for r in (4, 5, 3, 0, 0x8004) for pp in (1, 0) if pp or r in (5, 3)},
    # 0xCB3 runs with every p but p2 at 0, stops with them at 1: bisect the gating p.  Probe b
    # sets p_k = bit b of k (p2 kept 1); it runs iff bit b of the gate's index is 0
    **{"cb3b%d" % b: straight([0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001],
                              tuple("ptst p%d, s5, #1, #%#x" % (k, 0x0F if (k >> b) & 1 else 0x0B)
                                    for k in range(1, 16) if k != 2))
       for b in range(4)},
    # 0x1F1C under a live stream (run with -s stream64.bin): does it still block, and does it move
    # or align the bit pointer?  A11 after = the 12 bits from 3 + n
    "sc_1f1c": straight(STREAM_ON + [NOP] * 200 + [0xC0000016, 0x00040007, 0xE0000020]
                        + [0x60830017, 0x40000000, 0x41F14406] + [NOP, NOP]
                        + [0xC0000016, 0x00040005, 0xE00000B0]),
    # 0x1F1C faults the engine in every frame: field splits to find the faulting field and,
    # from any variant that runs, its slots
    **{"f1f1c_%s" % nm: straight(w) for nm, w in (
        ("imm0", [0x60800017, 0x40000000, 0x41F14406]),     # h[20:5] 0x1800 -> 0
        ("hd0", [0x60030017, 0x40000000, 0x41F14406]),      # h[24:21] 4 -> 0
        ("lo0", [0x60830017, 0x40000000, 0x41F10000]),      # S2[15:0] -> 0
        ("mid0", [0x60830017, 0x40000000, 0x40004406]),     # S2[24:16] -> 0
        ("s2z", [0x60830017, 0x40000000, 0x40000000]),      # S2 = class bits only
        ("h0", [0x00830017, 0x40000000, 0x41F14406]))},     # h[31:29] 011 -> 000
    # 1078: 0x1D8A's head 478081d0 moves its bcc landing W - 4 -> W - 3 (plain head 00000010):
    # set one group of its bits on the plain head at a time to find which one adds the 1
    **{"bcch_%s" % nm: sled_low([0x00000010 | m, 0x000101FF])
       for nm, m in (("b30", 1 << 30), ("b26_23", 0xF << 23), ("b15", 1 << 15), ("b8_6", 0x7 << 6),
                     ("all", 0x478081C0))},
    "lpctl": straight([NOP], tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16) if k != 2)),
    "x45f": straight([0x00000419, 0x53304000, 0x81008701, 0x81E78000]),
    "x45fx": xseeded([0x00000419, 0x53304000, 0x81008701, 0x81E78000], 0x0100),
    # 0x42B with p8 / p3 preset apart: 921 says p3 <- p8 (and the n test)
    **{"x42b_%d%d" % (a, b): straight([0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009],
                                      ("ptst p8, s5, #1, #%#x" % (0x0F if a else 0x0B),
                                       "ptst p3, s5, #1, #%#x" % (0x0F if b else 0x0B)))
       for a, b in ((1, 0), (0, 1))},
    **{"x10cbs%d" % v: sled_low([0x005001D7, 0x8002A060, 0xC0005401], 14, v) for v in (0, 1)},
    "x189p": xseeded([0x1C4295D8, 0x00005009, 0x60634000, 0xC4028001], 0x0100),
    "x1bc0": straight(X1BC, ("ptst p13, s5, #1, #0x0B",)),
    # 0x1BC with X:[A17 = 0x600] seeded 0x5A5A in the frame itself; after the word s3 <- X:0x600
    # (through A1) and s4 <- X:[A17] (wherever A17 is then).  x17: X:0x600 <- s14 = 0xE23.
    **{"x1bcx%s" % k: straight([NOP, NOP] + X1BC[:4] + [w4] + X1BC[5:] + [NOP, NOP]
                               + asm("lda A1, #0x600", "xld10 s0, #1, #0, s3, #0",
                                     "xld10 s0, #1, #0, s4, #4"),
                               ("ptst p13, s5, #1, #0x0B", "ldi s2, #0x5A5A", "lda A17, #0x600",
                                "stx A17, s2"))
       for k, w4 in (("d", 0xD021A020), ("0", 0x0021A020))},
    "x1bc1": straight(X1BC, ("ptst p13, s5, #1, #0x0F",)),
    "f2e": straight([0xF2E0000B]),
    # 0x13BC st1 (Y:[e1] <- s6 = 1) then 0x13BE ldy.r R6 <- Y:[e1]: is the load k bundles
    # after the store served the old word (0) or the new (1)?  R6 at Y:0x746
    **{"sl%d" % k: straight([0x41400628, NOP, NOP, NOP, 0x41800628] + [NOP] * k + [0x4180022A],
                            ("ldi s5, #0", "ldi s6, #1", "lde e1, #0x751")) for k in (0, 1, 2, 3)},
    # 0x13BF pcond p13 <- (R6 != 0) straight into 0x13C0's br on p13 (+0x16): does the br see
    # the new p13?  R6 = 1 / 0 with p13 the opposite first; pcb1n: a nop between them
    "pcb1": dslot(None, 13, 0, 0x17, (0x81AC0D2C, 0x3400B008, 0x43000628, 0x43000648), extra=("rimm R6, #1",)),
    "pcb0": dslot(None, 13, 1, 0x17, (0x81AC0D2C, 0x3400B008, 0x43000628, 0x43000648), extra=("rimm R6, #0",)),
    "pcb1n": dslot(None, 13, 0, 0x18, (0x81AC0D2C, NOP, 0x3400B008, 0x43000628, 0x43000648), extra=("rimm R6, #1",)),
    # 0x13B4..0x13C2 as in the decoder (br at W + 12, +0x16: landing W + 0x22), Y:0x2EBF = 0xC,
    # Y:0x2ECE = 0, p13 cleared first
    "seq13b4": dslot(None, 13, 0, 0x22, SEQ13B4 + [0x43000628, 0x43000648],
                     extra=("ldi s7, #0xC", "lde e3, #0x2EBF", 0x41C00668,
                            "ldi s7, #0", "lde e3, #0x2ECE", 0x41C00668)),
    # the same sequence cut after 0x13B8 / 0x13B9 / 0x13BA / 0x13BC / 0x13BE (no branch): which
    # bundle writes s6 (silicon s6 = 0xC after the whole run; x17 keeps 0x13B4's 1)?
    **{"sq%d" % n: dslot(None, 13, 0, 0x22, SEQ13B4[:n],
                         extra=("ldi s7, #0xC", "lde e3, #0x2EBF", 0x41C00668,
                                "ldi s7, #0", "lde e3, #0x2ECE", 0x41C00668)) for n in (5, 6, 8, 9, 11)},
    # 0x13BA 2cc5d9cf 20000202 alone: s6's source.  Seeds: e1 0x1010, s12 0x0C23, R6 0x3006;
    # st6x: e1 0x0555, s12 0x0666, R6 0x0777, e0 = 1 (ldi)
    "st6": straight([0x2CC5D9CF, 0x20000202]),
    "st6x": straight([0x2CC5D9CF, 0x20000202], ("lde e1, #0x555", "ldi s12, #0x666", "rimm R6, #0x777", "ldi s9, #1")),
    # 0x114A's x03 alone: A1 = 0x500, e1 = 3 (x17: X:[A1] <- s8, A1 + 1, e1 counts, a jump
    # back on the count); peek X:0x4F0..0x50F after
    "x114a": straight([0x40000003, 0x00000000, 0x1802E001, 0x80800001, 0x00004000, 0x001DC000],
                      ("lda A1, #0x500", "lde e1, #3")),
    # 0x1136's x19k alone: x17 says A1 <- #0x109F (885) and e1 <- #0x109F (859), and an X
    # store X:[A<w2[21:17]>] <- s<w1[31:28]> (w2[23:22] = 11)
    "x1136": straight([0x800213F9, 0x80140000, 0x01D40000, 0x00050000]),
    "ds_jm1": dslot(0x4020000B | 0x20 << 5, None, 1, 0x20),
    # the stream unit: run with and without sm1run -s
    "su1": stream_unit(),
    "su0": stream_unit(enable=False),
    "su2": stream_unit(kick=True),
    "ys1": y_sweep(),
    "r15a": cret(0x79E0008B, 14, 1),
    "r15b": cret(0x79E0008B, 14, 0),
    "r15c": cret(0x79E0080B, 14, 1),
    "r12a": cret(0x658000CB, 9, 0),
    "r12b": cret(0x658000CB, 9, 1),
    **{"yr%x" % (a & 0xF): yread(a) for a in (0xFFC0, 0xFFC1, 0xFFC3, 0xFFC4, 0xFFC5, 0xFFC6, 0xFFC7)},
    "yr3late": yread(0xFFC3, 8000),
    "ys0": y_sweep(enable=False, kick=False),
    **{"p%s_%s" % (n, v): straight(w, pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                                for k in range(1, 16)) + (RESEED if v == "rs" else ()))
       for n, w in P_WORDS + P_WORDS2 + P_WORDS3 + P_WORDS4 + P_WORDS5 for v in ("clr", "set", "rs")},
    **{"pt7_%s_%s" % (n, v): straight([0x5DA0016D], pre=("ptst p7, s5, #1, #%s" % ("0x0F" if v == "set" else "0x0B"),
                                                          "ldi s4, #0x1c", "ldi s8, #%#x" % b, "alu s4, s4, s8, #0x10"))
       for n, b in (("neg", 0x35), ("zero", 0x1C), ("pos", 0x10)) for v in ("clr", "set")},
    # 1157 sweeps: which rule sets p7 at x03.agu (G3 0xFAD) and p1 at x18.min (0xF4C).
    **{"agu7_%s_%s" % (n, v): straight(AGU7[f], pre=(PCLR if v == "clr" else PSET) + pre)
       for n, f, pre in (("z", 0, ("lda A14, #0",)), ("eq", 0, ("lda A14, #0x260",)),
                         ("pos", 0, ("lda A14, #0x100",)), ("neg", 0, ("lda A14, #-0x10",)),
                         ("a6z", 0, ("lda A14, #0x100", "lda A6, #0")),
                         ("f5", 1, ()), ("w5", 2, ()))
       for v in ("clr", "set")},
    **{"min1_%s_%s" % (n, v): straight(MIN1, pre=(PCLR if v == "clr" else PSET) + pre)
       for n, pre in (("neg", ("ldi s5, #-5",)), ("z", ("ldi s5, #0",)), ("pos", ("ldi s5, #5",)),
                      ("s0lt", ("ldi s0, #3", "ldi s5, #1")), ("s0eq", ("ldi s0, #3", "ldi s5, #3")),
                      ("s0gt", ("ldi s0, #3", "ldi s5, #5")))
       for v in ("clr", "set")},
    "y716": yseeded([0x8014A1AB]),
    "s735": sled_low([0x45E000CB], W=0x2000, top=0x3800, S=0x3C00),
    **{"s735_%s" % v: sled_low([0x45E000CB], W=0x2000, top=0x3800, S=0x3C00, val=int(v == "set"),
                               pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                         for k in range(1, 16)))
       for v in ("clr", "set")},
    **{"c735_%s" % v: call_probe([0x45E000CB], pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                                          for k in range(1, 16)))
       for v in ("clr", "set")},
    **{"sf25_%s" % v: sled_low(F25, W=0x2100 if v == "w" else 0x2000, top=0x3800, S=0x3C00, val=int(v == "set"),
                               pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                         for k in range(1, 16)) + (RESEED if v == "rs" else ()))
       for v in ("w", "clr", "set", "rs")},
    **{"sf25k%d" % k: sled_low(F25, W=0x2000, top=0x3800, S=0x3C00, val=int(k == 14),
                               pre=tuple("ptst p%d, s5, #1, #0x0B" % j for j in range(1, 16))
                               + ("ptst p%d, s5, #1, #0x0F" % k,))
       for k in range(1, 16)},
    "sf25_wset": sled_low(F25, W=0x2100, top=0x3800, S=0x3C00, val=1,
                          pre=tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16))),
    **{"sf25_yr%x" % v: sled_low(F25, W=0x2000, top=0x3800, S=0x3C00, val=0,
                                pre=tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16)),
                                pre_words=asm("ldi s15, #%#x" % v) + store(15, 0) + asm("lde e3, #0")
                                + [0x40002669, NOP, NOP])
       for v in (0x5A5B, 3)},
    "sf25_y0": sled_low(F25, W=0x2000, top=0x3800, S=0x3C00, val=0,
                        pre_words=asm("ldi s15, #0x5A5B") + store(15, 0),
                        pre=tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16))),
    "sf25": sled_low([0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143],
                     W=0x2000, top=0x3800, S=0x3C00),
    "kf0e": straight([0x23000D00, 0x4C6E2087, 0x00027553, 0x244C2500, 0x402C4447, 0x80153A4B, 0x80146470]),
    "kf15": straight([0x40171012, 0x2BAD8CD2]),
    "kf25": straight([0x00000000, 0x000EC908, 0x00904200, 0x00000001, 0x1BBAA01B, 0xE8020000, 0x00000143]),
    **{"p6e8_e%d_%s" % (e9, v): straight([0x00000FF9, 0x00240000, 0x17010993, 0x04000000],
                                        pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                                  for k in range(1, 16)) + ("lde e9, #%d" % e9,))
       for e9 in (0, 1, 2) for v in ("clr", "set")},
    **{"s76bk%d" % k: sled_low([0x3801E017, 0x00003D90, 0x61FF2004], W=0x2000, top=0x3800, S=0x3C00,
                               val=int(k == 14),
                               pre=tuple("ptst p%d, s5, #1, #0x0B" % j for j in range(1, 16))
                               + ("ptst p%d, s5, #1, #0x0F" % k,))
       for k in range(1, 16)},
    **{"s76b_%s" % v: sled_low([0x3801E017, 0x00003D90, 0x61FF2004], W=0x2000, top=0x3800, S=0x3C00,
                               val=int(v == "set"),
                               pre=tuple("ptst p%d, s5, #1, #%s" % (k, "0x0F" if v == "set" else "0x0B")
                                         for k in range(1, 16)))
       for v in ("clr", "set")},
    "s76b": sled_low([0x3801E017, 0x00003D90, 0x61FF2004], W=0x2000, top=0x3800, S=0x3C00),
    "k6af": straight([0xC0400668]),
    "k18f9": straight([0x00000018, 0xC9800020, 0x004180EE, 0x0C000101]),
    "k18fd": straight([0x00000018, 0xC9800020, 0x002180EE, 0x0C000101]),
    "k1901": straight([0x00000018, 0xC9800020, 0x000180EE, 0x0C000101]),
    "k716": straight([0x8014A1AB]),
    "k751": straight([0xE848E1AC]),
    "k756": straight([0x300001D6, 0x00A04306, 0x60002103]),
    "k76b": straight([0x3801E017, 0x00003D90, 0x61FF2004]),
    "k772": straight([0xC0C006E8]),
    "k6bb": straight([0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001]),
    "k6ed": straight([0x10000016, 0x00000391, 0x61FEE001]),
    "k705": straight([0x00000016, 0x54640000, 0x4002E740]),
    "s6bb": sled_low([0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001], W=0x1000, top=0x1800, S=0x1C00),
    "s6bbw": sled_low([0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001], W=0x2000, top=0x3800, S=0x3C00),
    "s6bbw2": sled_low([0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001], W=0x2100, top=0x3800, S=0x3C00),
    "s6bbws": sled_low([0x10A28819, 0x48EC0513, 0x00000000, 0xE0000001], W=0x2000, top=0x3800, S=0x3C00,
                       pre=("ldi s1, #0x456",)),
    "s6edr": sled_low([0x10000016, 0x00000391, 0x61FEE001], W=0x1000, top=0x1800, S=0x1C00,
                      pre=("rimm R2, #0x1234",)),
    "s6edp0": sled_low([0x10000016, 0x00000391, 0x61FEE001], W=0x1000, top=0x1800, S=0x1C00, val=0,
                       pre=tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16))),
    "s6edpos": sled_low([0x10000016, 0x00000391, 0x61FEE001], W=0x1000, top=0x1800, S=0x1C00,
                        pre=tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16))
                        + ("lde e2, #0x5000", "rimm R2, #0x1000")),
    **{"s6edk%d" % k: sled_low([0x10000016, 0x00000391, 0x61FEE001], W=0x1000, top=0x1800, S=0x1C00,
                               val=int(k == 14),
                               pre=tuple("ptst p%d, s5, #1, #0x0B" % j for j in range(1, 16))
                               + ("ptst p%d, s5, #1, #0x0F" % k,))
       for k in range(1, 16)},
    "s6ed": sled_low([0x10000016, 0x00000391, 0x61FEE001], W=0x1000, top=0x1800, S=0x1C00),
    "a16": a16_probe(0x0ABC),
    "a16c": a16_probe(0x0BCD),
    "a16n": a16_probe(0x0ABC, word=(NOP,)),
    "bbd0": yzero_probe(BBD),
    "bbd1": yzero_probe(BBD, pre=("lde e1, #0x1110",)),
    "bbd2": yzero_probe(BBD, pre=tuple("ldi s%d, #%#x" % (k, 0x200 * k + 0x45) for k in range(1, 15))),
    "bbdn": yzero_probe((NOP,)),
    **{"bbd_%s%s" % (n, ow): yzero_probe(w, pre=tuple("ptst p%d, s5, #1, #%s" % (k, op) for k in range(1, 16)))
       for n, op in (("p1", "0x0F"), ("p0", "0x0B")) for ow, w in (("", BBD), ("n", (NOP,)))},
    **{"bbd_p6%s" % ow: yzero_probe(w, pre=tuple("ptst p%d, s5, #1, #0x0B" % k for k in range(1, 16))
                                     + ("ptst p6, s5, #1, #0x0F",))
       for ow, w in (("", BBD), ("n", (NOP,)))},
    "bbd_p1s": yzero_probe(BBD, pre=tuple("ptst p%d, s5, #1, #0x0F" % k for k in range(1, 16))
                           + tuple("ldi s%d, #%#x" % (k, 0x200 * k + 0x45) for k in range(1, 15))),
    **{"bbd_v%x%s" % (v & 0xFFFFFF, "z" if z else ""): yzero_probe(BBD, pre=(("ptst p1, s5, #1, #0x0B",) if z else ())
                                                                + ("ldi s1, #%d" % v,))
       for v in (0, 1, 0x123, 0x200, 0x245, 0x2045, 0x7FFF, -0x8000, -1) for z in (False, True)},
    **{"bbd_s%d" % k: yzero_probe(BBD, pre=("ldi s%d, #%#x" % (k, 0x200 * k + 0x45),)) for k in range(1, 15)},
    "p14": call4([0x00A55000, 0x7DBC0000, 0x00000000, 0xC1000004, 0x00200020, 0x07200008, 0x00006002], 0x1F6F),
}

if __name__ == "__main__":
    out = sys.argv[1]
    for name, p in PROBES.items():
        open(os.path.join(out, name + ".bin"), "wb").write(p.bin())
        open(os.path.join(out, name + ".hex"), "w").write(
            "\n".join(f"{q:#06x} {w:08x}" for q, w in sorted(p.q.items())) + "\n")
    # the stream file for su1 / su0 (sm1run -s)
    open(os.path.join(out, "stream64.bin"), "wb").write(bytes(range(0x11, 0x99, 0x11)) * 8)
