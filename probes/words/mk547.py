"""Five-hundred-and-forty-seventh round: which word from a run of words clears p2.

Silicon matches x17's p1 .. p15 in packet 1 (p2 = 1) and never takes 4862ac2b's jump on p2
to 0a00002c; x17 does.  In packet 0 p2 is 0 there, so a clear would not show.  Kit 463's frames and
dump, each word alone (jumps and their slots left out):
  <q>_A_1, <q>_B_1: p all 1, first, in route order.
  <q>_z1: p all 1 and every s, e, R and A 0 (the route has most of them 0).
  <q>_A_0: p all 0.
Read 292 bytes.  Wipe first.

    python3 -I mk547.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402

WORDS = [
    (0x8005D84F20C38000, [0x8005D84F, 0x20C38000]),
    (0x41C00688, [0x41C00688]),
    (0xC000001600040007, [0xC0000016, 0x00040007, 0xE0000020]),
    (0x3FC000122C080000, [0x3FC00012, 0x2C080000]),
    (0x3FC000122E080008, [0x3FC00012, 0x2E080008]),
    (0x1C05D835300039B2, [0x1C05D835, 0x300039B2]),
    (0x3FC0001234080020, [0x3FC00012, 0x34080020]),
    (0x1C02953800000002, [0x1C029538, 0x00000002, 0x8500C0C0, 0x60000009]),
    (0x0000001402005400, [0x00000014, 0x02005400]),
    (0x0802955060248281, [0x08029550, 0x60248281]),
    (0x0802957060248181, [0x08029570, 0x60248181]),
    (0x080295D060248081, [0x080295D0, 0x60248081]),
    (0x0802961060248301, [0x08029610, 0x60248301]),
    (0x4405D7E6, [0x4405D7E6]),
    (0x41D23029, [0x41D23029]),
    (0x4405D806, [0x4405D806]),
    (0x40002229, [0x40002229]),
    (0x40002889, [0x40002889]),
    (0x4C05D9E6, [0x4C05D9E6]),
    (0x40C0026A, [0x40C0026A]),
    (0x4C05DA26, [0x4C05DA26]),
    (0x4180026A, [0x4180026A]),
    (0x4C05DA66, [0x4C05DA66]),
    (0x0000000056900000, [0x00000000, 0x56900000, 0x00000000, 0x60000003, 0x30000061, 0x00000010, 0x00000000]),
    (0x4C05DA86, [0x4C05DA86]),
    (0x4300026A, [0x4300026A]),
    (0x7665DA6F20000202, [0x7665DA6F, 0x20000202]),
    (0x6C65DA2F20678202, [0x6C65DA2F, 0x20678202]),
    (0x6065D82F20678084, [0x6065D82F, 0x20678084]),
    (0x1C62961808010A42, [0x1C629618, 0x08010A42, 0xC0030082, 0x06000001]),
    (0x0005D7EFAE700041, [0x0005D7EF, 0xAE700041]),
    (0x080295D030780000, [0x080295D0, 0x30780000]),
    (0x0802952FAC500001, [0x0802952F, 0xAC500001]),
    (0x0000041953304000, [0x00000419, 0x53304000, 0x81008701, 0x81E78000]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_1" % (q, f), mk463.kit(w, f == "B", 1)) for q, w in WORDS for f in "AB"]
    rows += [("%04x_z1" % q, mk463.kit(mk544.zero("seRA") + w, False, 1)) for q, w in WORDS]
    rows += [("%04x_A_0" % q, mk463.kit(w, False, 0)) for q, w in WORDS]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out547"))
