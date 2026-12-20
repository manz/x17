"""Last-arrival probe: a stub that counts the arrivals at q and stores registers there, then runs on.

    python3 -I lastprobe.py Q NDISP T REG... > stub.hex

A runtime patch puts a mode-1 jmp (and its two nop slots) at Q, to the stub at T (chikuma's
stubpatch.py Q T $(cat stub.hex)).  The stub:
  1. Y:[CNT] <- Y:[CNT] + 1 (ldy, alu add 0x01, st.wr): how many times the run reached Q;
  2. stores each REG (rK, eK, aK, sK, pK) as two halfwords at Y:BASE + 2 slot (kitlib's out_*:
     bits 15:0, then 23:8), so the run's last arrival is what stays;
  3. puts its scratch back (e1, s9, s10, s12, s13, s14, R6, A13) to the values in SCRATCH, which
     must hold at Q on every arrival (check with x17: no writes to them over the span, and their
     values at Q's first arrival);
  4. runs the NDISP displaced syllables (whole bundles, no branch, not a delay slot) and jumps back
     to Q + NDISP.
Environment: BASE (0x880), CNT (0x901), SCRATCH ("e1=0,s9=0,..."; default all 0).
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from words_image import syllables  # noqa: E402

BASE = int(os.environ.get("BASE", "0x880"), 0)
CNT = int(os.environ.get("CNT", "0x901"), 0)
IMAGE = os.environ.get("IMAGE", "")
SCRATCH = {"e1": 0, "s9": 0, "s10": 0, "s12": 0, "s13": 0, "s14": 0, "R6": 0, "A13": 0}
for kv in filter(None, os.environ.get("SCRATCH", "").split(",")):
    k, v = kv.split("=")
    SCRATCH[k] = int(v, 0)


def out_s(k, slot, base=None):
    base = BASE if base is None else base
    w = K.store(k, base + 2 * slot) + [K.NOP]
    w += K.asm("ldi s13, #8", "alu s14, s13, s%d, #6" % k) + [K.NOP]
    return w + K.store(14, base + 2 * slot + 1) + [K.NOP]


def out(spec, slot, base=None):
    kind, k = spec[0].lower(), int(spec[1:])
    if kind == "s":
        assert k not in (13, 14), "s13 / s14 are out_s's scratch"
        return out_s(k, slot, base)
    if kind == "e":
        return [(0x2D25D9CF & ~(0xF << 21)) | 9 << 21, 0x20000004 | k << 5, K.NOP] + out_s(9, slot, base)
    if kind == "r":
        return [0x2D45D9CF & ~(0xF << 25) | k << 25, 0x20000202, K.NOP] + out_s(10, slot, base)
    if kind == "a":
        a_copy = [k << 28 | 0x01500017, 0x40000000, 0x400000C0, K.NOP, 0x2D45D9CF, 0x20000202, K.NOP]
        return a_copy + out_s(10, slot, base)
    if kind == "p":
        return [0x9D82942E, 0x00240006 | k << 24, K.NOP] + out_s(12, slot, base)
    raise SystemExit("bad register spec %r" % spec)


def counter(cnt=CNT):
    # Seven bundles after the last st.wr before a Y load (804's stall rule, taken for ldy too).
    w = K.asm("lde e1, #%#x" % cnt) + [K.NOP] * 7 + K.asm("ldy s13, e1") + [K.NOP, K.NOP]
    w += K.asm("ldi s14, #1", "alu s13, s13, s14, #0x1") + [K.NOP]
    return w + K.store(13, cnt) + [K.NOP]


def restore():
    lines = []
    for reg in ("s9", "s10", "s12", "s13", "s14"):
        lines += K.load24(int(reg[1:]), SCRATCH[reg]) if reg != "s13" else []
    lines += ["rimm R6, #%#x" % SCRATCH["R6"], "lda A13, #%#x" % SCRATCH["A13"]]
    # s13 last (load24 uses it as scratch); e1 after every store.
    lines += ["ldi s13, #%d" % K.sx24(SCRATCH["s13"]), "lde e1, #%#x" % SCRATCH["e1"]]
    return K.asm(*lines) + [K.NOP]


def displaced(q, n):
    return [syllables(IMAGE)[q + k] for k in range(n)]


def stub(q, ndisp, t, regs, disp):
    w = counter()
    for slot, spec in enumerate(regs):
        w += out(spec, slot)
    w += restore() + list(disp)
    back = (q + ndisp) - (t + len(w))
    w += [0x4020000B | (back & 0xFFFF) << 5, K.NOP, K.NOP]
    return w


def main():
    q, ndisp, t = (int(a, 0) for a in sys.argv[1:4])
    regs = sys.argv[4:]
    if not IMAGE:
        raise SystemExit("set IMAGE to the .x17i the patch goes into (for the displaced words)")
    print(" ".join("%08x" % w for w in stub(q, ndisp, t, regs, displaced(q, ndisp))))


if __name__ == "__main__":
    main()
