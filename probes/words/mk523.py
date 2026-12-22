"""Five-hundred-and-twenty-third round: what stops AAC 0x1377's jump under mk98's marker.

mk98: replacing 0x136C + 0x136F with ldi s9 / lde e1 / st Y:[e1] (+ 3 nops) keeps 0x1377 from
jumping, replacing them with lda / nop / dld / lde / st (+ nop) does not; kit 522: 0x1373's p6 <- 1
holds under both.  Kit 503's frame (p6 set, kit 476's s9 <- e1 copy, kit 463's dump), with the
route's run before 0x1377:
  <pre>_<end>: pre none / mark / rd stands in for 0x136C + 0x136F, then 0x1373 and 0x1377; end 0
  starts there, end 1 puts 0x1369 (a long END) first, as on the route.
A taken jump leaves the dump (kit 503: it resumes 11 halfwords in); with end 1 and no jump the
END stops the kit before its dump.  Read 292 bytes.  Wipe first.

    python3 -I mk523.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W1369 = [0x02E00016, 0x02185560, 0xEE28AC60]
W136C = [0x06A00016, 0x00040004, 0x8A000105, 0x02C00058, 0x00046562, 0x00670005, 0xE2023000]
W1373 = [0x00E00018, 0x08428066, 0x0002A451, 0x02060000]
W1377 = [0x06A00016, 0x00B40034, 0x8BFFF105]
STORE = [0x2007C00F, 0x21238000]
PRES = [
    ("none", W136C),
    ("mark", [0xCB20B4AB, 0x44021286] + STORE + [K.NOP] * 3),
    ("rd", [0x41A29446, K.NOP, 0x4256A009, 0x44021266] + STORE + [K.NOP]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%d" % (n, e), ([] if not e else W1369) + w) for n, w in PRES for e in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows, 1):
            pre = K.asm("x18.pset p6") + [K.NOP]
            K.write(out, name, mk463.kit(pre + w + W1373 + W1377 + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out523"))
