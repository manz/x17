"""Sixty-third round: the repeating words as counted back-jumps.

The three x17sty words that repeat (0x381 61fcb804, 0x329 61fe7800, an MP3 init word 61ff3804) carry
S2[22:16] = 0x7C / 0x7E / 0x7F: -4 / -2 / -1 read as signed, landing on the bundle before them in
each decoder (0x37D, 0x327).  As a back-jump with two delay slots (0x384, 0x386), three passes give
silicon's e1 + 3 and R4 = s5 = 0x18; mk61 / mk62 hung because the landing bundles were missing.
mk62's layout, now with the landing bundles placed too:
  at37d     0x37D 30150450 40171008, 0x37F 20170450 40175009, 0x381, 0x384, 0x386; readout at 0x389
  at37d_p0  p10 clear
  at327     0x327 90168450 40173000, 0x329, 0x32C; readout at 0x32E
  at327_p0  p10 clear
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

W37D = [0x30150450, 0x40171008]
W37F = [0x20170450, 0x40175009]
W327 = [0x90168450, 0x40173000]


def main(out):
    os.makedirs(out, exist_ok=True)
    r381 = ["ldi s1, #0x480", "rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x144e"]
    r329 = ["rimm R4, #0x109f", "rimm R10, #2", "lde e1, #0x109f"]
    p37d = [(0x37D, W37D), (0x37F, W37F), (0x381, M61.W381), (0x384, M61.W384), (0x386, M61.W386)]
    p327 = [(0x327, W327), (0x329, M61.W329), (0x32C, M61.W32C)]
    files = [("at37d", p37d, 0x37D, 0x389, r381, M61.LIVE), ("at37d_p0", p37d, 0x37D, 0x389, r381, M61.LIVE - {10}),
             ("at327", p327, 0x327, 0x32E, r329, M61.LIVE), ("at327_p0", p327, 0x327, 0x32E, r329, M61.LIVE - {10})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, placed, start, oat, regs, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(M62.image(placed, start, oat, regs, ps))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out63"))
