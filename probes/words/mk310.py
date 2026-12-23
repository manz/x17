"""Three-hundred-and-tenth round: c0000016 00040007 .. .. 0x443 with the stream's first bits set.

Silicon's packet 0 runs c0000016 00040007 .. .. 0x443 twice: the first time on to 0a00004c, the second (A15 7 after
c0000016 00040007 ...getb) through 00000000 56900000 ..'s jump to 3fc00012 30080030 (p3 1 there).  1c029538 00000002 .. is read as writing p3
from 1c05d835 300039b2's s0 (p6?), 0x443 as jr +0x15A4 if p3.  But 0x423 set p6 on the first pass too
(A15 1), where 0x443 did not jump, so p3 <- p6 cannot be the rule.  The program's words
c0000016 00040007 .. to 4c05da66 verbatim from the stream-on enable (kit 126), then p3, p6, p7, p10, A15 out.
Read 20 bytes (a timeout in the j_ files = 0x443 jumped).
  NAME_STREAM   body c0000016 00040007 .. to 4c05da66; stream ff (A15 7 MSB-first), 00 (0), 20 (001: 1),
                80 (100: 4 MSB-first, 1 LSB-first)
  j_STREAM      the same plus 0x443 (00000000 56900000 00000000 60000003 30000061 00000010
                00000000) and its two delay bundles as nops

    python3 -I mk310.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402

STREAMS = (("ff", b"\xff"), ("00", b"\x00"), ("20", b"\x20"), ("80", b"\x80"))
W0000000056900000 = [0x00000000, 0x56900000, 0x00000000, 0x60000003, 0x30000061, 0x00000010, 0x00000000]


# The decoder's q a run of words.
BODY = [
    0xC0000016, 0x00040007, 0xE0000020, 0x3FC00012, 0x2C080000, 0x3FC00012,
    0x2E080008, 0x1C05D835, 0x300039B2, 0x3FC00012, 0x34080020, 0x1C029538,
    0x00000002, 0x8500C0C0, 0x60000009, 0x00000014, 0x02005400, 0x08029550,
    0x60248281, 0x08029570, 0x60248181, 0x080295D0, 0x60248081, 0x08029610,
    0x60248301, 0x4405D7E6, 0x41D23029, 0x4405D806, 0x40002229, 0x40002889,
    0x4C05D9E6, 0x40C0026A, 0x4C05DA26, 0x4180026A, 0x4C05DA66,
]


def kit(jump):
    body = list(BODY)
    if jump:
        body += W0000000056900000 + [K.NOP] * 2
    out = K.out_p(3, 0) + K.out_p(6, 1) + K.out_p(7, 2) + K.out_p(10, 3) + K.out_a(15, 4)
    return K.seeds() + ENABLE + body + [K.NOP, K.NOP] + out


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for jump in (False, True):
            for tag, b in STREAMS:
                name = ("j_" if jump else "") + tag
                K.write(out, name, kit(jump))
                with open(os.path.join(out, name + ".stream"), "wb") as s:
                    s.write(b * 256)
                i += 1
                f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out310"))
