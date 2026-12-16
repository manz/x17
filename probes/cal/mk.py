"""Calibration: where do X stores land for the host under sm1run -H?

The first kits stored results with stx through lda A17 and read X back at 0x22030000 + 4a
(chapter 2's map): every readback was 0 although the runs halted.  Answer: X lands as mapped;
the host's post-run restore zero-fills X before a separate -r read (read it with sm1run -w).  This file stores markers
through each path and halts; dump 0x22020000..0x2203FFFF and look for them.

  X:[A17 = 0x280] <- 0xC1A280   (lda A17, stx)           map says 0x22030A00
  X:[A1 = 0x210]  <- 0xC1A210   (seeded A1, stx)         map says 0x22030840
  X:[A1 + 1]      <- 0xC1A211   (x16.aset-free: lda A1, #0x211, stx)   0x22030844
  Y:0x700         <- 0x7A70     (st.y + wr pair, read back before)     0x22038E00
  Y:0x702/0x703   <- 0xB2C3D4 through kitlib.out_s (slot 1)            0x22038E04

    python3 -I mk.py OUTDIR
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    w = K.seeds()
    w += K.asm(*K.load24(6, 0xC1A280), "lda A17, #0x280", "stx A17, s6") + [K.NOP]
    w += K.asm(*K.load24(7, 0xC1A210), "stx A1, s7") + [K.NOP]
    w += K.asm(*K.load24(10, 0xC1A211), "lda A1, #0x211", "stx A1, s10") + [K.NOP]
    w += K.asm("ldi s11, #0x7A70") + K.store(11, 0x700) + [K.NOP]
    w += K.asm(*K.load24(12, 0xB2C3D4)) + K.out_s(12, 1)
    K.write(out, "cal", w)
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write(__doc__.split("\n\n")[2] + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
