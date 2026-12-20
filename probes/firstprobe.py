"""First-arrival probe: stubs that store registers only on the run's first arrival at each q, with a
shared sequence number giving the order the q's were first reached.

    python3 -I firstprobe.py T0 SPEC... -- REG... > patches.txt

SPEC is Q:NDISP[:E1[:R6[:A13[:N[:ONLY]]]]] (hex or decimal): patch at Q, NDISP displaced syllables (whole
bundles, >= 3, no branch, not a delay slot), and the values e1 / R6 / A13 hold at Q (default 0)
that the stub puts back.  R6 / A13 only move when REG names an r or a register.
Prints one line per patch, "Q T HEX...", for chikuma's stubpatch.py Q T HEX.  Stubs are laid out
from T0, then the init patch at INIT_Q.  INIT_Q is 0x108, decoder code run once before the first
0x226; NDISP 4, e1 0xFD80 there.  The init patch zeroes SEQ and every FLAG.

Stub i (1-based) uses cells SEQ, FLAG + i and SAVE..SAVE + 5, and writes its slots at
BASE + STRIDE * i:
  1. Y:SAVE.. <- s9, s10, s12, s13, s14 and p7 (as 0 / 1 through s12, by a jmp on p7).  The stub
     borrows p7 for its test.
  2. s13 <- Y:[FLAG + i] + 1, stored back; ptst p7 <- s13 - N <= s0 (row 101; s0 reads 0); jmp mode 2 on p7 clear,
     past step 3.
     Y:[FLAG + i] counts every arrival; arrivals 1..N record (N from SPEC, default 1), so the
     slots hold arrival min(N, total) and FLAG + i the total.  ONLY = 1 records arrival N alone
     (a second ptst p7 <- s13 - N < s0 jumps past step 3 on the earlier arrivals), so a getbN slot
     leaves the earlier arrivals' stream alone.
  3. Recording arrivals: SEQ <- SEQ + 1; slot 0 <- SEQ; then each REG at
     slots 1.. as kitlib's halfword pairs.  s9..s14 and p7 are read from SAVE; e1 is the stub's
     own value.
  4. p7 <- (saved copy > s0); s9, s10, s12, s13, s14 <- SAVE (ldy: 16 bits, sign-extended, so a
     24-bit value outside +-0x8000 comes back wrong); e1 <- the SPEC value (R6, A13 too, on
     recording arrivals with an r / a / p / getb slot).  Then the displaced syllables, and a jmp back
     to Q + NDISP.
REG getbN (N 1..13) is no register: the stub reads the next N stream bits into A15 itself
(x16.getb #7, #N-1, 0x420's word with S2[7:4] = N - 1) and stores A15.  It consumes stream bits and
leaves A15 changed, so the run is off the program's path afterwards: a diagnostic of what the stream
holds at Q, first arrival only.
Environment: IMAGE, BASE (0x980), STRIDE (0x40), SEQ (0x900), FLAG (0x900), SAVE (0x90A),
INIT_Q (0x108), INIT_NDISP (4), INIT_E1 (0xfd80), POISON ("e6=0x5a06,..."; e2..e15 only: the
init stub loads them, to tell values the run computes from ones left by an earlier run).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from lastprobe import out, out_s  # noqa: E402
from words_image import syllables  # noqa: E402

IMAGE = os.environ.get("IMAGE", "")
BASE = int(os.environ.get("BASE", "0x980"), 0)
STRIDE = int(os.environ.get("STRIDE", "0x40"), 0)
SEQ = int(os.environ.get("SEQ", "0x900"), 0)
FLAG = int(os.environ.get("FLAG", "0x900"), 0)
SAVE = int(os.environ.get("SAVE", "0x90A"), 0)
SAVED = ("s9", "s10", "s12", "s13", "s14", "p7")
CELL = {name: SAVE + k for k, name in enumerate(SAVED)}
INIT_Q = int(os.environ.get("INIT_Q", "0x108"), 0)
INIT_NDISP = int(os.environ.get("INIT_NDISP", "4"), 0)
INIT_E1 = int(os.environ.get("INIT_E1", "0xfd80"), 0)
POISON = [kv.split("=") for kv in filter(None, os.environ.get("POISON", "").split(","))]

# ptst p7 <- s13 <= s0: row 101 = c 20 (b = s0), h[18:15] 0 keeps the row's <=; op 0xB as 549a096d.
PTST_FIRST = 0x4000000D | 7 << 26 | 20 << 21 | 0 << 15 | 13 << 11 | 0xB << 5
# ptst p7 <- s13 < s0: h[18:15] = 2, 823's <.
PTST_BEFORE = 0x4000000D | 7 << 26 | 20 << 21 | 2 << 15 | 13 << 11 | 0xB << 5
# ptst p7 <- s12 > s0: h[18:15] = 3, 823's >.
PTST_RESTORE = 0x4000000D | 7 << 26 | 20 << 21 | 3 << 15 | 12 << 11 | 0xB << 5
STALL = 7  # bundles after the last st.wr before a Y load (804, as lastprobe's counter)


def load(k, addr):
    return K.asm("lde e1, #%#x" % addr) + [K.NOP] * STALL + K.asm("ldy s%d, e1" % k) + [K.NOP, K.NOP]


def put(k, addr):
    return K.store(k, addr) + [K.NOP]


def getb(n):
    assert 1 <= n <= 13, "getb reads 1 to 13 bits"
    return [0xC0000016, 0x00040007, 0xE0000000 | (n - 1) << 4, K.NOP]


def emit(spec, slot, base):
    name = spec.lower()
    if name.startswith("getb"):
        return getb(int(name[4:])) + out("a15", slot, base)
    assert name not in ("e1", "r6", "a13"), "%s is the stub's own" % spec
    if name in CELL:
        return load(9, CELL[name]) + out_s(9, slot, base)
    return out(spec, slot, base)


def save():
    w = []
    for name in ("s9", "s10", "s12", "s13", "s14"):
        w += put(int(name[1:]), CELL[name])
    # s12 <- p7 by a jump on it, not out_p's copy (ld0e s12, #0x14a1 also writes A13 <- 0x14A1):
    # ldi s12 #1, jmp mode 3 (p7 set) over ldi s12 #0.
    w += K.asm("ldi s12, #1") + [0x4000000B | 7 << 26 | 3 << 21 | 4 << 5, K.NOP, K.NOP]
    return w + K.asm("ldi s12, #0") + put(12, CELL["p7"])


def restore(e1):
    w = load(12, CELL["p7"]) + [PTST_RESTORE, K.NOP]
    for name in ("s9", "s10", "s14", "s12", "s13"):
        w += load(int(name[1:]), CELL[name])
    return w + K.asm("lde e1, #%#x" % e1) + [K.NOP]


def first_body(i, regs, r6, a13):
    base = BASE + STRIDE * i
    w = load(13, SEQ) + K.asm("ldi s14, #1", "alu s13, s13, s14, #0x1") + [K.NOP] + put(13, SEQ)
    w += K.asm("ldi s14, #0", "alu s9, s13, s14, #0x1") + [K.NOP] + out_s(9, 0, base)
    for slot, spec in enumerate(regs, 1):
        w += emit(spec, slot, base)
    # out's r / a copies go through R6 (getbN's A15 read included) and its p copy (ld0e) writes
    # A13: put them back here, on the recording arrivals only, so the others leave R6 / A13 alone.
    if any(spec[0].lower() in "rap" and spec.lower() != "p7" for spec in regs):
        w += K.asm("rimm R6, #%#x" % r6, "lda A13, #%#x" % a13) + [K.NOP]
    return w


def stub(i, spec, t, regs, disp):
    q, ndisp, e1, r6, a13, nth, only = spec
    # FLAG + i <- arrivals so far + 1; record while the old count < nth (s13 = count + 1 - nth <= 0).
    w = save() + load(13, FLAG + i) + K.asm("ldi s14, #1", "alu s13, s13, s14, #0x1") + [K.NOP]
    w += put(13, FLAG + i) + K.asm("ldi s14, #%d" % -nth, "alu s13, s13, s14, #0x1") + [K.NOP]
    w += [PTST_FIRST, K.NOP, K.NOP]
    jmps = [(len(w), 2)]
    w += [0, K.NOP, K.NOP]
    if only:
        # ONLY: also past step 3 while s13 < 0 (an arrival before the Nth).
        w += [PTST_BEFORE, K.NOP, K.NOP]
        jmps.append((len(w), 3))
        w += [0, K.NOP, K.NOP]
    w += first_body(i, regs, r6, a13)
    for at, mode in jmps:
        w[at] = 0x4000000B | 7 << 26 | mode << 21 | ((len(w) - at) & 0xFFFF) << 5
    w += restore(e1) + list(disp)
    back = (q + ndisp) - (t + len(w))
    return w + [0x4020000B | (back & 0xFFFF) << 5, K.NOP, K.NOP]


def init(n, t, disp):
    w = K.asm("ldi s9, #0") + [K.NOP] + put(9, SEQ)
    for i in range(1, n + 1):
        w += put(9, FLAG + i)
    lines = []
    for reg, v in POISON:
        assert reg[0] == "e" and 2 <= int(reg[1:]) <= 15, "POISON takes e2..e15"
        lines.append("lde %s, #%#x" % (reg, int(v, 0)))
    w += K.asm(*lines, "lde e1, #%#x" % INIT_E1) + [K.NOP] + list(disp)
    return w + [0x4020000B | (((INIT_Q + INIT_NDISP) - (t + len(w))) & 0xFFFF) << 5, K.NOP, K.NOP]


def parse(spec):
    parts = [int(x, 0) for x in spec.split(":")] + [0, 0, 0, 0, 0]
    assert parts[1] >= 3, "the patch overwrites three syllables"
    return tuple(parts[:5]) + (parts[5] or 1, parts[6])


def plan(t0, specs, regs):
    words = syllables(IMAGE)
    t, rows = t0, []
    for i, spec in enumerate(map(parse, specs), 1):
        w = stub(i, spec, t, regs, [words[spec[0] + k] for k in range(spec[1])])
        rows.append((spec[0], t, w))
        t += len(w) + 8
    rows.append((INIT_Q, t, init(len(specs), t, [words[INIT_Q + k] for k in range(INIT_NDISP)])))
    return rows


def main():
    argv = sys.argv[1:]
    cut = argv.index("--")
    t0, specs, regs = int(argv[0], 0), argv[1:cut], argv[cut + 1:]
    if not IMAGE:
        raise SystemExit("set IMAGE to the .x17i the patches go into (for the displaced words)")
    for q, t, w in plan(t0, specs, regs):
        print("%#x %#x %s" % (q, t, " ".join("%08x" % x for x in w)))


if __name__ == "__main__":
    main()
