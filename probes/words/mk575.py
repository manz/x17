"""Five-hundred-and-seventy-fifth round: AAC's Huffman handlers, 0x17EF .. 0x18C4, word by word.

ck141: in packet 3 silicon jumps 0x974 -> 0x1847 and runs 0x1873 and 0x187A; x17 stops at 0x1880.
Every distinct word there but nops and plain jumps, with mk574's wait for the stream:
  w<qqqq>_<f><p>: the word alone, frame f, p all p, then kit 463's dump.
  g<qqqq>: the same as A0, then mk312's getb8 probe into A15 (stream pat): 12 if the word read nothing.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk575.py [OUTDIR]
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
    ("17ef", [0x4800040D]),
    ("17f0", [0x43020445]),
    ("17f1", [0x00800410, 0x84044000]),
    ("17ff", [0x4140002E, 0x0204E000]),
    ("1801", [0x43010445]),
    ("1802", [0x49410005]),
    ("1803", [0x51420005]),
    ("1804", [0x51420065]),
    ("1805", [0x49410065]),
    ("1806", [0x488121C5]),
    ("1807", [0x48220125]),
    ("1808", [0x510101C5]),
    ("1809", [0x40091445]),
    ("180a", [0x694220C5]),
    ("180b", [0x1C80100E, 0x20046240]),
    ("180d", [0x4891216D]),
    ("180f", [0x1C000016, 0x00D50005, 0xFE100000]),
    ("1813", [0x3C0F8123, 0x00000000, 0x01000000, 0x6800280A, 0x25880850, 0x20100100]),
    ("1819", [0x282151D3, 0xA4018000]),
    ("181b", [0x5400040D]),
    ("181c", [0x43050445]),
    ("181d", [0x00800410, 0x8A0A4000]),
    ("182b", [0x4100002E, 0x0504E000]),
    ("182f", [0x69450005]),
    ("1830", [0x69450065]),
    ("1832", [0x508251C5]),
    ("1833", [0x50250125]),
    ("1834", [0x690201C5]),
    ("1835", [0x400A2445]),
    ("1836", [0x614550C5]),
    ("1837", [0x1D40100E, 0x400464A0]),
    ("1839", [0x54A1516D]),
    ("183b", [0x1C000016, 0x00F50005, 0xFE100000]),
    ("183f", [0x3C0F8123, 0x00000000, 0x01000000, 0x7800280A, 0x25880840, 0x20100100]),
    ("1845", [0x285241D3, 0xA8018000]),
    ("1847", [0x450D016D]),
    ("1849", [0x2BC00012, 0x22080020]),
    ("184c", [0x19538016, 0x0000050B, 0x6001A000]),
    ("184f", [0x40201767]),
    ("1850", [0x7C000026]),
    ("1851", [0x7C000066]),
    ("1852", [0x80000457, 0xE98B8006, 0x01E2406E]),
    ("1855", [0x05D91BB0, 0x84004000]),
    ("1859", [0x2200000E, 0x22750200]),
    ("185b", [0x000001D0, 0xC0085038]),
    ("185d", [0x882000E7]),
    ("185e", [0x00040CD0, 0x40172000]),
    ("1860", [0x4500A8C5]),
    ("1865", [0x09390235, 0xA40EE810]),
    ("1867", [0x9C000016, 0x00B00013, 0x85FFF204]),
    ("186a", [0x482000E7]),
    ("1873", [0x00000036, 0x0178000B, 0x80000E00]),
    ("1876", [0x02C07774, 0xC2034000]),
    ("1878", [0x7C054E06]),
    ("1879", [0x58000066]),
    ("187a", [0xD0000457, 0xF9938303, 0x01E2406E]),
    ("187d", [0x09821BF1, 0x20C01B00]),
    ("187f", [0x508209C5]),
    ("1880", [0x0C9001D7, 0x000C0400, 0x48000154]),
    ("1883", [0x90200187]),
    ("1884", [0x410006E8]),
    ("1885", [0xD00000D7, 0x68128303, 0x05E48077]),
    ("1888", [0x09821BF1, 0x34074100]),
    ("188b", [0x1C000016, 0x00B00016, 0x89FFF404]),
    ("188e", [0x50200187]),
    ("1896", [0x00180410, 0x81004000]),
    ("1898", [0x00000400, 0xC0A003C8, 0x00000083, 0x00000001, 0x08000120, 0x01000008, 0x00003022]),
    ("189f", [0x000001C2, 0x00000068, 0x000E0000, 0x48000000, 0x08000810, 0xA0060880]),
    ("18a5", [0x502001A7]),
    ("18a6", [0x00018411, 0x802EFD20]),
    ("18a8", [0x1C000016, 0x00650004, 0xE6100000]),
    ("18ab", [0x4C2000C7]),
    ("18ac", [0xA4151010, 0x50140136]),
    ("18ae", [0xA014AA10, 0x4014012A]),
    ("18b0", [0xA4000106]),
    ("18b1", [0x480000E6]),
    ("18b2", [0x00000018, 0x49400050, 0x800380E6, 0x0A000001]),
    ("18b6", [0x41600127]),
    ("18b7", [0x00000017, 0xB7300040, 0x41FEEC0A]),
    ("18ba", [0x20003804, 0x00000500, 0x00000000, 0x40200000, 0x00000818, 0x27002600]),
    ("18c0", [0x34151010, 0x50140000]),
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
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out575"))
