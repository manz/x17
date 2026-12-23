"""Five-hundred-and-sixty-fifth round: the group loop at a run of words, word by word.

Kit 564 has 0a0001d0 80a20017 fall into it with p1 clear.  mk126's stream-on, then kit 463's frame and dump:
  w<qqq>_<f><p>: one word alone, frame f, p all p (a branch that is taken gives no dump).
  c<nn>: silicon's registers at 1c000016 14050400 .. (ck139), then the first nn words, through 804a2f2c.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk565.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk191 import half  # noqa: E402
from mk550 import lda  # noqa: E402

S, E, R, A = ({1: 0x5, 2: 0x20, 4: 0x4, 5: 0x7e, 7: 0x1, 8: 0x1, 11: 0x2},
              {3: 0x31, 4: 0x1, 5: 0x480, 10: 0x285a, 11: 0x30, 12: 0x3a0, 14: 0xffff},
              {3: 0x31, 4: 0x31, 5: 0x1f, 6: 0x31, 7: 0x3a0, 9: 0x30, 12: 0x1, 13: 0x110},
              {1: 0x7e, 3: 0x31, 4: 0x1, 7: 0x31, 8: 0x1, 9: 0x1, 10: 0x31, 12: 0x480, 15: 0x1})
P = (3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15)
Y = {0x129E: 5, 0x13C5: 2, 0x10D2: 0, 0x10D3: 0, 0x10D4: 0, 0x10D5: 0, 0: 0}
WORDS = [("1c00001614050400", [0x1C000016, 0x14050400, 0x42020742]),
         ("d086941602304507", [0xD0869416, 0x02304507, 0x60002000]),
         ("000a245134c41b00", [0x000A2451, 0x34C41B00]),
         ("d08691c400000505", [0xD08691C4, 0x00000505, 0x00040000, 0x00680000, 0x10000000, 0x81040080]),
         ("2fa011d700060400", [0x2FA011D7, 0x00060400, 0x4400000A]),
         ("002001d60000a440", [0x002001D6, 0x0000A440, 0xA0C20300]),
         ("00000017320601a0", [0x00000017, 0x320601A0, 0x4004DF40]),
         ("408007e8", [0x408007E8]),
         ("426800c7", [0x426800C7]),
         ("450201c5", [0x450201C5]),
         ("c400001800000242", [0xC4000018, 0x00000242, 0x20000010, 0xA022AB80]),
         ("1c00001800010001", [0x1C000018, 0x00010001, 0x00004008, 0x61D53E85]),
         ("804a2f2c", [0x804A2F2C]),
         ("082a09cb01", [0x082A09CB]),
         ("445ffecb", [0x445FFECB]),
         ("400000053c", [0x40000005]),
         ("400000053d", [0x40000005]),
         ("8040001800001002", [0x80400018, 0x00001002, 0x60000000, 0xA022EC00]),
         ("201537704017210d", [0x20153770, 0x4017210D]),
         ("81d1216b", [0x81D1216B]),
         ("802e7e2c", [0x802E7E2C]),
         ("45e0014b", [0x45E0014B]),
         ("400000053e", [0x40000005]),
         ("400000053f", [0x40000005]),
         ("00000016c5040001", [0x00000016, 0xC5040001, 0x4000E0C0]),
         ("802e7e2c01", [0x802E7E2C]),
         ("445fff8b", [0x445FFF8B]),
         ("4000000540", [0x40000005]),
         ("4000000541", [0x40000005]),
         ("802c2f6c", [0x802C2F6C]),
         ("0400b808", [0x0400B808]),
         ("43640447", [0x43640447]),
         ("02c1a012a0000003", [0x02C1A012, 0xA0000003]),
         ("000000020000011000c00000", [0x00000002, 0x00000110, 0x00C00000, 0x106814A7, 0x00000810, 0x05800800]),
         ("20155e104014010d", [0x20155E10, 0x4014010D]),
         ("05830017120b00c0", [0x05830017, 0x120B00C0, 0x400000FA]),
         ("b886900400000507", [0xB8869004, 0x00000507, 0x01400000, 0x78400005, 0x00000810, 0x1B002400]),
         ("42a40d67", [0x42A40D67]),
         ("408007e801", [0x408007E8]),
         ("8050aeac01", [0x8050AEAC]),
         ("803aaeac", [0x803AAEAC]),
         ("082a09cb02", [0x082A09CB]),
         ("445ff58b", [0x445FF58B])]


def route():
    out = [w for a, v in Y.items() for w in half(a, v)]
    for k in range(1, 16):
        out += K.asm(*K.load24(k, S.get(k, 0)), "lde e%d, #%#x" % (k, E.get(k, 0)), "rimm R%d, #%#x" % (k, R.get(k, 0)))
        if k != 13:
            out += lda(k, A.get(k, 0))
    return out + K.asm(*["x18.pset p%d" % k for k in P]) + [K.NOP] * 2


def rows():
    out = [("w%s_%s%d" % (q, f, p), ENABLE + mk463.kit(w, f == "B", p)) for q, w in WORDS if w != [K.NOP] for f in "AB" for p in (0, 1)]
    head = [q for q, _ in WORDS].index("082a09cb01")
    return out + [("c%02d" % n, ENABLE + mk463.kit(route() + [x for _, w in WORDS[:n] for x in w], False, 0)) for n in range(head + 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out565"))
