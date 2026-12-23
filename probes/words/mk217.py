"""Two-hundred-and-seventeenth round: what ends the 406cc0a7 loop at e11 0.

With 1420 .. 1428 x17 runs the 406cc0a7 loop the silicon way, but never leaves it: silicon makes 49
passes a round (e11 0x31 -> 0), x17 counts e11 through 0 and on.  a2000010 be07636d (1414: e11 - 1, e13 <-
e15 + R1, no jump) was measured with e11 well above 1.  The other exits on the route are 491b816d's
ptst p2 (feeding 486196eb's jmp mode 3) and 043cd808's br p1.  Each file: kit 216's frame (seeds, R1
.. R15 0, p prog: p0..p4, p6, p8, p10, p12..p14; the word; fifteen Rk += 1 markers; a jump to kit
177's readout).  A timeout is a jump out of the frame (a2000010 be07636d's bcc, if taken, goes back).
Read 276 bytes.
  aa4_e11_2   a2000010 be07636d, e11 2
  aa4_e11_1   a2000010 be07636d, e11 1 (-> 0)
  aa4_e11_0   a2000010 be07636d, e11 0
  aa8_e11_0   491b816d, e11 0, p2 0
  aa8_e11_5   491b816d, e11 5, p2 0
  aa8_e11_ff  491b816d, e11 0xFFFF, p2 0

    python3 -I mk217.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P  # noqa: E402
from mk216 import frame  # noqa: E402

WA2000010BE07636D = [0xA2000010, 0xBE07636D]
W491B816D = [0x491B816D]
NO_P2 = tuple(k for k in PROG_P if k != 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("a2000010be07636d_e11_2", frame(WA2000010BE07636D, over=("lde e11, #2",))),
        ("a2000010be07636d_e11_1", frame(WA2000010BE07636D, over=("lde e11, #1",))),
        ("a2000010be07636d_e11_0", frame(WA2000010BE07636D, over=("lde e11, #0",))),
        ("491b816d_e11_0", frame(W491B816D, ps=NO_P2, over=("lde e11, #0",))),
        ("491b816d_e11_5", frame(W491B816D, ps=NO_P2, over=("lde e11, #5",))),
        ("491b816d_e11_ff", frame(W491B816D, ps=NO_P2, over=("lde e11, #-1",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out217"))
