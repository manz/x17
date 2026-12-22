"""Five-hundred-and-eightieth round: AAC 0x70D .. 0x7BB word by word.

x17 skips this block in packet 3, silicon runs it (ck145: A2 2, A14 0x31).  Kit 578's rows for every
distinct word there but nops, jumps, and lone plog, pcond, rli, ldi and lde:
  w<qqqq>_<f><p>: the word alone, frame f, p all p, then kit 463's dump.
  g<qqqq>: the same as A0, then mk312's getb8 probe into A15 (stream pat): 12 if the word read nothing.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk580.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY, row  # noqa: E402

WORDS = [
    ("70e", [0x00000019, 0x0002A078, 0x2100002A, 0xC0000380]),
    ("712", [0x00200018, 0xA0001001, 0x3410D209, 0xA0013880]),
    ("716", [0x8014A1AB]),
    ("717", [0x27C401F2, 0x22F80068]),
    ("71a", [0x27C00012, 0x22080060]),
    ("71c", [0x2014FE10, 0x4014010D]),
    ("71e", [0x1BE00012, 0x24080000]),
    ("723", [0xB0000417, 0x0C033B06, 0x60002002]),
    ("726", [0x14429ED3, 0x2000EE07]),
    ("728", [0x0A600019, 0x0814BB00, 0x00002008, 0x7B570080]),
    ("72c", [0xE014FAF0, 0x4017313C]),
    ("72e", [0x0C000010, 0x3A780000]),
    ("730", [0x02448CD4, 0xC2028000]),
    ("732", [0x1C629614, 0x42000997]),
    ("734", [0x4033700A]),
    ("738", [0x1C000017, 0x00000940, 0xA0000040]),
    ("73d", [0x80173FEB]),
    ("73f", [0x27400012, 0x24080060]),
    ("741", [0x00000019, 0x08000A40, 0x80002000, 0x21E48007]),
    ("745", [0x27C00012, 0x24080070]),
    ("74a", [0x27E00012, 0x24080000]),
    ("751", [0xE848E1AC]),
    ("752", [0xC0A7A016, 0x00000513, 0x6002A000]),
    ("755", [0x40003AE9]),
    ("756", [0x300001D6, 0x00A04306, 0x60002103]),
    ("759", [0x000001D6, 0x90904000, 0x6000211E]),
    ("75c", [0x00000017, 0x56000180, 0x400598EA]),
    ("75f", [0x4023B807]),
    ("761", [0x1202E20F, 0xA00E0050]),
    ("763", [0x389E7019, 0x00004506, 0x2240220A, 0x80000000]),
    ("767", [0x00982450, 0x80E04000]),
    ("769", [0x0E000010, 0xA0F74542]),
    ("76b", [0x3801E017, 0x00003D90, 0x61FF2004]),
    ("76e", [0x482CFBA7]),
    ("76f", [0x00041990, 0x40172000]),
    ("771", [0x4C2001A7]),
    ("772", [0xC0C006E8]),
    ("773", [0x8014A0EB]),
    ("774", [0x27C00012, 0x240C0000]),
    ("779", [0x01A00150, 0x60448068]),
    ("77b", [0x000001C2, 0x00000100, 0x00008000, 0x06900000, 0x00001018, 0xE0000024]),
    ("782", [0x40C007A8]),
    ("787", [0x41EE81E7]),
    ("788", [0x41ECECC7]),
    ("789", [0x2BA021F2, 0x24900000]),
    ("794", [0x81D4A16B]),
    ("799", [0x42641327]),
    ("79c", [0x402AEC07]),
    ("79e", [0x04D48017, 0x120B00C0, 0x400001B4]),
    ("7a1", [0x0FAF3772, 0x2A180000]),
    ("7a3", [0x00001017, 0xB10FB016, 0x4005061A]),
    ("7a6", [0x42600167]),
    ("7a8", [0x80241FE7]),
    ("7aa", [0x43A81FE7]),
    ("7ab", [0x2461C014, 0xC2000118]),
    ("7ad", [0x3091D817, 0x000001E0, 0x400001EA]),
    ("7b0", [0xF014312C]),
    ("7b1", [0x402DF9A7]),
    ("7b2", [0x00000017, 0x760701A0, 0x41FE2C1D]),
    ("7b5", [0x54002189]),
    ("7b6", [0x414006E8]),
    ("7b7", [0xC8000016, 0x00000397, 0x61FB2003]),
    ("7ba", [0x402413E7]),
    ("7bb", [0x416D4447]),
]


def rows():
    out = [("w%s_%s%d" % (q, f, p), ENABLE + DELAY + mk463.kit(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    return out + [("g%s" % q, row(w)) for q, w in WORDS if len(w) > 1]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out580"))
