"""P7: which bundle kinds stall?  Time per kind in a counted loop, read from the engine timer.

Real decoders spend more time than their bundle count says in stream-read and table code, and
less in tight arithmetic (1117).  Fact 379 timed bundles flat at ~37 ns, at the slow clock;
playback runs fast (1160, ~9.8 ns a bundle on average).  Run every file fast first, then one
slow control batch.

Each file: seeds, setup, then N passes of a 23-bundle loop: 16 bundles of the kind, then the
fixed tail (x02.mpy A1 += 1, nop, pcond p1 <- R5 != A1, nop, jmp if p1, 2 delay nops).  Two
sizes per kind, N = 1000 and 2000: (t2000 - t1000) / 1000 / 23 is ns per bundle with the setup
gone; a kind's cost is its slope minus g0's slope, over 16.  `bundles` in EXPECT is x17's
count for the whole run.

Kinds (X/Y data at e2 = 0x1020, A17 = 0x280, both in mode 0's map):
  g0  nop                                g1  dependent alu add chain
  b0  yld10 x16, no use                  b1  (yld10, alu using it) x8
  b2  (yld10, 3 independent alus, use) x3 + nop
  c   x18.mpy x16, each using the last   d   lde e2; (x18.eagu e2 +1, yld10 through e2) x7; nop
  d0  as d but the eagu steps e4 (no dependence)
  e   stx x16                            f1  (jmp taken to q+3, 2 nops) x5 + nop
  f2  as f1, not taken                   hot the range-decoder shape: ldy, eagu, 2 mpy, 4 alu ...
  i0 / ib0 / ie  g0 / b0 / e with the whole program at q 0x4040 (code fetched from X/Y's SRAM,
      chapter 12): if code fetch shares the SRAM with data, ib0 and ie slow down against b0 and e.
Not here: (a) calls and returns, (j) the stream read: they need the decoder's own call macros and
a fed stream.

    python3 -I mk.py OUTDIR
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

NOP = "alu s0, s0, s0, #0"
YLD = "yld10 s6, e2"


def jumps(taken):
    """(jmp if p14 to the next group, 2 delay nops) x5, then a nop: the target is q + 3, the
    fall-through, so taken and not taken run the same bundles."""
    out = []
    for i in range(5):
        out += [("t%d: " % (i - 1) if i else "") + "jmp #3, #14, t%d" % i, NOP, NOP]
    return out + ["t4: " + NOP], ["x18.%s p14" % ("pset" if taken else "pclr")]


KINDS = {
    "g0": ([NOP] * 16, []),
    "g1": (["alu s6, s6, s7, #14"] * 16, []),
    "b0": ([YLD] * 16, []),
    "b1": ([YLD, "alu s7, s7, s6, #14"] * 8, []),
    "b2": ([YLD, "alu s8, s8, s9, #14", "alu s10, s10, s9, #14", "alu s11, s11, s9, #14",
            "alu s7, s7, s6, #14"] * 3 + [NOP], []),
    "c": (["x18.mpy s6, s9, s6, s7"] * 16, []),
    "d": (["lde e2, #0x1020"] + ["x18.eagu e2, e2, #2", YLD] * 7 + [NOP], []),
    "d0": (["lde e2, #0x1020"] + ["x18.eagu e4, e4, #2", YLD] * 7 + [NOP], []),
    "e": (["stx A17, s6"] * 16, ["lda A17, #0x280"]),
    "f1": jumps(True),
    "f2": jumps(False),
    "hot": (["lde e2, #0x1020", YLD, "x18.eagu e4, e4, #2", "x18.mpy s6, s9, s7, s8",
             "x18.mpy s10, s11, s6, s8", "alu s7, s7, s6, #14", "alu s8, s8, s10, #14",
             "alu s12, s12, s7, #14", "alu s14, s14, s8, #14", "ptst p14, s7, #6, #0x0B",
             "jmp #3, #14, h0", NOP, NOP, "h0: " + NOP, NOP, NOP], []),
}
FAR = {"i0": "g0", "ib0": "b0", "ie": "e"}


def source(kind, n):
    body, pre = KINDS[kind]
    lines = ["ldi s%d, #%#x" % (k, 0x100 * k + 0x23) for k in range(1, 16)]
    lines += ["lde e%d, #%#x" % (k, 0x1000 + 0x10 * k) for k in range(1, 16)]
    lines += pre + ["rimm R5, #%d" % n, "x16.aset #0, #0"]
    lines += ["inner: " + body[0]] + body[1:]
    lines += ["x02.mpy s3, s1, s2", NOP, "pcond p1, R5, A1, #30", NOP, "jmp #3, #1, inner", NOP, NOP]
    return lines + ["x17.halt"]


def count(lines):
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(lines) + "\n")
    try:
        r = subprocess.run([K.X17, "run", "--steps", "100000000", f.name], capture_output=True, text=True)
    finally:
        os.unlink(f.name)
    head = (r.stdout or r.stderr).splitlines()[0]
    return head.split()[1] if head.startswith("ran ") else "x17: " + head


def main(out):
    os.makedirs(out, exist_ok=True)
    lines = ["# P7 stall-time: no readback (read 4 bytes); report sm1run's TECNT time per file, fast and slow.",
             "# per kind: slope = (t2000 - t1000) / 23000 ns a bundle; cost of the kind = (slope - g0 slope) * 23 / 16",
             "# bundles = x17's count for the whole run (setup + N x 23 + halt)"]
    for kind in list(KINDS) + list(FAR):
        src = FAR.get(kind, kind)
        for n in (1000, 2000):
            text = source(src, n)
            words = K.asm(*text)
            if kind in FAR:
                q = {0: 0x4020000B | (0x4040 & 0xFFFF) << 5, 1: K.NOP, 2: K.NOP}
                q.update({0x4040 + i: w for i, w in enumerate(words)})
            else:
                q = dict(enumerate(words))
            with open(os.path.join(out, "%s_%d.bin" % (kind, n)), "wb") as f:
                f.write(K.lanes_bin(q))
            lines.append("%-4s N=%d bundles %s" % (kind, n, count(text)))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
