"""Two-hundred-and-sixty-sixth round: 00000122 00000108 .. to 1d0330e3 00000018 .. from x17's whole state at 00000122 00000108 ...

A MARK word at 10c00137 9006a800 .. stayed in P and never ran in packet 0 while 00000122 00000108 .. runs, yet every frame so
far (p prog / clear / set, kit 261's partial program state, kit 265's e8 / e14 / e5) ran 0xB27 ->
10c00137 9006a800 .. straight.  Here every s, e, R, A1 .. A15 and p is set as x17 has it at 00000122 00000108 .. (which matched
silicon's 00000122 00000108 .. fingerprints), then 00000122 00000108 .., 10c00137 9006a800 .., 1d0330e3 00000018 .. at their offsets and kit 216's fifteen
markers.  Kit 216's frame (OUT 0x200).  Read 276 bytes.
  full        that state
  full_p4     p4 set too
Markers below their base + 1 (R1 0x880, R2 0x60, R3 0x31, R7 1, R10 1, R11 0x400, others 0, plus
1d0330e3 00000018 ..'s R1 / R2 writes) or a timeout name a jump out of 00000122 00000108 .. to 1d0330e3 00000018 ...

    python3 -I mk266.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402

S = {3: 0x1F, 4: 4, 6: 0xFFFFE1, 7: 0x1F, 8: 1}
E = {1: 0x2A70, 2: 0x2A70, 3: 0x1F, 4: 0x13C8, 5: 0x31, 6: 0x31, 7: 0x60, 8: 0x3FF, 9: 0x3FD,
     10: 0x2E6F, 11: 0, 12: 0x3FF, 13: 0x11F, 14: 0xFFFF, 15: 0x13CE}
R = {1: 0x880, 2: 0x60, 3: 0x31, 7: 1, 10: 1, 11: 0x400}
A = {1: 0x6C0, 2: 0, 3: 0x31, 4: 1, 5: 0x661, 6: 0x880, 7: 0xC80, 8: 0x480, 9: 1, 10: 0x31, 11: 0,
     12: 0x480, 13: 0, 14: 0, 15: 1}
PS = (3, 5, 6, 8, 10, 12, 13, 14)


def state():
    lines = []
    for k in range(1, 16):
        lines += K.load24(k, S.get(k, 0)) if k != 13 else []
    lines += K.load24(13, 0)
    lines += ["lde e%d, #%d" % (k, v - 0x10000 if v & 0x8000 else v) for k, v in E.items()]
    lines += ["rimm R%d, #%#x" % (k, v) for k, v in R.items()]
    lines += ["lda A%d, #%#x" % (k, v) for k, v in A.items()]
    return tuple(lines)


def run(ps):
    mk216.OUT = 0x200
    try:
        return frame(W0000012200000108 + W10C001379006A800 + W1D0330E300000018, ps=ps, over=state())
    finally:
        mk216.OUT = 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("full", run(PS)), ("full_p4", run(tuple(sorted(PS + (4,))))))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out266"))
