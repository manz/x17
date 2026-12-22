"""Five-hundred-and-sixty-eighth round: AAC 0x932 .. 0x9BD word by word, and 0x608's p1.

With the group loop modelled, packet 0 runs on to 0x94C (00600036 c1046000 4000e580), which x17 cannot
run.  mk126's stream-on, then kit 463's frame and dump:
  w<qqq>_<f><p>: one word alone, frame f, p all p (a branch that is taken gives no full dump).
  or_<k>: 0x608 with only p<k> set (1702 reads p1 or p2 from the all-set, all-clear and route rows).
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk568.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402

W608 = [0x002001D6, 0x0000A440, 0xA0C20300]
WORDS = [("932", [0x20145210, 0x4014010D]),
         ("934", [0x8295212B]),
         ("935", [0x80540D2C]),
         ("936", [0x2B640072, 0x23180068]),
         ("938", [0x082989CB]),
         ("939", [0x04007008]),
         ("93a", [0xC08691D6, 0x00A04504, 0x60002080]),
         ("93d", [0x8013B32B]),
         ("93e", [0x004801D6, 0x01402000, 0xA122A100]),
         ("941", [0x422800A7]),
         ("942", [0x00000018, 0x40000000, 0x3411D408, 0xA053C200]),
         ("946", [0x40C0024A]),
         ("947", [0x44400D6B]),
         ("94a", [0x00000013, 0x312E8D00]),
         ("94c", [0x00600036, 0xC1046000, 0x4000E580]),
         ("94f", [0x6A000019, 0x000A0215, 0x88EA2000, 0x21E50005]),
         ("953", [0xC0000001, 0x00000587, 0x28000000, 0x00050140, 0x2E080000, 0x00000900, 0x00000000]),
         ("95a", [0x40002569]),
         ("95b", [0x0E000010, 0xA4F7E5EE]),
         ("95d", [0x00000017, 0x520B0160, 0x41FF6C00]),
         ("960", [0x482CECC7]),
         ("961", [0x41E00447]),
         ("962", [0x51149004, 0x00000503, 0x00000000, 0x00500000, 0x00142838, 0x05404000]),
         ("968", [0x5000D017, 0x28000503, 0x00C00580]),
         ("96b", [0x50006804, 0x00000503, 0x00140000, 0x30000000, 0x00000828, 0x33040000]),
         ("971", [0x06A00016, 0x00051400, 0xEAC40010]),
         ("974", [0xCD41A8D0, 0x800203B4]),
         ("976", [0x4E0181C5]),
         ("977", [0x8C000016, 0x00000005, 0x84000044]),
         ("97a", [0x00200214, 0xB3600D00]),
         ("97c", [0x00147610, 0x401402A7]),
         ("97e", [0x40993C45]),
         ("97f", [0x09DA1BB0, 0x84004000]),
         ("981", [0x490128C5]),
         ("982", [0x44A2896D]),
         ("983", [0x09D91BB0, 0x820203A6]),
         ("985", [0x00800410, 0x84044000]),
         ("987", [0x00800410, 0x82024000]),
         ("989", [0x510201C5]),
         ("98a", [0x5492896D]),
         ("98b", [0x5461CC8B]),
         ("98c", [0x2200000E, 0x42750400]),
         ("98e", [0x000001D0, 0xC0105078]),
         ("990", [0x490101C5]),
         ("991", [0x00000237, 0xABA00008, 0x05E28859]),
         ("994", [0x1C000016, 0x00F50000, 0xE9750002]),
         ("997", [0x00000016, 0x90000008, 0x61F9E017]),
         ("99a", [0x40241767]),
         ("99b", [0x00041770, 0x40172000]),
         ("99d", [0x40E00047]),
         ("99e", [0x80260BAC]),
         ("99f", [0x45E001AB]),
         ("9a2", [0x01A00150, 0x60448010]),
         ("9a4", [0x000001C2, 0x00000100, 0x00012000, 0x01600000, 0x00001038, 0xE0000024]),
         ("9aa", [0x4805D7E6]),
         ("9ab", [0x41C00648]),
         ("9ac", [0x241B89CB]),
         ("9ad", [0x04002808]),
         ("9b0", [0x416D0AA7]),
         ("9b1", [0x41200127]),
         ("9b2", [0x240B89CB]),
         ("9b3", [0x45E000EB]),
         ("9b5", [0x000D09CB]),
         ("9b6", [0x24144610, 0x44140000]),
         ("9b8", [0x80448EAC]),
         ("9b9", [0x080B89CB]),
         ("9ba", [0x053989CB]),
         ("9bb", [0x043BB808])]


def rows():
    out = [("w%s_%s%d" % (q, f, p), ENABLE + mk463.kit(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    return out + [("or_%d" % k, ENABLE + mk463.kit(K.asm("x18.pset p%d" % k) + [K.NOP] * 2 + W608, False, 0)) for k in range(1, 5)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out568"))
