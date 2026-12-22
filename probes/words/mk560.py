"""Five-hundred-and-sixtieth round: the words of AAC's short-window grouping, 0x50C .. 0x567.

Packet 3 is the first to run them (0x506 falls through on p3).  mk126's stream-on, then kit 463's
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

WORDS = """516 00600038 80030040 00028048 00000000
520 00000003 60180002 18108000 49000008 00004829 201d0000
514 1c0278f4 42000934
51a 00000003 60300002 18108000 01000008 00004001 001d0000
526 00000003 60000002 18108000 01000008 00004001 001d0000
50c 8050266b
50d 80162aab
50e 23c00012 28080010
513 48000fc6
52f 410278e6
531 00000002 00000048 00006000 04900000 00007019 c0020800
537 20950004 60300519 78106000 01200008 00104003 05c00000
53d 20002004 6018051b 18106000 83000008 00104005 01c00000
543 00000003 60000002 18106000 85800008 00004005 001cc000
549 803420cb
54a 23a00012 26080000
54e 4100024a
54f 42000019 00060614 0a6a2000 21d60000
553 00000003 00400000 1d800000 10082800 278e0000 00a0c100
559 80628eac
55a 40ac9327
55b 402004a7
55c 00000010 a0064840
55e 00018410 00020000
560 28000012 a8551535
564 40640667
567 6040c3eb"""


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
