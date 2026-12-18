"""Where 1239's post-halt yd = 1 comes from.  posthalt.py's arm 2 reads its flag (Y:0x7F0 = 1)
with ldy before the paint, so the halt may not be the cause: ldy may set yd.  Here the paint is
the yd reader (1240): with s13 = s11 = 0 both its s results are yd's 16 bits.

  h_fFFFF   two arms (sm1run -2 0): arm 1 sets the flag to FFFF and halts; arm 2 reads it with
            ldy (as before), seeds, s13 = s11 = 0, paint.  yd = FFFF says ldy set it; 1 says
            the halt did.
  n_ldy_V   one arm: Y:0x7E0 = V, ldy s12 from it, seeds, s13 = s11 = 0, paint.
  n_plain   one arm: seeds, s13 = s11 = 0, paint (yd from reset).
Read 304 bytes; s5 and s11 are the sweep dump's slots 4 and 10.

    python3 -I posthalt3.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SW = _load("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
SH = _load("shadow_mk", os.path.join(HERE, "mk.py"))
FL = _load("shadow_fields", os.path.join(HERE, "fields.py"))
PAINT = SH.painted(range(1, 7))
FLAGS = (0x5A5A, 0x0F0F, 0x0001)
LDY = (0x5A5A, 0x0F0F, 0x7FFF)


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def tail(index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
            + K.asm("ldi s13, #0", "ldi s11, #0") + [K.NOP, K.NOP] + PAINT + [K.NOP, K.NOP] + list(FL.dump()))


def two_arm(index, flag):
    entry = K.asm("lde e15, #%#x" % SH.FLAG) + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP, SH.PTST_S12]
    entry += K.asm("jmp #3, #14, %d" % (SH.ARM2 - len(entry)))
    entry += [K.NOP, K.NOP]
    arm1 = K.asm("ldi s15, #%d" % s16(flag)) + K.store(15, SH.FLAG) + [K.NOP] + K.asm("x17.halt") + [0] * 14
    q = dict(enumerate(entry + arm1))
    for i, x in enumerate(tail(index) + K.asm("x17.halt")):
        q[SH.ARM2 + i] = x
    return SH.zero_runs(K.lanes_bin(q), [SH.FLAG])


def n_ldy(index, v):
    pre = K.asm("ldi s9, #%d" % s16(v)) + K.store(9, 0x7E0) + [K.NOP]
    pre += K.asm("lde e15, #0x7e0") + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP]
    return pre + tail(index)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for i, flag in enumerate(FLAGS, 1):
            with open(os.path.join(out, "h_f%04x.bin" % flag), "wb") as g:
                g.write(two_arm(i, flag))
            f.write("%d h_f%04x two\n" % (i, flag))
        for v in LDY:
            i += 1
            K.write(out, "n_ldy_%04x" % v, n_ldy(i, v))
            f.write("%d n_ldy_%04x one\n" % (i, v))
        i += 1
        K.write(out, "n_plain", tail(i))
        f.write("%d n_plain one\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out_posthalt3"))
