"""Three-hundred-and-thirty-ninth round: check mk338's backward frame, and that 10808017 20000000 .. / 00000017 96330060 ..'s
jumps are relative.

Kit 338's b frame read 0x107 for 10808017 20000000 .. (p9) and 0x11B for 00000017 96330060 .. (p all clear): - 0x207 and
- 0x21B if the frame counts right, but its control (1124's word) fell through there.
  c_jmp     control: the kits' own jmp (4020000b, q - 0x207) at q 0x3E00 in mk338's b frame:
            s9 = 0x3D00 - (0x3E00 - 0x207) = 0x107.
  m_Q       the word at q 0x3C00, slide 0x180 .. 0x3B00: relative - 0x207 / - 0x21B read
            0x107 / 0x11B again; an absolute target (0x3BF9 / 0x3BE5) lands past the slide and
            times out.
Read 4 bytes.  Wipe first.

    python3 -I mk339.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk338 import WORDS, backward  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("c_jmp", backward([0x4020000B | ((-0x207) & 0xFFFF) << 5], ()))]
    for q in (0x1080801720000000, 0x0000001796330060):
        word, ps = WORDS[q]
        files.append(("m_%x" % q, backward(word, ps, at=0x3C00, hi=0x3B00)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out339"))
