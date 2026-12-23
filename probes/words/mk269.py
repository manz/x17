"""Two-hundred-and-sixty-ninth round: 00c00019 66041006 .. and 00e00018 08428004 .., the body of 1d0330e3 00000018 ..'s repeat.

On silicon 1d0330e3 00000018 .. (a slot of 00000122 00000108 ..'s jump) repeats 00c00019 66041006 02d80000 06543000 and
00e00018 08428004 0002ac00 02040000 e5 + 1 = 0x3FF times; x17 runs them through generic
decodes nothing has checked.  Kit 216's frame (seeds, R zeroed, the word, fifteen R markers).
Read 276 bytes.
  b36_prog b36_p0 b36_p1    00c00019 66041006 .., p prog / all clear / all set
  b36_e                     00c00019 66041006 .., p prog; e1 0x2A71, e3 0x1F, R6 0xFFE4, A12 0x480, A8 0x481, s6 3
  b3a_prog b3a_p0 b3a_p1    00e00018 08428004 .. likewise
  b3a_e                     00e00018 08428004 .., the same state as b36_e
  pair_e                    00c00019 66041006 .., 00e00018 08428004 .., the same state

    python3 -I mk269.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import ALL_P  # noqa: E402

W00C0001966041006 = [0x00C00019, 0x66041006, 0x02D80000, 0x06543000]
W00E0001808428004 = [0x00E00018, 0x08428004, 0x0002AC00, 0x02040000]
ST = ("lde e1, #0x2a71", "lde e3, #0x1f", "rimm R6, #0xffe4", "lda A12, #0x480", "lda A8, #0x481",
      "ldi s6, #3")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = []
    for name, w in (("00c0001966041006", W00C0001966041006), ("00e0001808428004", W00E0001808428004)):
        files += [(name + "_prog", frame(w)), (name + "_p0", frame(w, ps=())), (name + "_p1", frame(w, ps=ALL_P)),
                  (name + "_e", frame(w, over=ST))]
    files.append(("pair_e", frame(W00C0001966041006 + W00E0001808428004, over=ST)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out269"))
