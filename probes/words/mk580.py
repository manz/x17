"""Five-hundred-and-eightieth round: a run of words word by word.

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
    ("000000190002a078", [0x00000019, 0x0002A078, 0x2100002A, 0xC0000380]),
    ("00200018a0001001", [0x00200018, 0xA0001001, 0x3410D209, 0xA0013880]),
    ("8014a1ab", [0x8014A1AB]),
    ("27c401f222f80068", [0x27C401F2, 0x22F80068]),
    ("27c0001222080060", [0x27C00012, 0x22080060]),
    ("2014fe104014010d", [0x2014FE10, 0x4014010D]),
    ("1be0001224080000", [0x1BE00012, 0x24080000]),
    ("b00004170c033b06", [0xB0000417, 0x0C033B06, 0x60002002]),
    ("14429ed32000ee07", [0x14429ED3, 0x2000EE07]),
    ("0a6000190814bb00", [0x0A600019, 0x0814BB00, 0x00002008, 0x7B570080]),
    ("e014faf04017313c", [0xE014FAF0, 0x4017313C]),
    ("0c0000103a780000", [0x0C000010, 0x3A780000]),
    ("02448cd4c2028000", [0x02448CD4, 0xC2028000]),
    ("1c62961442000997", [0x1C629614, 0x42000997]),
    ("4033700a", [0x4033700A]),
    ("1c00001700000940", [0x1C000017, 0x00000940, 0xA0000040]),
    ("80173feb", [0x80173FEB]),
    ("2740001224080060", [0x27400012, 0x24080060]),
    ("0000001908000a40", [0x00000019, 0x08000A40, 0x80002000, 0x21E48007]),
    ("27c0001224080070", [0x27C00012, 0x24080070]),
    ("27e0001224080000", [0x27E00012, 0x24080000]),
    ("751", [0xE848E1AC]),
    ("c0a7a01600000513", [0xC0A7A016, 0x00000513, 0x6002A000]),
    ("40003ae9", [0x40003AE9]),
    ("756", [0x300001D6, 0x00A04306, 0x60002103]),
    ("000001d6909040006000211e", [0x000001D6, 0x90904000, 0x6000211E]),
    ("0000001756000180", [0x00000017, 0x56000180, 0x400598EA]),
    ("4023b807", [0x4023B807]),
    ("1202e20fa00e0050", [0x1202E20F, 0xA00E0050]),
    ("389e701900004506", [0x389E7019, 0x00004506, 0x2240220A, 0x80000000]),
    ("0098245080e04000", [0x00982450, 0x80E04000]),
    ("0e000010a0f74542", [0x0E000010, 0xA0F74542]),
    ("76b", [0x3801E017, 0x00003D90, 0x61FF2004]),
    ("482cfba7", [0x482CFBA7]),
    ("0004199040172000", [0x00041990, 0x40172000]),
    ("4c2001a7", [0x4C2001A7]),
    ("c0c006e8", [0xC0C006E8]),
    ("8014a0eb", [0x8014A0EB]),
    ("27c00012240c0000", [0x27C00012, 0x240C0000]),
    ("01a0015060448068", [0x01A00150, 0x60448068]),
    ("000001c20000010000008000", [0x000001C2, 0x00000100, 0x00008000, 0x06900000, 0x00001018, 0xE0000024]),
    ("40c007a8", [0x40C007A8]),
    ("41ee81e7", [0x41EE81E7]),
    ("41ececc7", [0x41ECECC7]),
    ("2ba021f224900000", [0x2BA021F2, 0x24900000]),
    ("81d4a16b", [0x81D4A16B]),
    ("42641327", [0x42641327]),
    ("402aec07", [0x402AEC07]),
    ("04d48017120b00c0", [0x04D48017, 0x120B00C0, 0x400001B4]),
    ("0faf37722a180000", [0x0FAF3772, 0x2A180000]),
    ("00001017b10fb016", [0x00001017, 0xB10FB016, 0x4005061A]),
    ("42600167", [0x42600167]),
    ("80241fe7", [0x80241FE7]),
    ("43a81fe7", [0x43A81FE7]),
    ("2461c014c2000118", [0x2461C014, 0xC2000118]),
    ("3091d817000001e0", [0x3091D817, 0x000001E0, 0x400001EA]),
    ("f014312c", [0xF014312C]),
    ("402df9a7", [0x402DF9A7]),
    ("00000017760701a0", [0x00000017, 0x760701A0, 0x41FE2C1D]),
    ("54002189", [0x54002189]),
    ("414006e8", [0x414006E8]),
    ("c800001600000397", [0xC8000016, 0x00000397, 0x61FB2003]),
    ("402413e7", [0x402413E7]),
    ("416d4447", [0x416D4447]),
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
