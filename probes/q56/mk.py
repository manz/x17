"""Q56: X data on P's lane tops: value round trip and cost per access.

The host plants four X descriptor words before the run (the kit leaves the rest of the table as
sm1run sets it):

    entry 4  slot +0x948  81B09249  X:0x2480..0x24FF -> lane 3 rows 0xF80..0xFFF (0x2202FE00..)
    entry 5  slot +0x94C  86A8944A  X:0x2500..0x257F -> lane 0 rows 0xF80..0xFFF (0x22023E00..)
    entry 6  slot +0x950  87A0964B  X:0x2580..0x25FF -> lane 1 rows 0xF80..0xFFF (0x22027E00..)
    entry 7  slot +0x954  8098984C  X:0x2600..0x267F -> lane 2 rows 0xF80..0xFFF (0x2202BE00..)

Each lane's cell is row a4000017 2002a004 .. (X:0x24DC / 0x255C / 0x25DC / 0x265C, host 0x22020000 + 0x4000n +
0x3F70), far above the kit's code.

val: the value round trip.  The host plants X:cell + 1 (host + 4) of every lane before the run.
The kit stores 0x5A5A00 + n at lane n's cell (host 0x...3F70 should read it), reads cell + 1
back through dld into Y:0x700 + 2n (low half) and its own store back into Y:0x701 + 2n, then
halts.  Read 16 bytes.

Timing files (fact 1215's loop: O x 1000 passes of 23 bundles, 16 of the kind + the tail; time
O = 500 and 1000; slope = (t1000 - t500) / 11502500 ns a bundle; a kind's cost = (slope - g0's)
* 23005 / 16000 bundles on top of one):
  g0            16 nops
  e / dl        stx x16 / dld x14 to plain X:0x280 (the 1215 controls under this table)
  qe<n> / qd<n> the same through lane n's cell (n = 0..3)
  f<L>e / f<L>q (stx, 7 nops) x2 with the stx fetched from lane L (q % 8 = 2L), to plain X:0x280
                / to lane 3's cell: does a fetch from the cell's lane in the same bundle cost
                more?  L = 0 and 3.
No readback (read 4 bytes); report sm1run's time per file, two repeats.

    python3 -I mk.py OUTDIR
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

NOP = "alu s0, s0, s0, #0"
CELL = {3: 0x24DC, 0: 0x255C, 1: 0x25DC, 2: 0x265C}
PLAIN = 0x280
STORE9 = [0x2007C00F, 0x21238000]  # Y:[e1] <- s9


def stx(addr):
    return (["stx A17, s6"] * 16, ["lda A17, #%#x" % addr])


def dld(addr):
    return (["dld s6, A2, s0, e15"] * 14 + [NOP, NOP], ["lda A2, #%#x" % addr, "lde e15, #0x10f0"])


def fetch(addr):
    return (["stx A17, s6"] + [NOP] * 7 + ["stx A17, s6"] + [NOP] * 7, ["lda A17, #%#x" % addr])


KINDS = {"g0": ([NOP] * 16, []), "e": stx(PLAIN), "dl": dld(PLAIN)}
for n, c in CELL.items():
    KINDS["qe%d" % n] = stx(c)
    KINDS["qd%d" % n] = dld(c + 1)
ALIGN = {}
for lane in (0, 3):
    KINDS["f%de" % lane] = fetch(PLAIN)
    KINDS["f%dq" % lane] = fetch(CELL[3])
    ALIGN["f%de" % lane] = ALIGN["f%dq" % lane] = 2 * lane


def source(kind, outer, pad=0):
    body, pre = KINDS[kind]
    lines = ["ldi s%d, #%#x" % (k, 0x100 * k + 0x23) for k in range(1, 16)]
    lines += ["lde e%d, #%#x" % (k, 0x1000 + 0x10 * k) for k in range(1, 16)]
    lines += pre + ["ldi s2, #1", "ldi s5, #0", "ldi s8, #%d" % (outer - 1), "rimm R5, #1000"] + [NOP] * pad
    lines += ["outer: x16.aset #0, #0", "inner: " + body[0]] + body[1:]
    lines += ["x02.mpy s3, s1, s2", NOP, "pcond p1, R5, A1, #30", NOP, "jmp #3, #1, inner", NOP, NOP]
    lines += ["ptst p2, s5, #6, #0x0B", "jmp #2, #2, outer", "alu s5, s5, s2, #14", NOP]
    return lines + ["x17.halt"]


def aligned(kind, outer):
    """Pad the setup so the loop's first bundle sits at q % 8 = ALIGN[kind]."""
    for pad in range(8):
        text = source(kind, outer, pad)
        words = K.asm(*text)
        inner = len(K.asm(*text[:text.index(next(t for t in text if t.startswith("inner:")))]))
        if inner % 8 == ALIGN[kind]:
            return text, words
    raise SystemExit("no pad aligns " + kind)


def count(lines):
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(lines) + "\n")
    try:
        r = subprocess.run([K.X17, "run", "--steps", "100000000", f.name], capture_output=True, text=True)
    finally:
        os.unlink(f.name)
    head = (r.stdout or r.stderr).splitlines()[0]
    return head.split()[1] if head.startswith("ran ") else "x17: " + head


def val():
    w = []
    for n in (0, 1, 2, 3):
        w += K.asm(*K.load24(6, 0x5A5A00 + n), "lda A17, #%#x" % CELL[n], NOP, "stx A17, s6")
    for n in (0, 1, 2, 3):
        for k, a in enumerate((CELL[n] + 1, CELL[n])):
            w += K.asm("lda A13, #%#x" % a, NOP, "dld s9, A13, s0, e0", "lde e1, #%#x" % (0x700 + 2 * n + k)) + STORE9
    return w + K.asm("x17.halt") * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "val", val())
    lines = ["# Q56 timing: no readback (read 4 bytes); report sm1run's time per file, 2 repeats.",
             "# plant entries 4..7 (+0x948..+0x954) = 81B09249 86A8944A 87A0964B 8098984C before every file",
             "# slope = (t1000 - t500) / 11502500 ns a bundle; cost of a kind = (slope - g0 slope) * 23005 / 16000",
             "# val: plant host 0x22023F74 / 0x22027F74 / 0x2202BF74 / 0x2202FF74 (lanes 0..3), read 16 bytes;",
             "#   Y:0x700 + 2n = planted low half (lane n), Y:0x701 + 2n = 0x5A00 + n; host 0x...3F70 = 0x5A5A00 + n"]
    small = {k: count(source(k, 2)) for k in KINDS}
    for kind in KINDS:
        for n in (500, 1000):
            words = aligned(kind, n)[1] if kind in ALIGN else K.asm(*source(kind, n))
            with open(os.path.join(out, "%s_%d.bin" % (kind, n)), "wb") as f:
                f.write(K.lanes_bin(dict(enumerate(words))))
            b = small[kind]
            lines.append("%-4s O=%d bundles %s" % (kind, n, int(b) + (n - 2) * 23005 if b.isdigit() else b))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
