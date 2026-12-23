"""First-arrival probe: stubs that store registers only on the run's first arrival at each q, with a
shared sequence number giving the order the q's were first reached.

    python3 -I firstprobe.py T0 SPEC... -- REG... > patches.txt

SPEC is Q:NDISP[:E1[:R6[:A13[:N[:ONLY[:S9]]]]]] (hex or decimal): patch at Q, NDISP displaced syllables (whole
bundles, >= 3, no branch, not a delay slot), and the value A13 holds at Q (default 0) that the
stub puts back on every arrival (it borrows A13).  E1 and R6 are ignored unless E1SAVE=0: the
stub saves each arrival's own e1 and R6 and puts them back (they differ between arrivals, a
channel's index).
Prints one line per patch, "Q T HEX...", for chikuma's stubpatch.py Q T HEX.  Stubs are laid out
from T0, then the init patch at INIT_Q.  INIT_Q is 0x108, decoder code run once before the first
41085445; NDISP 4, e1 0xFD80 there.  The init patch zeroes SEQ and every FLAG.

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
     24-bit value outside +-0x8000 comes back wrong); R6 and e1 <- their SAVE copies (16 bits);
     A13 <- the SPEC value on recording arrivals with a p slot.  The e1 copy goes through s9, so
     s9 comes back as SPEC's S9 (default 0), not its own value.  Then the displaced syllables, and a jmp back
     to Q + NDISP.
REG jpK (K 1..15) reads p<K> by a jump on it (ldi s12 #1, jmp mode 3 on p<K> over ldi s12 #0),
leaving A13 alone; jp7 reads save()'s p7 copy, the stub having borrowed p7.  REG yHHHH reads Y:0xHHHH
(16 bits, sign-extended) through e1.  REG getbN (N 1..13) is no register: the stub reads the next N stream bits into A15 itself
(x16.getb #7, #N-1, c0000016 00040007 .. with S2[7:4] = N - 1) and stores A15.  It consumes stream bits and
leaves A15 changed, so the run is off the program's path afterwards: a diagnostic of what the stream
holds at Q, first arrival only.
Environment: IMAGE, YB (one block: sets BASE, STRIDE, SEQ, FLAG, SAVE), BASE (0x980), STRIDE
(0x40), SEQ (0x900), FLAG (0x900), SAVE (00000003 09380020 ..), XSAVE (2085d76f 208380a4),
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
# YB: one compact block for everything, 0xD0 words from YB (SEQ = FLAG = YB, FLAG + 1 .. 4, SAVE
# YB + 6 .. YB + 13, stub i's slots at YB + 0x10 + 0x30 (i - 1), 24 slots each): at most 4 stubs.
# The decoder owns Y:0x900 .. 0xB7F (cleared by later packets); Y:0x10E4 .. 0x11D3 is zero at
# every packet end 0 .. 5 on silicon and untouched over packets 0 .. 3 in x17.
YB = int(os.environ["YB"], 0) if os.environ.get("YB") else None
_LAY = {"BASE": YB - 0x20, "STRIDE": 0x30, "SEQ": YB, "FLAG": YB, "SAVE": YB + 6} if YB is not None else \
    {"BASE": 0x980, "STRIDE": 0x40, "SEQ": 0x900, "FLAG": 0x900, "SAVE": 0x90A}
BASE = int(os.environ.get("BASE", hex(_LAY["BASE"])), 0)
STRIDE = int(os.environ.get("STRIDE", hex(_LAY["STRIDE"])), 0)
SEQ = int(os.environ.get("SEQ", hex(_LAY["SEQ"])), 0)
FLAG = int(os.environ.get("FLAG", hex(_LAY["FLAG"])), 0)
SAVE = int(os.environ.get("SAVE", hex(_LAY["SAVE"])), 0)
# X cell for XPARK=1's park of s9 (untouched by the decoder over packets 0 .. 3 in x17).
XSAVE = int(os.environ.get("XSAVE", "0x1FF0"), 0)
# E1SAVE=0: the old stub, e1 <- the SPEC value on every arrival and R6 <- SPEC on recording
# arrivals, no X cell, A13 untouched but by p slots (to bisect what stops the engine between
# packets on silicon with the arrival's own e1 / R6).
E1SAVE = os.environ.get("E1SAVE", "1") != "0"
# R6SAVE=0: with E1SAVE, R6 is neither saved nor restored (left as the stub's own copies leave it).
R6SAVE = os.environ.get("R6SAVE", "1") != "0"
# Knobs for the e1 save: E1COPY=0 skips the s9 <- e1 copy and its store (e1 comes
# back from SPEC); E1RESTORE=0 keeps the copy but restores e1 from SPEC; XAREG picks the A
# register XPARK's park borrows (default 13).
E1COPY = os.environ.get("E1COPY", "1") != "0"
E1RESTORE = E1COPY and os.environ.get("E1RESTORE", "1") != "0"
XAREG = int(os.environ.get("XAREG", "13"), 0)
# The runner refuses a patch run longer than this (syllables from T0 to the init stub's end).
PATCH_MAX = int(os.environ.get("PATCH_MAX", "1024"), 0)
# XPARK=1: park s9 in X through A<XAREG> as 88498e7 did (that park stopped the engine between
# packets on silicon).  By default s9 is not parked: the e1 copy overwrites it, and it comes back
# as SPEC's S9 field (every st through e1 also writes e1, and a st that leaves e1 is unmeasured).
XPARK = os.environ.get("XPARK", "0") != "0"
SAVED = ("s9", "s10", "s12", "s13", "s14", "p7", "e1", "r6")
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
    assert name != "a13", "a13 is the stub's own"
    if name == "a17":
        # A17 by 18f001c4 2000f501 .., A8 <- A17 - 1 (kit 470); it also writes s2, s3, e2 and A8, so
        # read those before it.  The cell holds A17 - 1.
        return [0x18F001C4, 0x2000F501, 0x005004A6, 0x00000011, 0xC8000000, 0x01000D80, K.NOP] + out("a8", slot, base)
    if name.startswith("jp"):
        # p<k> by a jump on it (save()'s p7 copy), not out_p's ld0e copy, which also writes A13.
        k = int(name[2:])
        assert 1 <= k <= 15, "jpK reads p1 .. p15"
        # The stub's own arrival test has rewritten p7 by now: the program's p7 is save()'s copy.
        if k == 7:
            return load(9, CELL["p7"]) + out_s(9, slot, base)
        w = K.asm("ldi s12, #1") + [0x4000000B | k << 26 | 3 << 21 | 4 << 5, K.NOP, K.NOP]
        return w + K.asm("ldi s12, #0") + out_s(12, slot, base)
    if name in CELL:
        return load(9, CELL[name]) + out_s(9, slot, base)
    if name.startswith("y"):
        # Y:<addr> through e1 (the stub's own, restored from SAVE).
        return load(9, int(name[1:], 16)) + out_s(9, slot, base)
    if name.startswith("x"):
        # X:<addr> through A13 (the stub's own) by dld, its Y half into s0.
        w = K.asm("lda A13, #%#x" % int(name[1:], 16)) + [K.NOP]
        return w + K.asm("dld s9, A13, s0, e0") + [K.NOP] + out_s(9, slot, base)
    return out(spec, slot, base)


def save():
    if not E1SAVE:
        return save_old()
    # e1 and R6 differ between arrivals (a channel index, a pointer): keep the arrival's own.
    # kitlib's Y stores go through e1, so s9 is first stored through e0 (below), then s9 <- e1
    # (kitlib's out_e copy) goes to Y.
    w = []
    if XPARK:
        w += K.asm("lda A%d, #%#x" % (XAREG, XSAVE), "stx A%d, s9" % XAREG) + [K.NOP]
    if E1COPY:
        w += [0x2D25D9CF, 0x20000004 | 1 << 5, K.NOP] + put(9, CELL["e1"])
    if XPARK:
        w += K.asm("dld s9, A%d, s0, e0" % XAREG) + [K.NOP]
    for name in ("s9", "s10", "s12", "s13", "s14"):
        w += put(int(name[1:]), CELL[name])
    # s10 <- R6 (out_r's copy), s10 already saved.
    if R6SAVE:
        w += [0x2D45D9CF & ~(0xF << 25) | 6 << 25, 0x20000202, K.NOP] + put(10, CELL["r6"])
    # s12 <- p7 by a jump on it, not out_p's copy (ld0e s12, #0x14a1 also writes A13 <- 0x14A1):
    # ldi s12 #1, jmp mode 3 (p7 set) over ldi s12 #0.
    w += K.asm("ldi s12, #1") + [0x4000000B | 7 << 26 | 3 << 21 | 4 << 5, K.NOP, K.NOP]
    return w + K.asm("ldi s12, #0") + put(12, CELL["p7"])


def save_old():
    w = []
    for name in ("s9", "s10", "s12", "s13", "s14"):
        w += put(int(name[1:]), CELL[name])
    w += K.asm("ldi s12, #1") + [0x4000000B | 7 << 26 | 3 << 21 | 4 << 5, K.NOP, K.NOP]
    return w + K.asm("ldi s12, #0") + put(12, CELL["p7"])


def restore(e1, a13, s9):
    w = load(12, CELL["p7"]) + [PTST_RESTORE, K.NOP]
    for name in ("s9", "s10", "s14", "s12", "s13"):
        w += load(int(name[1:]), CELL[name])
    # R6 <- Y:[e1] (ldy.r, 40c0022a's form with R6), then e1 <- Y:[e1] (dld 40002229: e<[12:9]>
    # takes the raw word, 854), both from the arrival's own SAVE copy.
    if not E1SAVE:
        return w + K.asm("lde e1, #%#x" % e1) + [K.NOP]
    if E1COPY and not XPARK:
        w += K.asm("ldi s9, #%#x" % s9) + [K.NOP]
    if R6SAVE:
        w += K.asm("lde e1, #%#x" % CELL["r6"]) + [K.NOP] * STALL + [0x4180022A, K.NOP, K.NOP]
    # The park's A pointed at XSAVE: back to the SPEC A13 (0 at the route points in x17).
    if XPARK:
        w += K.asm("lda A%d, #%#x" % (XAREG, a13)) + [K.NOP]
    if not E1RESTORE:
        return w + K.asm("lde e1, #%#x" % e1) + [K.NOP]
    return w + K.asm("lde e1, #%#x" % CELL["e1"]) + [K.NOP] * STALL + [0x40002229, K.NOP, K.NOP]


def first_body(i, regs, r6, a13):
    base = BASE + STRIDE * i
    w = load(13, SEQ) + K.asm("ldi s14, #1", "alu s13, s13, s14, #0x1") + [K.NOP] + put(13, SEQ)
    w += K.asm("ldi s14, #0", "alu s9, s13, s14, #0x1") + [K.NOP] + out_s(9, 0, base)
    for slot, spec in enumerate(regs, 1):
        w += emit(spec, slot, base)
    # out's r / a copies go through R6 (getbN's A15 read included) and its p copy (ld0e) writes
    # A13: put them back here, on the recording arrivals only, so the others leave R6 / A13 alone.
    if not E1SAVE and any(spec[0].lower() in "ra" for spec in regs):
        w += K.asm("rimm R6, #%#x" % r6) + [K.NOP]
    if any(spec[0].lower() == "p" and spec.lower() != "p7" for spec in regs):
        w += K.asm("lda A13, #%#x" % a13) + [K.NOP]
    return w


def stub(i, spec, t, regs, disp):
    q, ndisp, e1, r6, a13, nth, only, s9 = spec
    assert FLAG + i < SAVE or FLAG > SAVE + len(SAVED), "FLAG + %d runs into SAVE" % i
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
    w += restore(e1, a13, s9) + list(disp)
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
    parts = [int(x, 0) for x in spec.split(":")] + [0, 0, 0, 0, 0, 0]
    assert parts[1] >= 3, "the patch overwrites three syllables"
    return tuple(parts[:5]) + (parts[5] or 1, parts[6], parts[7])


def plan(t0, specs, regs):
    assert 2 * (len(regs) + 1) <= STRIDE, "slots run past STRIDE"
    assert YB is None or len(specs) <= 4, "YB's block holds 4 stubs"
    words = syllables(IMAGE)
    t, rows = t0, []
    for i, spec in enumerate(map(parse, specs), 1):
        w = stub(i, spec, t, regs, [words[spec[0] + k] for k in range(spec[1])])
        rows.append((spec[0], t, w))
        t += len(w) + 8
    rows.append((INIT_Q, t, init(len(specs), t, [words[INIT_Q + k] for k in range(INIT_NDISP)])))
    span = rows[-1][1] + len(rows[-1][2]) - t0
    assert span <= PATCH_MAX, "patch too long: %d > %d syllables from T0" % (span, PATCH_MAX)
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
