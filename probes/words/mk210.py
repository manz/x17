"""Two-hundred-and-tenth round: which of a run of words feeds 549a096d's ptst p5.

Kit 209: the body a run of words + jump + ldi / ptst / br fell through (p5 0, as the program);
from 0xAA7 on it was taken (p5 1).  Each file is kit 209's body with one word left out (or
from_aa7 with R1 0), same frame and state.  Read 276 bytes (s12 slot 11, p5 slot 58).
  no_aa1     without 0xAA1 rop e11 <- e6 (402016c7)
  no_aa2     without 7c0279c6 lde e15, #0x13ce 7c0279c6
  no_aa3     without 406cc0a7 rop R1 <- e5 (406cc0a7)
  no_aa4     without a2000010 be07636d bcc a2000010 be07636d
  no_aa6     without 404003aa ldy.r s0, e13, R1 (404003aa)
  aa7_r0     from 0xAA7 on, R1 0

    python3 -I mk210.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk209  # noqa: E402

AA1, AA2, AA3, WA2000010BE07636D, AA6 = [0x402016C7], [0x7C0279C6], [0x406CC0A7], [0xA2000010, 0xBE07636D], [0x404003AA]
TAIL = [0x4C2E2107, 0x491B816D]


def main(out):
    os.makedirs(out, exist_ok=True)
    parts = [AA1, AA2, AA3, WA2000010BE07636D, AA6]
    files = []
    for name, skip in (("no_aa1", 0), ("no_aa2", 1), ("no_aa3", 2), ("no_aa4", 3), ("no_aa6", 4)):
        body = [w for i, p in enumerate(parts) if i != skip for w in p] + TAIL
        files.append((name, mk209.frame(body)))
    mk209.STATE = [x for x in mk209.STATE if not x.startswith("rimm R1")] + ["rimm R1, #0"]
    files.append(("aa7_r0", mk209.frame(TAIL)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out210"))
