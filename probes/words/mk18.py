"""Eighteenth round: a bcc with a head ALU word, and 1252's word with other fields.

wa     0014c210 40180008: bcc (low5 0x10) on p<S[18:15]> = p0 (always), S[8:0] = 8 (q + 0x20 by
       x17's rule), with a head ALU word into s<h[18:15]> = s9 whose code x17 lacks.
       wa_sJ: seeds J, the word at W, two nops, nops up to W + 0x20 with `ldi s12, #0xfa1` as
       the first of them (it runs only on a fall-through), then the sweep dump from W + 0x20.
       s9 = the head ALU; s12 = 0xFA1 means no jump; MARK 2fa00012 2c080000 means it landed elsewhere.
wb     0102f2d7 020c0000 80500604: 1252's word (01a2f2b7, s13 <- A1) with h[24:21] = 8 and h[8:5]
       = 6.  wb_sJ: mk11's regs files (A1 = seed).
All 312 bytes, one arm.

    python3 -I mk18.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
SW, FL = MK.SW, MK.FL

WA = [0x0014C210, 0x40180008]
WB = [0x0102F2D7, 0x020C0000, 0x80500604]


def bcc_file(j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + K.asm(*K.p_all(0))
    w += [K.NOP, K.NOP]
    at = len(w)
    w += WA + [K.NOP, K.NOP] + K.asm("ldi s12, #0xfa1")
    w += [K.NOP] * (at + 0x20 - len(w))
    return w + list(FL.dump())


def regs(word, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + K.asm(*K.p_all(0))
    return w + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for j in (0, 1, 2):
        files.append(("wa_s%d" % j, lambda i, j=j: bcc_file(j, i)))
    for j in (0, 1, 2):
        files.append(("wb_s%d" % j, lambda i, j=j: regs(WB, j, i)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, make) in enumerate(files, 1):
            K.write(out, name, make(i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out18"))
