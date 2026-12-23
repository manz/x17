"""What a halt or a hang leaves behind that changes the painted x00 (1235, 1237).  In normal flow
the paint gives s5 = 0xD23, s11 = 0xFCB740 from kitlib's seeds; after a halt (1235's carry) or
right after a hanging file (fields c_w3_b05) it gave s5 = 0xF23, s11 = 0xFCBF63.

Every file runs the paint in normal flow from a known state, then the sweep's dump (304 bytes).
NAME_J uses fields.py's seed set J (0..3); the tags change one thing before the paint:
  s8, s15   that register set to 0x100 after the seeds (01764c02 00000118 .. = s8, 0xF23 = s15 are suspects)
  xd        xd set by a pure X load of 0x555 (x03.tap0 from X:[A4], A4 then reseeded)
  yd        yd set by a Y read of 0x777 (yld10 from Y:[e14], e14 then reseeded)

  n_*   one arm.
  h_*   two arms, run with sm1run -2 0 and read 304 bytes: arm 1 sets the flag Y:0x7F0 and
        halts at once (zero shadow); arm 2 sees the flag and jumps to q 0x800, where the seeds,
        the tag and the paint run.  Slot 74 is 0x600D only if arm 2 got there.
  z*_*  one arm, in glob order: z1_hang is fields' c_w3_b04 (hangs on silicon), z2_n0 runs
        right after it; z3_hang again, then z4_n0_s8, z5_hang, z6_n0_s15.  Run the z files
        in that order with a reset between, as kitrun.sh does.

    python3 -I posthalt.py [OUTDIR]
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
HANG = list(PAINT)
HANG[3] ^= 1 << 4


def tag_words(tag, j):
    if tag == "s8":
        return K.asm("ldi s8, #0x100")
    if tag == "s15":
        return K.asm("ldi s15, #0x100")
    if tag == "xd":
        return K.asm("ldi s9, #0x555", "stx A4, s9", "x03.tap0 s9, #4, s0, s0, s0", "lda A4, #%#x" % A4[j],
                     "ldi s9, #%d" % S9[j])
    if tag == "yd":
        return (K.asm("ldi s9, #0x777") + K.store(9, 0x7E0) + K.asm("lde e14, #0x7e0", "yld10 s9, e14")
                + [K.NOP] + K.asm("lde e14, #%#x" % E14[j], "ldi s9, #%d" % S9[j]))
    return []


def _seed_vals():
    a4, s9, e14 = [], [], []
    for j in range(4):
        rnd = FL._lcg(j)
        for k in range(1, 16):
            if j == 0:
                s, e, a = 0x100 * k + 0x23, 0x1000 + 0x10 * k, 0x200 + 0x10 * k
            elif j == 1:
                s, e, a = 0x351 * k - 0x2000, 0x2000 + 0x31 * k, 0x400 + 0x27 * k
            else:
                s, e, a, _ = (next(rnd) & 0xFFFF for _ in range(4))
                s = s - 0x10000 if s & 0x8000 else s
            if k == 4:
                a4.append(a & 0xFFFF)
            if k == 9:
                s9.append(s)
            if k == 14:
                e14.append(e & 0xFFFF)
    return a4, s9, e14


A4, S9, E14 = _seed_vals()


def body(j, tag, bundle=PAINT):
    return list(FL.seed_set(j)) + tag_words(tag, j) + [K.NOP, K.NOP] + list(bundle) + [K.NOP, K.NOP] + list(FL.dump())


def one_arm(index, j, tag, bundle=PAINT):
    return SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + body(j, tag, bundle)


def two_arm(index, j, tag):
    entry = K.asm("lde e15, #%#x" % SH.FLAG) + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP, SH.PTST_S12]
    entry += K.asm("jmp #3, #14, %d" % (SH.ARM2 - len(entry)))
    entry += [K.NOP, K.NOP]
    arm1 = K.asm("ldi s15, #1") + K.store(15, SH.FLAG) + [K.NOP] + K.asm("x17.halt") + [0] * 14
    q = dict(enumerate(entry + arm1))
    arm2 = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + body(j, tag) + K.asm("x17.halt")
    for i, x in enumerate(arm2):
        q[SH.ARM2 + i] = x
    return SH.zero_runs(K.lanes_bin(q), [SH.FLAG])


def file_list():
    out = []
    for j in range(4):
        out.append(("n_%d" % j, j, "", "one"))
        out.append(("h_%d" % j, j, "", "two"))
    for tag in ("s8", "s15", "xd", "yd"):
        out.append(("n_0_%s" % tag, 0, tag, "one"))
        out.append(("h_0_%s" % tag, 0, tag, "two"))
    out += [("z1_hang", 0, "", "hang"), ("z2_n0", 0, "", "one"), ("z3_hang", 0, "", "hang"),
            ("z4_n0_s8", 0, "s8", "one"), ("z5_hang", 0, "", "hang"), ("z6_n0_s15", 0, "s15", "one")]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, j, tag, kind) in enumerate(file_list(), 1):
            if kind == "two":
                with open(os.path.join(out, name + ".bin"), "wb") as g:
                    g.write(two_arm(i, j, tag))
            else:
                K.write(out, name, one_arm(i, j, tag, HANG if kind == "hang" else PAINT))
            f.write("%d %s set%d %s %s\n" % (i, name, j, tag or "-", kind))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out_posthalt"))
