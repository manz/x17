"""Twenty-fifth round: what a bcc writes besides its branch.

fact 111 left a bcc's side writes OPEN ("s<head[18:15]> and s<1 << b> for S[9 + b] are written").
1259's bcc a0062220 left s1 = 1.  A decoder's bcc 00200010 60848030 (p9, #0x30) zeroes s1 on silicon
where x17 changes only e6.  Regs dumps (mk11's layout, 312 bytes), the bcc at W with its two delay
nops and then the dump placed so a taken branch (W + 4 * S[8:0]) also lands on the dump:
  b17d_sJ_pP   00200010 60848030, seeds J, p all P
  b2089_s0_p0  00000010 a0062220 (1259's first bcc), p all 0
Read 312 bytes.

    python3 -I mk25.py [OUTDIR]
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


def file(word, j, p, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + K.asm(*K.p_all(p))
    w += [K.NOP, K.NOP]
    at = len(w)
    target = at + 4 * (word[1] & 0x1FF) + ((word[0] >> 30) & 1)
    w += word + [K.NOP, K.NOP]
    w += [K.NOP] * (target - len(w))
    return w + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    b17d, b2089 = [0x00200010, 0x60848030], [0x00000010, 0xA0062220]
    files = [("b17d_s%d_p%d" % (j, p), b17d, j, p) for j, p in ((0, 0), (0, 1), (1, 0))]
    files.append(("b2089_s0_p0", b2089, 0, 0))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, j, p) in enumerate(files, 1):
            K.write(out, name, file(word, j, p, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out25"))
