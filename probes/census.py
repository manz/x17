"""Census: every generic word a play trace runs, alone, with a full register dump.

Each distinct word (by its syllables) of the trace whose listing row says "generic" becomes
eight kits: two seed sets (A = forms/gen.py's, B = shifted) x p1..p15 all 0 / all 1 x two dump
files.
  NAME_a    s1 .. s12, s15, e2 .. e15, R1 .. R15, A1 .. A15, p1 .. p15, then a marker 0x5A5
            (73 slots, read 292 bytes).  out_s spends s13, s14 and e1, so they are not here.
  NAME_b    e1 (copied to s9 first), s13 (into s12), s14 (into s10), marker (4 slots, 16 bytes).
NAME = wQQQQ_S_P (Q the word's first address in the trace, S the seed set, P the p preset).
A word that jumps forward lands in halts (no marker); a backward jump re-runs the seeds and
times out.  Loads from seeded addresses read whatever memory holds, so a cell x17 and silicon
fill differently shows up as a difference: r1 = r2 on silicon says whether it is stable.

Tier 1 (INDEX first) is the words the trace prints as "?" (no mnemonic), tier 2 the rest.

    python3 -I census.py gen TRACE LISTING OUTDIR     kits, INDEX, and x17's PRED.txt
    python3 -I census.py diff OUTDIR SILICON.txt       words whose readout differs

PRED.txt / SILICON.txt: one line per file, "NAME h0 h1 ..." (the halfwords of the read, as x17
replay --read prints them), or "NAME timeout".  Silicon's Y keeps the previous run's values: the
runner wipes the result block to 0xEE first, and a readout without the marker counts as "jumped".
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402

TRACE_ROW = re.compile(r"^pkt \d+ q (0x[0-9a-f]+): ((?:[0-9a-f]{8} ?)+)\s*(.*)$")
HEX8 = re.compile(r"^[0-9a-f]{8}$")
MARK = 0x5A5
S_DUMP = [k for k in range(1, 16) if k not in (13, 14)]
E1_TO_S9 = [0x2D25D9CF, 0x20000004 | 1 << 5, K.NOP]
STEPS = 200000


def seeds(shift):
    if not shift:
        return K.seeds()
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #%#x" % (k, 0x80 * k + 0x11), "lde e%d, #%#x" % (k, 0x800 + 0x20 * k),
                  "lda A%d, #%#x" % (k, 0x100 + 0x8 * k), "rimm R%d, #%#x" % (k, 0x1100 + 0x11 * k)]
    return K.asm(*lines)


def marker(slot):
    return K.asm("ldi s9, #%#x" % MARK) + [K.NOP] + K.out_s(9, slot)


def dump_a():
    w, slot = [], 0
    for k in S_DUMP:
        w += K.out_s(k, slot)
        slot += 1
    for k in range(2, 16):
        w += K.out_e(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_r(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_a(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_p(k, slot)
        slot += 1
    return w + marker(slot), slot + 1


def dump_b():
    w = E1_TO_S9 + K.asm("ldi s12, #0", "alu s12, s12, s13, #14", "ldi s10, #0", "alu s10, s10, s14, #14")
    w += [K.NOP] + K.out_s(9, 0) + K.out_s(12, 1) + K.out_s(10, 2)
    return w + marker(3), 4


def kit(word, shift, p, half):
    w = seeds(shift) + K.asm(*K.p_all(p)) + [K.NOP] + list(word) + [K.NOP] * 3
    body, slots = dump_a() if half == "a" else dump_b()
    return w + body + K.asm("x17.halt") * 0x200, slots


def words_of(trace, listing):
    generic = set()
    for line in open(listing):
        f = line.split()
        if len(f) > 2 and f[1] == "generic":
            generic.add(int(f[0], 16))
    seen, tiers = set(), ([], [])
    for line in open(trace):
        m = TRACE_ROW.match(line)
        if not m:
            continue
        q, word = int(m.group(1), 16), tuple(int(x, 16) for x in m.group(2).split())
        if q not in generic or word in seen:
            continue
        seen.add(word)
        tiers[0 if m.group(3).strip() == "?" else 1].append((q, word))
    return tiers


def replay(path, slots):
    r = subprocess.run([K.X17, "replay", "--steps", str(STEPS), "--read", str(2 * slots), path],
                       capture_output=True, text=True)
    out = r.stdout.split()
    return " ".join(out) if r.returncode == 0 and len(out) == 2 * slots else "timeout"


def gen(trace, listing, out):
    os.makedirs(out, exist_ok=True)
    tiers = words_of(trace, listing)
    with open(os.path.join(out, "INDEX"), "w") as idx, open(os.path.join(out, "PRED.txt"), "w") as pred:
        i = 0
        for tier, rows in enumerate(tiers, 1):
            for q, word in rows:
                for shift in (0, 1):
                    for p in (0, 1):
                        for half in ("a", "b"):
                            name = "w%04x_%s_%d_%s" % (q, "AB"[shift], p, half)
                            words, slots = kit(word, shift, p, half)
                            K.write(out, name, words)
                            i += 1
                            idx.write("%d %s one %d tier%d\n" % (i, name, 4 * slots, tier))
                            pred.write("%s %s\n" % (name, replay(os.path.join(out, name + ".bin"), slots)))
    print("tier 1: %d words, tier 2: %d words, %d files" % (len(tiers[0]), len(tiers[1]), i))


def slot_names(half):
    if half == "b":
        return ["e1", "s13", "s14", "mark"]
    return (["s%d" % k for k in S_DUMP] + ["e%d" % k for k in range(2, 16)] +
            ["R%d" % k for k in range(1, 16)] + ["A%d" % k for k in range(1, 16)] +
            ["p%d" % k for k in range(1, 16)] + ["mark"])


def table(path):
    rows = {}
    for line in open(path):
        f = line.split()
        if f:
            rows[f[0]] = f[1:]
    return rows


def reached(row, half):
    """The dump ran to its marker: a jump leaves the slots unwritten (x17: 0, silicon: the
    runner's 0xEE wipe)."""
    n = len(slot_names(half))
    if row[0] == "timeout" or len(row) != 2 * n or "----" in row[-2:]:
        return False
    return K.value(int(row[-2], 16), int(row[-1], 16)) == MARK


def diff(out, silicon):
    pred, sil = table(os.path.join(out, "PRED.txt")), table(silicon)
    bad = {}
    for name, got in sil.items():
        want = pred.get(name)
        if want is None or want == got:
            continue
        half = name.rsplit("_", 1)[1]
        rw, rg = reached(want, half), reached(got, half)
        if not (rw and rg):
            if rw != rg:
                what = ["x17 %s, silicon %s" % ("dumps" if rw else "jumps", "dumps" if rg else "jumps")]
                bad.setdefault(name.split("_")[0], []).append("%s: %s" % (name, ", ".join(what)))
            continue
        if "timeout" in (want[0], got[0]):
            what = ["x17 %s, silicon %s" % (" ".join(want[:1]), " ".join(got[:1]))]
        else:
            what = []
            for i, reg in enumerate(slot_names(half)):
                if "----" in want[2 * i:2 * i + 2]:
                    what.append("%s unwritten/%s" % (reg, "".join(got[2 * i:2 * i + 2])))
                    continue
                w = K.value(int(want[2 * i], 16), int(want[2 * i + 1], 16))
                g = K.value(int(got[2 * i], 16), int(got[2 * i + 1], 16))
                if w != g:
                    what.append("%s %#x/%#x" % (reg, w, g))
        bad.setdefault(name.split("_")[0], []).append("%s: %s" % (name, ", ".join(what)))
    for word in sorted(bad):
        print(word)
        for row in bad[word]:
            print("   ", row)
    print("%d words differ (x17/silicon)" % len(bad))


if __name__ == "__main__":
    if sys.argv[1:2] == ["gen"]:
        gen(*sys.argv[2:5])
    elif sys.argv[1:2] == ["diff"]:
        diff(*sys.argv[2:4])
    else:
        sys.exit(__doc__)
