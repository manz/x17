"""Four-hundred-and-twentieth round: AAC 0xED8 .. 0xEDF and p7.

Silicon sets p7 between 0xED3 and 0xEE2 on the route (ck37, ck43); x17 writes none there.  Kits
365 / 404 / 419 had 0xED8 clear p7 and 0xEDC .. 0xEDF leave it, one word at a time.  Every word
here sits in a bcc's delay slots, so no checkpoint can stop between them.  census.py's _a frame,
gen.py seeds, p all 0:
  x0_V      0xED8 alone with A8 <- 0 and X:[0] <- V (0 / 0x123): its route read is X:[0]
  seq_S_P   0xED8, 0xEDC, 0xEDE, 0xEDF in order (0xEDC's bcc on p8), seeds S, p all P
Read 292 bytes.  Wipe first.

    python3 -I mk420.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk411  # noqa: E402

ED8 = [0x08856819, 0x00004502, 0xB801F103, 0x89D20001]
SEQ = ED8 + [0xA0157010, 0x4014013B, 0x8016310B, 0x00000017, 0x17008000, 0xA0000162]


def x0(v):
    pre = K.asm("lda A1, #0", "ldi s2, #%#x" % v) + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    setup = K.asm("lda A8, #0", *K.p_all(0))
    body, _ = C.dump_a()
    return pre + C.seeds(False) + setup + [K.NOP] + ED8 + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("x0_%x" % v, x0(v)) for v in (0, 0x123)]
    rows += [("seq_%s_%d" % (s, p), mk411.kit(SEQ, s == "B", p)) for s in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out420"))
