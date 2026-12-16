"""P7: which bundle kinds stall?  Time per kind in a counted loop, read from the engine timer.

Real decoders spend more time than their bundle count says in stream-read and table code, and
less in tight arithmetic (1117).  Fact 379 timed bundles flat at ~37 ns, at the slow clock;
playback runs fast (1160, ~9.8 ns a bundle on average).  Run every file fast first, then one
slow control batch.

Each file: seeds, setup, then O x 1000 passes of a 23-bundle loop: 16 bundles of the kind, then
the fixed tail (x02.mpy A1 += 1, nop, pcond p1 <- R5 != A1, nop, jmp if p1, 2 delay nops); the
outer loop is the bundle-rate kit's (379), 4 bundles a turn.  sm1run's completion poll has 1 ms
of grain, so O = 500 and 1000 (about 105 and 210 ms at ~9.2 ns a bundle): the slope
(t1000 - t500) / 11502500 is ns per bundle (500 outer turns of 23005 bundles); a kind's
cost is (its slope - g0's) * 23005 / 16000 on top of one bundle time.  `bundles` in EXPECT is x17's count.
Kinds keep off s1, s2, s3, s5 and s8 (the loops' registers).

Kinds (X/Y data at e2 = 0x1020, A17 = 0x280, both in mode 0's map):
  g0  nop                                g1  dependent alu add chain
  b0  yld10 x16, no use                  b1  (yld10, alu using it) x8
  b2  (yld10, 3 independent alus, use) x3 + nop
  c   x18.mpy x16, each using the last   d   lde e2; (x18.eagu e2 +1, yld10 through e2) x7; nop
  d0  as d but the eagu steps e4 (no dependence)
  e   stx x16                            f1  (jmp taken to q+3, 2 nops) x5 + nop
  f2  as f1, not taken                   hot the range-decoder shape: ldy, eagu, 2 mpy, 4 alu ...
  a   (call to a subroutine at q 0x1000, 2 slots; there a return, 2 slots) x2 + 4 nops:
      x00.ctl #sub, #4 / x00.ctl #0, #5, 16 bundles run
  dl  dld s6, A2, s0, e15 (the 1-syllable X + Y read) x14 after re-pinning A2 and e15
  pin (lda A3, #0x290; stx A3, s6) x8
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
    "b2": ([YLD, "alu s12, s12, s9, #14", "alu s10, s10, s9, #14", "alu s11, s11, s9, #14",
            "alu s7, s7, s6, #14"] * 3 + [NOP], []),
    "c": (["x18.mpy s6, s9, s6, s7"] * 16, []),
    "d": (["lde e2, #0x1020"] + ["x18.eagu e2, e2, #2", YLD] * 7 + [NOP], []),
    "d0": (["lde e2, #0x1020"] + ["x18.eagu e4, e4, #2", YLD] * 7 + [NOP], []),
    "e": (["stx A17, s6"] * 16, ["lda A17, #0x280"]),
    "f1": jumps(True),
    "f2": jumps(False),
    "hot": (["lde e2, #0x1020", YLD, "x18.eagu e4, e4, #2", "x18.mpy s6, s9, s7, s13",
             "x18.mpy s10, s11, s6, s13", "alu s7, s7, s6, #14", "alu s13, s13, s10, #14",
             "alu s12, s12, s7, #14", "alu s14, s14, s13, #14", "ptst p14, s7, #6, #0x0B",
             "jmp #3, #14, h0", NOP, NOP, "h0: " + NOP, NOP, NOP], []),
}
CALL = ["x00.ctl #sub, #4", NOP, NOP, "x00.ctl #sub, #4", NOP, NOP] + [NOP] * 4
KINDS["a"] = (CALL, [])
KINDS["dl"] = (["lda A2, #0x280", "lde e15, #0x10f0"] + ["dld s6, A2, s0, e15"] * 14, [])
KINDS["pin"] = (["lda A3, #0x290", "stx A3, s6"] * 8, [])
SUB = [".org 0x400", "sub: x00.ctl #0, #5", NOP, NOP]
FAR = {"i0": "g0", "ib0": "b0", "ie": "e"}


def source(kind, outer):
    body, pre = KINDS[kind]
    lines = ["ldi s%d, #%#x" % (k, 0x100 * k + 0x23) for k in range(1, 16)]
    lines += ["lde e%d, #%#x" % (k, 0x1000 + 0x10 * k) for k in range(1, 16)]
    lines += pre + ["ldi s2, #1", "ldi s5, #0", "ldi s8, #%d" % (outer - 1), "rimm R5, #1000"]
    lines += ["outer: x16.aset #0, #0", "inner: " + body[0]] + body[1:]
    lines += ["x02.mpy s3, s1, s2", NOP, "pcond p1, R5, A1, #30", NOP, "jmp #3, #1, inner", NOP, NOP]
    lines += ["ptst p2, s5, #6, #0x0B", "jmp #2, #2, outer", "alu s5, s5, s2, #14", NOP]
    return lines + ["x17.halt"] + (SUB if kind == "a" else [])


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
    lines = ["# P7 stall-time: no readback (read 4 bytes); report sm1run's TECNT time per file (divider as sm1run pins it).",
             "# per kind: slope = (t1000 - t500) / 11502500 ns a bundle; cost of the kind = (slope - g0 slope) * 23005 / 16000",
             "# bundles = x17's count for the whole run, from a run at O = 2 plus 23005 a turn"]
    small = {k: int(count(source(k, 2))) for k in KINDS}
    for kind in list(KINDS) + list(FAR):
        src = FAR.get(kind, kind)
        for n in (500, 1000):
            text = source(src, n)
            if kind == "a":
                q = K.image_q(text)
            elif kind in FAR:
                words = K.asm(*text)
                q = {0: 0x4020000B | (0x4040 & 0xFFFF) << 5, 1: K.NOP, 2: K.NOP}
                q.update({0x4040 + i: w for i, w in enumerate(words)})
            else:
                q = dict(enumerate(K.asm(*text)))
            with open(os.path.join(out, "%s_%d.bin" % (kind, n)), "wb") as f:
                f.write(K.lanes_bin(q))
            lines.append("%-4s O=%d bundles %d" % (kind, n, small[src] + (n - 2) * 23005))
    with open(os.path.join(out, "EXPECT"), "w") as f:
        f.write("\n".join(lines) + "\n")


main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
