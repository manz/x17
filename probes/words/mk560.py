"""Five-hundred-and-sixtieth round: the words of the short-window grouping, a run of words.

Packet 3 is the first to run them (88001804 01800518 .. falls through on p3).  mk126's stream-on, then kit 463's
frame A, one word and its dump, the stream 0xA5 repeated:
  <qqq>_<p>: the word at 0xqqq, p all 0 / 1.  Plain jumps and nops are left out.
A taken jump leaves the dump cut or empty.  Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk560.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402

WORDS = """0060003880030040 00600038 80030040 00028048 00000000
0000000360180002 00000003 60180002 18108000 49000008 00004829 201d0000
1c0278f442000934 1c0278f4 42000934
0000000360300002 00000003 60300002 18108000 01000008 00004001 001d0000
000000036000000218108000 00000003 60000002 18108000 01000008 00004001 001d0000
8050266b 8050266b
80162aab 80162aab
23c0001228080010 23c00012 28080010
48000fc6 48000fc6
410278e6 410278e6
0000000200000048 00000002 00000048 00006000 04900000 00007019 c0020800
2095000460300519 20950004 60300519 78106000 01200008 00104003 05c00000
200020046018051b 20002004 6018051b 18106000 83000008 00104005 01c00000
000000036000000218106000 00000003 60000002 18106000 85800008 00004005 001cc000
803420cb 803420cb
23a0001226080000 23a00012 26080000
4100024a 4100024a
4200001900060614 42000019 00060614 0a6a2000 21d60000
0000000300400000 00000003 00400000 1d800000 10082800 278e0000 00a0c100
80628eac 80628eac
40ac9327 40ac9327
402004a7 402004a7
00000010a0064840 00000010 a0064840
0001841000020000 00018410 00020000
28000012a8551535 28000012 a8551535
40640667 40640667
6040c3eb 6040c3eb"""


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [(q, [int(x, 16) for x in w], p) for q, *w in (r.split() for r in WORDS.splitlines()) for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (q, w, p) in enumerate(rows, 1):
            name = "%s_%d" % (q, p)
            K.write(out, name, ENABLE + mk463.kit(w, False, p))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out560"))
