"""Sixty-third round: the repeating words as counted back-jumps.

The three x17sty words that repeat (mk61's wa ending 61fcb804, wd ending 61fe7800, and 61ff3804)
carry S2[22:16] = 0x7C / 0x7E / 0x7F: -4 / -2 / -1 read as signed, which lands the first two on
wf and wh below.  As a back-jump with two delay slots (wb, wc), three passes give silicon's
e1 + 3 and R4 = s5 = 0x18; mk61 / mk62 hung because the landing bundles were missing.  mk62's
layout, now with the landing bundles placed too:
  ata     wf 30150450 40171008 at q 30150450 40171008, wg 20170450 40175009 at q 20170450 40175009, then mk61's wa, wb, wc
          at q 28200017 60012d50 .., 04040230 50177000, 20004017 28002500 ..; readout at q b8029cf6 f3000000 ..
  ata_p0  p10 clear
  atb     wh 90168450 40173000 at q 90168450 40173000, then mk61's wd, we at q 20003017 600105d1 .., 04040230 48173000; readout at q 40c00648
  atb_p0  p10 clear
Entry is the first placed bundle.  Read 32 bytes (mk61's slots; e2 is not read).

    python3 -I mk63.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk62", os.path.join(HERE, "mk62.py"))
M62 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M62)
M61 = M62.M61

WF = [0x30150450, 0x40171008]
WG = [0x20170450, 0x40175009]
WH = [0x90168450, 0x40173000]


def main(out):
    os.makedirs(out, exist_ok=True)
    ra = ["ldi s1, #0x480", "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x144e"]
    rb = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    pa = [(0x37D, WF), (0x37F, WG), (0x381, M61.WA), (0x384, M61.WB), (0x386, M61.WC)]
    pb = [(0x327, WH), (0x329, M61.WD), (0x32C, M61.WE)]
    files = [("ata", pa, 0x37D, 0x389, ra, M61.LIVE), ("ata_p0", pa, 0x37D, 0x389, ra, M61.LIVE - {10}),
             ("atb", pb, 0x327, 0x32E, rb, M61.LIVE), ("atb_p0", pb, 0x327, 0x32E, rb, M61.LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, placed, start, oat, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(M62.image(placed, start, oat, regs, ps))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out63"))
