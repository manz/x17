"""Five-hundred-and-seventy-eighth round: AAC 0x863 .. 0x93D word by word.

With packets 0 to 2 as silicon has them, x17 stops in packet 3 at 0x863, on the way to 0x93A.
Every distinct word there but nops and plain jumps, with mk574's wait for the stream:
  w<qqqq>_<f><p>: the word alone, frame f, p all p, then kit 463's dump.
  g<qqqq>: the same as A0, then mk312's getb8 probe into A15 (stream pat): 12 if the word read nothing.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk578.py [OUTDIR]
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
    ("863", [0x18002017, 0xA0020592, 0x6025B800]),
    ("867", [0x40002889]),
    ("868", [0x00A00110, 0xA6060001]),
    ("86a", [0x40280A67]),
    ("86b", [0x4C027546]),
    ("86d", [0x00000010, 0xA0070500]),
    ("86f", [0x005001D9, 0x0002A048, 0x3300A0EA, 0xD0000180]),
    ("873", [0x40098405]),
    ("874", [0x1C000016, 0x00650004, 0xE6100000]),
    ("877", [0x4C2000C7]),
    ("878", [0xA3EE60B2, 0x36780000]),
    ("87a", [0x00000017, 0x76000120, 0x40018467]),
    ("87d", [0x41226007]),
    ("87e", [0x402C9267]),
    ("87f", [0x000CA9CB]),
    ("881", [0x40C00728]),
    ("883", [0x189CD401, 0x00000501, 0xE8014000, 0x60000100, 0x00000000, 0xC4000900, 0x00000000]),
    ("88a", [0x18001804, 0x01B00528, 0x18000000, 0x00180000, 0x00000810, 0x25000000]),
    ("890", [0x05840017, 0x10390080, 0x40000006]),
    ("893", [0x40800648]),
    ("894", [0x40400070, 0xAC060008]),
    ("896", [0x0000C002, 0x0002A030, 0x00000024, 0x30180000, 0x00000808, 0x40000800]),
    ("89c", [0x7C026D46]),
    ("89d", [0x6C025B46]),
    ("89e", [0x00400110, 0xA006CAC0]),
    ("8a0", [0x00000019, 0x0002A068, 0x330000E4, 0xCC000200]),
    ("8a4", [0x00000019, 0x0002A3B8, 0x330000E2, 0xC4002200]),
    ("8a8", [0x402C6EE7]),
    ("8a9", [0x412C80E7]),
    ("8aa", [0x402C8FE7]),
    ("8ab", [0x410002EA]),
    ("8ac", [0x412C81A7]),
    ("8ad", [0x20000019, 0x3FA40088, 0x00050000, 0xE0000001]),
    ("8b1", [0x416CBB67]),
    ("8b2", [0x0014AFB0, 0x40173001]),
    ("8b4", [0x00280410, 0x81004000]),
    ("8b6", [0xC0000416, 0x92404384, 0x6000201C]),
    ("8b9", [0x000001C2, 0x00000068, 0x000E0000, 0x48000000, 0x08000810, 0xA0060880]),
    ("8bf", [0x502001A7]),
    ("8c0", [0xA8008001, 0x00000583, 0xF802C000, 0x000000E0, 0x000040E0, 0xC0003900, 0x00000000]),
    ("8c8", [0x410006E8]),
    ("8ca", [0xA0955417, 0x68202506, 0x00000033]),
    ("8cd", [0x00400710, 0x7A462800]),
    ("8cf", [0x00000003, 0x0002A068, 0x074160E4, 0x00000007, 0x0000C000, 0x40000110]),
    ("8d5", [0x00000017, 0x760001A0, 0x400686AB]),
    ("8d8", [0xA897D417, 0x08002D03, 0x60002002]),
    ("8db", [0x000001C2, 0x00000068, 0x00C00000, 0x00280008, 0x10000810, 0x99420080]),
    ("8e1", [0x090101D1, 0x41841900]),
    ("8e3", [0x68000306]),
    ("8e4", [0x28000457, 0x28D10380, 0x01561073]),
    ("8e7", [0x694520C5]),
    ("8e8", [0x690220C5]),
    ("8e9", [0x1C000016, 0x00B0005F, 0x89FFF604]),
    ("8ec", [0x502001C7]),
    ("8ed", [0x00040EF0, 0x40174000]),
    ("8ef", [0x00148E10, 0x40140001]),
    ("8f1", [0x482001A7]),
    ("8f2", [0x408006E8]),
    ("8f9", [0x4400040D]),
    ("8fd", [0x01A00110, 0x60448020]),
    ("8ff", [0xFFFFF9C2, 0x00000107, 0x00006000, 0x02180000, 0x00001038, 0xE0000024]),
    ("905", [0x5005D7E6]),
    ("906", [0x06A5DB2F, 0x20E98203]),
    ("908", [0x41400708]),
    ("909", [0xD005D8E6]),
    ("90a", [0x00000003, 0x09380020, 0x10000000, 0x20000000, 0x00000000, 0x0020C010]),
    ("910", [0x6005D926]),
    ("911", [0x40003109]),
    ("912", [0x64E5DA6F, 0x20000202]),
    ("914", [0x01768800, 0x00580098, 0x28000000, 0x00042943, 0x9C10E060, 0x07000038, 0x00007004]),
    ("91b", [0x00000017, 0x77018000, 0xA0000042]),
    ("91e", [0x81248EAC]),
    ("91f", [0x54008006]),
    ("920", [0x00054E17, 0x00072200, 0x80050500]),
    ("923", [0xCAE0000B]),
    ("924", [0x80000017, 0xE002810A, 0x60003800]),
    ("927", [0x00000010, 0xA0072320]),
    ("92a", [0x00000016, 0x01181848, 0x80012800]),
    ("92d", [0x0000000F, 0xA0202828]),
    ("92f", [0x1DE00017, 0x00000A90, 0xA0000098]),
    ("932", [0x20145210, 0x4014010D]),
    ("934", [0x8295212B]),
    ("935", [0x80540D2C]),
    ("936", [0x2B640072, 0x23180068]),
    ("938", [0x082989CB]),
    ("93a", [0xC08691D6, 0x00A04504, 0x60002080]),
    ("93d", [0x8013B32B]),
]

def rows():
    out = [("w%s_%s%d" % (q, f, p), ENABLE + DELAY + mk463.kit(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    return out + [("g%s" % q, row(w)) for q, w in WORDS]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out578"))
