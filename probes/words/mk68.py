"""Sixty-eighth round: how do three words split their writes between s3 and s5?

x17's model of the first leaves s5 0x6016 and s9 1 where silicon differs.  mk11's regs files
(seeds 0 / 1, p all 0), plus a file with s3 0x7154, s5 0x5154 (rest as mk11 seeds 0), 312 bytes
each:
  wa_sJ / wa_dec   9ca32436 00045335 0a0000b8
  wb_sJ / wb_dec   1ca01016 00145350 e61a2b00 (1270: e1 <- 0x80)
  wc_sJ / wc_dec   9c02e52e 30040555 (ld0e s0, #0x1729, #2)

    python3 -I mk68.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL = M11.SW, M11.FL

WORDS = {"wa": [0x9CA32436, 0x00045335, 0x0A0000B8], "wb": [0x1CA01016, 0x00145350, 0xE61A2B00], "wc": [0x9C02E52E, 0x30040555]}


def dec(word, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + M11.prep(0)
    w += K.asm("ldi s3, #0x7154", "ldi s5, #0x5154") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + word + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in WORDS.items():
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), M11.regs(word, j, 0, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))
            i += 1
            K.write(out, "%s_dec" % name, dec(word, i))
            f.write("%d %s_dec one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out68"))
