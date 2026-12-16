"""P1: does the x03 tap row's e counter run, and where does its p write land?

x03 jumps with w2[28] = 1 also run the counter e<2*w4[2:0] + w3[31]> <- e<w3[26:23]> - 1 and
write p<w2[16:13]> <- (e > 0, signed 16) (349, 675, 915, 922), measured on mode-0 rows.  On the
tap row (mode 5) a self-jump never ended (682); the tap template leaves w2[16:13] = 0, and
index 0 writes nothing on mode 0.  Hypothesis: the tap row writes p<w2[16:13]> like mode 0.

Every variant: the tap (sL = s3 from X:[A1], A1 += 1, {s12:s11} += 2 s3 s7) with the counter
e5 <- e5 - 1, jumping (sense set) to q + 3 on p<w5[17:14]>, the same q as the fall-through.
Results in slot i (kitlib: Y:0x700 + 2i, 0x701 + 2i): 0 e5, 1..15 p1..p15, 16 A1, 17 s11, 18 s12.

    python3 -I mk.py OUTDIR
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

TAP = K.asm("x03.tap s3, #1, s7, s12, s11")


def counted(pd, k=15, off=3, src=5, dst=5):
    w = list(TAP)
    w[1] = (w[1] & ~(0x7FF << 18)) | (off & 0x7FF) << 18
    w[2] |= 1 << 28 | 1 << 27 | pd << 13
    w[3] = (w[3] & ~(0xF << 23 | 1 << 31)) | src << 23 | (dst & 1) << 31
    w[4] = (w[4] & ~7) | dst >> 1
    w[5] = (w[5] & ~(0xF << 14)) | k << 14
    return w


def body(pre, word):
    w = K.seeds() + K.asm("ldi s15, #0x100", "stx A1, s15", *pre) + [K.NOP, K.NOP]
    w += word + [K.NOP, K.NOP, K.NOP]
    w += K.out_e(5, 0)
    for k in range(1, 16):
        w += K.out_p(k, k)
    return w + K.out_a(1, 16) + K.out_s(11, 17) + K.out_s(12, 18)


def main(out):
    os.makedirs(out, exist_ok=True)
    clr = K.p_all(0)
    v = {
        "t0_base": (clr, TAP, "the plain tap: e5 = 1050, p all 0, A1 = 211"),
        "t1_pd0": (clr, counted(0), "counter on, p index 0 (the template's): e5 = 104f if the counter runs; p all 0"),
        "t2_pd3": (clr, counted(3), "p3 = 1 (e5 = 104f > 0) if the tap row writes p<w2[16:13]>"),
        "t3_pd8": (clr, counted(8), "p8 = 1, the rest 0"),
        "t4_pd13": (clr, counted(13), "p13 = 1, the rest 0"),
        "t5_pd3_zero": (clr + ["x18.pset p3", "lde e5, #1"], counted(3),
                        "e5 1 -> 0: p3 1 -> 0 (e > 0 false), e5 = 0"),
    }
    lines = ["# P1 tap-count: slot i: 0 e5, 1..15 p1..p15, 16 A1, 17 s11, 18 s12; read 76 bytes",
             "# 'expect' is the hypothesis (tap row = mode 0's counter); the alternatives say what else means"]
    for name, (pre, word, note) in v.items():
        K.write(out, name, body(pre, word))
        lines.append("%s: %s" % (name, note))
        lines.append("  word %s" % " ".join("%08x" % x for x in word))
    # The loop: offset 0 on p3, p3 = 1 and e5 = 3: 4 passes if p3's write is seen one pass late.
    loop = counted(3, k=3, off=0)
    K.write(out, "t6_loop4", body(clr + ["x18.pset p3", "lde e5, #3"], loop))
    lines += ["t6_loop4: self-jump on p3, e5 = 3, p3 = 1: 4 passes -> A1 = 214, e5 = ffff, p3 = 0.",
              "  A hang (timeout) means the write is not seen on this row even with w2[16:13] = 3.",
              "  word %s" % " ".join("%08x" % x for x in loop),
              "# alternatives: e5 = 1050 everywhere -> the tap row has no counter; e5 = 104f with p all 0 ->",
              "#   the counter runs but p lands elsewhere or nowhere (scan 1..15); A1 = 210 -> the tap did not step."]
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
