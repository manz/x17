"""Pairing kits: does a second operation share a bundle with an x02?

The only second ALU known to share a bundle is x02's third slot (x3), which runs beside the
multiply, the low product, the X read and the A steps (facts 182, 549, 627, 628).  Each kit
is gen.py's straight frame (seeds, the word, two nops, the dump to Y:0x700..0x74F).  The
pack kit runs one x02.vc carrying both operations; its control runs the same two operations
as two bundles.  The .expect file gives the dump x17 predicts, then what a dropped or
misdecoded second operation would show.  Kits whose operation is OPEN in x17 give the
hypotheses instead.

    python3 -I pack.py OUTDIR
"""
import contextlib
import io
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
with contextlib.redirect_stdout(io.StringIO()):
    import gen

SEED = {**{"s%d" % k: 0x100 * k + 0x23 for k in range(1, 16)},
        **{"e%d" % k: 0x1000 + 0x10 * k for k in range(1, 16)},
        **{"A%d" % k: 0x200 + 0x10 * k for k in range(1, 16)},
        **{"R%d" % k: 0x3000 + k for k in range(1, 16)}}


def seed_lines():
    out = []
    for k in range(1, 16):
        out += ["ldi s%d, #%#x" % (k, SEED["s%d" % k]), "lde e%d, #%#x" % (k, SEED["e%d" % k]),
                "lda A%d, #%#x" % (k, SEED["A%d" % k]), "rimm R%d, #%#x" % (k, SEED["R%d" % k])]
    return out


def x02vc(mpy_d="s9", plo="s11", x3_d=0, x3_a="s5", x3_b="s6", m=0, n=0, code=0):
    """x02.vc: s<mpy_d>, s<plo> <- s3 * s4 (high, low products); s<x3_d> <- x3(code, m, #n)."""
    return ("x02.vc s0, A0, A0, A0, A0, %s, s3, s4, %s, #1, #%d, #%d, %s, %s, #%d, #%d, #%d, #0, R0"
            % (mpy_d, plo, x3_d >> 2, x3_d & 3, x3_a, x3_b, m, n, code))


def run(lines):
    """Registers after `lines` from the seeds, as x17 runs them; None when x17 refuses."""
    with tempfile.NamedTemporaryFile("w", suffix=".sm", delete=False) as f:
        f.write("\n".join(seed_lines() + list(lines) + ["x17.halt"]) + "\n")
    try:
        r = subprocess.run([gen.X17, "run", f.name], capture_output=True, text=True)
    finally:
        os.unlink(f.name)
    if r.returncode != 0:
        return None
    regs = dict(SEED)
    for k in range(1, 16):
        regs["p%d" % k] = 0
    for line in r.stdout.splitlines():
        parts = line.split()
        if len(parts) == 3 and parts[1] == "=":
            regs[parts[0]] = int(parts[2], 16)
    # registers the run printed as zero are left out of its listing
    listed = {l.split()[0] for l in r.stdout.splitlines() if " = " in l}
    for name in list(regs):
        if name not in listed and name[0] in "seARp" and name in SEED:
            regs[name] = 0
    return regs


def dump_of(regs):
    """The Y words gen.dump() leaves: 16 bits each."""
    y = {}
    for k in range(1, 15):
        y[0x700 + k] = regs["s%d" % k] & 0xFFFF
    y[0x70F] = regs["e1"] & 0xFFFF
    for k in range(2, 16):
        y[0x710 + k] = regs["e%d" % k] & 0xFFFF
    for k in range(1, 16):
        y[0x720 + k] = regs["A%d" % k] & 0xFFFF
        y[0x730 + k] = regs.get("p%d" % k, 0) & 1
        y[0x740 + k] = regs["R%d" % k] & 0xFFFF
    return y


NAMES = {**{0x700 + k: "s%d" % k for k in range(1, 15)}, 0x70F: "e1",
         **{0x710 + k: "e%d" % k for k in range(2, 16)}, **{0x720 + k: "A%d" % k for k in range(1, 16)},
         **{0x730 + k: "p%d" % k for k in range(1, 16)}, **{0x740 + k: "R%d" % k for k in range(1, 16)}}


# name: (pack lines, control lines, the register the second op writes, notes)
KITS = {
    "and": ([x02vc(x3_d=10, m=3, code=31)],
            [x02vc(), "x18.and s10, s5, s6"],
            "s10", "x3 logic code 31, m 3 = and (628): s10 <- s5 & s6 beside the multiply"),
    "add": ([x02vc(x3_d=10, code=0x0E)],
            [x02vc(), "alu s10, s5, s6, #14"],
            "s10", "x3 adder code 0x0E (182, 549): s10 <- s5 + s6"),
    "sub": ([x02vc(x3_d=10, code=0x10)],
            [x02vc(), "alu s10, s5, s6, #0x10"],
            "s10", "x3 code 0x10 (sub) is OPEN in x17: the pack line is the question"),
    "war": ([x02vc(x3_d=10, x3_a="s11", m=3, code=31)],
            [x02vc(), "x18.and s10, s11, s6"],
            "s10", "x3 reads s11, which the low product writes in the same bundle: the pack reads the old s11 (47, 491); the control the new one"),
}


def hypotheses(name, before):
    s5, s6 = before["s5"], before["s6"]
    return {
        "waw": {"x3 lands (s5 & s6)": (s5 & s6) & 0xFFFF, "the low product lands": 0xF392},
        "sub": {"sub (s5 - s6)": (s5 - s6) & 0xFFFF, "rsub (s6 - s5)": (s6 - s5) & 0xFFFF},
    }.get(name, {})


def write_kit(out, name, pack, ctrl, reg, note):
    pk = gen.straight(gen.asm(*pack))
    ck = gen.straight(gen.asm(*ctrl))
    for suffix, prog in (("", pk), ("_ctrl", ck)):
        with open(os.path.join(out, "pk_%s%s.bin" % (name, suffix)), "wb") as f:
            f.write(prog.bin())
    seeded = run([])
    got_p = run(pack)
    got_c = run(ctrl)
    addr = {v: k for k, v in NAMES.items()}[reg]
    lines = ["# pk_%s: %s" % (name, note),
             "# pack:    " + " | ".join(pack),
             "# control: " + " || ".join(ctrl),
             "# dump: Y:0x700+k s_k (k 1..14), 0x70F e1, 0x710+k e_k, 0x720+k A_k, 0x730+k p_k, 0x740+k R_k; 16 bits each"]
    seed_y = dump_of(seeded)
    ref = got_c or got_p
    if ref is not None:
        y = dump_of(ref)
        lines.append("# control (pk_%s_ctrl.bin) as x17 predicts; only the lines that differ from the seeds:" % name)
        for a in sorted(y):
            if y[a] != seed_y[a]:
                lines.append("ctrl %#05x %-4s %04x" % (a, NAMES[a], y[a]))
    if got_p is not None and name not in ("waw",):
        y = dump_of(got_p)
        lines.append("# pack (pk_%s.bin) if it packs, as x17 predicts:" % name)
        for a in sorted(y):
            if y[a] != seed_y[a]:
                lines.append("pack %#05x %-4s %04x" % (a, NAMES[a], y[a]))
    else:
        why = "x17 picks one write; silicon is unmeasured" if got_p is not None else "x17 refuses it (OPEN)"
        lines.append("# pack: %s; the candidates for %s at %#05x:" % (why, reg, addr))
        for h, v in hypotheses(name, seeded).items():
            lines.append("pack? %#05x %-4s %04x  %s" % (addr, reg, v, h))
        if got_c is not None:
            lines.append("# the multiply's lines (s9, s11) still as in the control")
    if name == "waw":
        lines.append("# second op dropped: s11 = f392 (the low product alone) -- the same line as one candidate;"
                     " pk_and tells the two apart")
    else:
        lines.append("# second op dropped: %s at %#05x stays %04x (its seed) while s9 / s11 move as above"
                     % (reg, addr, seed_y[addr]))
    lines.append("# misdecoded: %s takes any other value, or s9 / s11 / A lines differ from the control" % reg)
    with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
        f.write("\n".join(lines) + "\n")


# ---------------------------------------------------------------------------
# Raw-word kits: x3 patched into forms whose operands do not expose it.
# ---------------------------------------------------------------------------

import json  # noqa: E402
import re  # noqa: E402


def x3_patch(words, dest, a, b, code, m=0, n=0):
    """Set x02's third slot: s<dest> <- alu code (m, #n) over s<a>, s<b> (facts 182, 549)."""
    w = list(words)
    w[0] = (w[0] & ~(0x3F << 5)) | code << 5
    w[4] = (w[4] & ~(3 << 30 | 0xF << 22 | 0xF << 26)) | (dest & 3) << 30 | a << 22 | b << 26
    w[5] = (w[5] & ~(3 | 7 << 6 | 0xF << 2)) | dest >> 2 | m << 6 | n << 2
    return w


def seed_state():
    a = [0] * 32
    for k in range(1, 16):
        a[k] = SEED["A%d" % k]
    return {"s": [0] + [SEED["s%d" % k] for k in range(1, 16)],
            "e": [0] + [SEED["e%d" % k] for k in range(1, 16)],
            "r": [0] + [SEED["R%d" % k] for k in range(1, 16)],
            "a": a, "p": [1] + [0] * 15}


def emulate(bundles, x_pre=None):
    """Registers after the bundles, run one by one from the seeds through `x17 check`; None
    when x17 refuses one."""
    st = seed_state()
    bank = {"s": "s", "e": "e", "R": "r", "r": "r", "A": "a", "a": "a", "p": "p"}
    for words in bundles:
        frame = {"q": "0x100", "words": ["0x%08x" % w for w in words], "frame": "straight",
                 "pre": st, "post": st, "result": "done"}
        if x_pre:
            frame["x_pre"] = {"%#x" % k: v for k, v in x_pre.items()}
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl", delete=False) as f:
            f.write(json.dumps(frame) + "\n")
        try:
            out = subprocess.run([gen.X17, "check", f.name], capture_output=True, text=True).stdout
        finally:
            os.unlink(f.name)
        if " refused" in out.splitlines()[-1] and not out.splitlines()[-1].startswith("0 agree, 0 disagree, 0 refused") \
                and re.search(r"[1-9]\d* refused", out):
            return None
        st = json.loads(json.dumps(st))
        for m in re.finditer(r"\b([seRrAap])(\d+) x17=(0x[0-9a-f]+)", out):
            st[bank[m.group(1)]][int(m.group(2))] = int(m.group(3), 16)
    regs = {}
    for k in range(1, 16):
        regs["s%d" % k], regs["e%d" % k], regs["R%d" % k] = st["s"][k], st["e"][k], st["r"][k]
        regs["A%d" % k], regs["p%d" % k] = st["a"][k], st["p"][k]
    return regs


OPS = {"add": (0x0E, 0, "alu s10, s5, s6, #14", 0x0B46),
       "sub": (0x10, 0, "alu s10, s5, s6, #0x10", 0xFF00),
       "and": (31, 3, "x18.and s10, s5, s6", 0x0423)}


def raw_kit(out, name, host, op, note, x_pre=None, frame=None):
    code, m, alone, want = OPS[op]
    pack = x3_patch(host, 10, 5, 6, code, m)
    ctrl = [host, gen.asm(alone)]
    build = frame or (lambda w: gen.straight(w))
    with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
        f.write(build(pack).bin())
    with open(os.path.join(out, "pk_%s_ctrl.bin" % name), "wb") as f:
        f.write(build(ctrl[0] + ctrl[1]).bin())
    seed_y = dump_of(emulate([], x_pre))
    lines = ["# pk_%s: %s" % (name, note),
             "# pack:    " + " ".join("%08x" % w for w in pack) + "  (x3: s10 <- s5 %s s6)" % op,
             "# control: " + " ".join("%08x" % w for w in host) + " || " + alone,
             "# dump: Y:0x700+k s_k (k 1..14), 0x70F e1, 0x710+k e_k, 0x720+k A_k, 0x730+k p_k, 0x740+k R_k; 16 bits each"]
    got_c = emulate(ctrl, x_pre)
    got_p = emulate([pack], x_pre)
    if got_c is not None:
        y = dump_of(got_c)
        lines.append("# control as x17 predicts; the lines that differ from the seeds:")
        lines += ["ctrl %#05x %-4s %04x" % (a, NAMES[a], y[a]) for a in sorted(y) if y[a] != seed_y[a]]
    lines.append("# if it packs, the pack dump equals the control's: s10 = %04x" % want)
    if got_p is not None:
        y = dump_of(got_p)
        lines.append("# pack as x17 predicts:")
        lines += ["pack %#05x %-4s %04x" % (a, NAMES[a], y[a]) for a in sorted(y) if y[a] != seed_y[a]]
    else:
        lines.append("# pack: x17 refuses it (OPEN)")
    lines.append("# second op dropped: s10 stays 0a23 (its seed) and the rest matches the control")
    lines.append("# misdecoded: s10 takes another value, or the host form's own lines (A, R, s9, s11) differ")
    with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
        f.write("\n".join(lines) + "\n")


def mpy_after_load(out):
    """x02.vc loading s3 from X:[A5] while its multiply reads s3: old or new s3?  OPEN in
    x17 (its X read writes before the multiply reads, by code order only)."""
    base = 0x100
    # x02.vc s3, A5, A0, A0, A0, s9, s3, s4, s11, ...: raw, since the assembler refuses it (1167)
    word = [0x00000002, 0x0000A000, 0x00001286, 0x00000000, 0x000A2D98, 0x00004200]
    with open(os.path.join(out, "pk_mpyld.bin"), "wb") as f:
        f.write(gen.xseeded(word, base).bin())
    new = base + 5
    old = SEED["s3"]
    s4 = SEED["s4"]
    lines = ["# pk_mpyld: x02.vc s3 <- X:[A5] (= %#x) beside s9, s11 <- s3 * s4: which s3 does the multiply read?" % new,
             "# words: " + " ".join("%08x" % w for w in word),
             "# frame: gen.xseeded (X:[A_k] = 0x100 + k), so the dump's s3 reads %04x either way" % new,
             "# x17 orders the X read first (OPEN): it predicts the new s3",
             "pack? 0x70b s11  %04x  the multiply reads the old s3 (%#x): reads before writes, as x3 does" % ((2 * old * s4) & 0xFFFF, old),
             "pack? 0x70b s11  %04x  the multiply reads the loaded s3 (%#x)" % ((2 * new * s4) & 0xFFFF, new),
             "# s9 (the high product) is 0000 both ways; s11 alone tells them apart"]
    with open(os.path.join(out, "pk_mpyld.expect"), "w") as f:
        f.write("\n".join(lines) + "\n")


def styr_late(out):
    """x17.styr R6 <- s8 (row 0, a << 0), then x02.aa A1 <- A2 + R6 after 0, 1 or 2 nops:
    does the next bundle see the new R6?  No fact covers the gap; x17 writes R in the styr's
    own bundle."""
    styr = gen.asm("x17.styr R6, s8, #0, e6, #0")
    ldi = gen.asm("ldi s8, #0x1234")
    reader = gen.asm("x02.aa A1, A2, R6, #2, A0, A0")
    a2, old, new = SEED["A2"], SEED["R6"], 0x1234
    for n in (0, 1, 2):
        body = ldi + styr + [gen.NOP] * n + reader
        name = "styr%d" % n
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(body).bin())
        got = emulate([ldi, styr] + [[gen.NOP]] * n + [reader])
        pred = ("%04x" % (got["A1"] & 0xFFFF)) if got else "refused"
        lines = ["# pk_%s: x17.styr R6, s8 (s8 = 0x1234), %d nop(s), then x02.aa A1 <- A2 + R6" % (name, n),
                 "# words: " + " ".join("%08x" % w for w in body),
                 "# x17 predicts A1 = %s (it writes R in the styr's bundle)" % pred,
                 "pack? 0x721 A1   %04x  the reader sees the new R6" % ((a2 + new) & 0xFFFF),
                 "pack? 0x721 A1   %04x  the reader sees the old R6 (the write lands late)" % ((a2 + old) & 0xFFFF),
                 "# the dump's R6 line (0x746) reads 1234 either way, if styr writes R6 at all"]
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(lines) + "\n")


def a_carry(out):
    """x02.aa A1 <- A10 + R6 (fn 2) with R6 negative, so the 16-bit sum carries out of bit
    15 (0x1B8B + 0xFFFB): does A drop the carry?  962 measured only a sum that does not carry.
    s3 <- X:[A1] shows the address, since the dump's A lines are 16 bits."""
    for name, a10, r6 in (("acarry", 0x1B8B, 0xFFFB), ("anocarry", 0x1B8B, 0x0005)):
        target = (a10 + r6) & 0xFFFF
        lines_asm = ["lda A10, #%#x" % a10, "rimm R6, #%#x" % r6,
                     "lda A11, #%#x" % target, "ldi s15, #0x5A5A", "stx A11, s15",
                     "ldi s15, #0xF23",
                     "x02.aa A1, A10, R6, #2, A0, A0",
                     "xld10 s0, #1, #0, s3, #0"]
        body = gen.asm(*lines_asm)
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(body).bin())
        got = run(lines_asm)
        pred = ("s3 %04x, A1 %04x" % (got["s3"] & 0xFFFF, got["A1"] & 0xFFFF)) if got else "refused"
        lines = ["# pk_%s: A10 = %#x, R6 = %#x, x02.aa A1 <- A10 + R6 (fn 2), then s3 <- X:[A1]" % (name, a10, r6),
                 "# X:%#x holds 0x5A5A (stored through A11); nothing else near it is written" % target,
                 "# x17 predicts %s" % pred,
                 "pack? 0x703 s3   5a5a  A keeps 16 bits: A1 = %#06x" % target,
                 "pack? 0x703 s3   ????  anything else: A1 is wider than 16 bits (%#x) or the sum is done another way" % (a10 + r6),
                 "# the A1 line (0x721) shows only the low 16 bits either way"]
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(lines) + "\n")


def store_s0(out):
    """An x02 X store whose data field names s0, after an X read that leaves xd = 0x111: what
    lands at X:[A8]?  stx from s0 stores xd << 8 (fact 709); x17 stores 0 for x02's store, and
    a silicon decode turned bit-exact when one such store became a store of an s holding 0."""
    vs = gen.asm("x02.vs s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, #0, R0")

    def with_store(w):
        w = list(w)
        w[1] &= ~(7 << 29)                       # data s<{w2[0], w1[31:29]}> = s0
        w[2] &= ~1
        w[4] = (w[4] & ~(0x1F << 17)) | 8 << 17  # X:[A8]
        w[5] |= 3 << 9                           # w5[10:9] = 11: the X store
        return w

    hosts = {
        "vs": vs,
        "vc": with_store(gen.asm("x02.vc s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, R0")),
        "ainc": with_store(gen.asm("x02.ainc #9, #9")),
        "agu": with_store(gen.asm("x02.agu R7, R3, #0, #0")),
        "aa": with_store(gen.asm("x02.aa A1, A2, R3, #0, A0, A0")),
    }
    # The readback path is checked first (s6 <- X:0x280 = 5a5a before anything stores there),
    # then xd is set by reading 0x111, then the word, then two late readbacks through
    # different A registers.
    pre = ["lda A8, #0x280", "ldi s15, #0x5A5A", "stx A8, s15",
           "lda A17, #0x600", "ldi s15, #0x111", "stx A17, s15",
           "lda A1, #0x280", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
           "xld10 s0, #1, #0, s6, #0",                           # s6 <- X:0x280 (5a5a)
           "lda A1, #0x600", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
           "xld10 s0, #1, #0, s3, #0",                           # xd <- 0x111, s3 = 0x111
           "ldi s15, #0xF23", "ldi s4, #0", "ldi s5, #0"]
    post = ["alu s0, s0, s0, #0"] * 4 + \
           ["lda A1, #0x280", "lda A5, #0x280", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
            "xld10 s0, #1, #0, s4, #0",                          # s4 <- X:[A1]
            "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
            "xld10 s0, #1, #0, s5, #1",                          # s5 <- X:[A5]
            "alu s0, s0, s0, #0", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0"]
    kits = {"s0_" + k: v for k, v in hosts.items()}
    kits["s0_stx"] = gen.asm("stx A8, s0")
    kits["s0_zero"] = gen.asm("x02.vs s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #4, #0, #0, R0")
    for name, word in kits.items():
        body = gen.asm(*pre) + word + [gen.NOP, gen.NOP] + gen.asm(*post)
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(body).bin())
        what = {"s0_stx": "control: stx A8, s0, fact 709 says xd << 8 = 0x011100",
                "s0_zero": "control: the same x02.vs storing s4 (ldi #0 just before): 0"}.get(
            name, "x02.%s with its X store on (w5[10:9] = 11), data field s0, at X:[A8 = 0x280]" % name[3:])
        lines = ["# pk_%s: %s" % (name, what),
                 "# word: " + " ".join("%08x" % w for w in word),
                 "# frame check: s6 (0x706) = 5a5a proves the X readback path; s3 (0x703) = 0111 proves xd = 0x111",
                 "# readbacks of X:0x280 after 4 nops: s4 (0x704) through A1, s5 (0x705) through A5, two bundles apart",
                 "# x17 predicts s4 = s5 = %s" % ("1100" if name == "s0_stx" else "0000"),
                 "pack? 0x704 s4   0000  stores 0 (x17's model for x02)",
                 "pack? 0x704 s4   1100  stores the X latch << 8 (0x011100), as stx does (709)",
                 "pack? 0x704 s4   5a00  stores its own X read's word << 8 (0x5A5A00)",
                 "pack? 0x704 s4   5a5a  stores nothing (the seed is still there)",
                 "# s5 should equal s4; if s4 and s5 differ, the readback timing is still in play",
                 "# A8's line (0x728) shows whether the bundle stepped A8"]
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(lines) + "\n")


def store_s0_near(out):
    """The x02 / stx store from s0 with the X load that sets xd in the bundle right before it,
    as in a decoder, and the stored word read back whole: s4 holds bits 15:0, s7 = s4 >> 8 holds
    bits 23:8.  X:0x600 = 0x0ABC is the loaded word; X:0x280 starts as 0x5A5A."""
    vs = gen.asm("x02.vs s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, #0, R0")
    words = {"stx": gen.asm("stx A8, s0"), "vs": vs,
             "zero": gen.asm("x02.vs s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #4, #0, #0, R0")}
    loads = {"ld": ["lda A1, #0x600", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0"],
             "xrd": ["lda A12, #0x600", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0"]}
    last = {"ld": gen.asm("xld10 s0, #1, #0, s3, #0"),
            "xrd": gen.asm("x02.vc s3, A12, A0, A0, A0, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, R0")}
    pre = ["lda A8, #0x280", "ldi s15, #0x5A5A", "stx A8, s15",
           "lda A17, #0x600", "ldi s15, #0xABC", "stx A17, s15",
           "ldi s15, #0xF23", "ldi s4, #0", "ldi s9, #8"]
    post = ["alu s0, s0, s0, #0"] * 4 + \
           ["lda A1, #0x280", "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
            "xld10 s0, #1, #0, s4, #0",                          # s4 <- X:0x280
            "alu s0, s0, s0, #0", "alu s0, s0, s0, #0",
            "alu s7, s9, s4, #6",                                # s7 <- s4 >> 8
            "alu s0, s0, s0, #0", "alu s0, s0, s0, #0"]
    for wn, word in words.items():
        for ln in loads:
            name = "s0n_%s_%s" % (wn, ln)
            body = gen.asm(*(pre + loads[ln])) + last[ln] + word + [gen.NOP, gen.NOP] + gen.asm(*post)
            with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
                f.write(gen.straight(body).bin())
            x17 = {"stx": "s4 bc00, s7 0abc (X = 0x0ABC00)", "vs": "s4 0000, s7 0000", "zero": "s4 0000, s7 0000"}[wn]
            lines = ["# pk_%s: %s from s0 right after %s reads X:0x600 = 0x0ABC into s3" % (
                         name, {"stx": "stx A8, s0", "vs": "x02.vs", "zero": "x02.vs storing s4 = 0 (control)"}[wn],
                         {"ld": "xld10", "xrd": "x02.vc's X read"}[ln]),
                     "# words: " + " ".join("%08x" % w for w in last[ln] + word),
                     "# readback: s4 (0x704) = X:0x280 bits 15:0, s7 (0x707) = bits 23:8; s3 (0x703) = 0abc checks the load",
                     "# x17 predicts %s" % x17,
                     "pack? s4 0000 s7 0000  stores 0",
                     "pack? s4 bc00 s7 0abc  stores the X latch << 8 (0x0ABC00), as 709 says for stx",
                     "pack? s4 0abc s7 000a  stores the latch unshifted",
                     "pack? s4 0000 s7 bc00  stores the latch << 16 (0xBC0000)",
                     "pack? s4 5a5a s7 005a  stores nothing"]
            with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
                f.write("\n".join(lines) + "\n")


def stream_overread(out):
    """Read a stream of L bytes one byte at a time with x16.getb, and 4 bytes past L: where does
    the read stop?  783 / 784: a read with too few bits left stops the program at that read
    until the next packet arms.  Before read i, Y:0x7A0 <- i; read i's byte goes to Y:0x760 + i
    (copied A1 -> R6 -> s10 as the dump does); after the last, Y:0x7A1 <- 0xD0E.  Run with
    sm1run -s on the matching stream file (L bytes 0x11, 0x22, ...)."""
    copy_a1 = [1 << 28 | 0x01500017, 0x40000000, 0x400000C0, gen.NOP, 0x2D45D9CF, 0x20000202, gen.NOP]
    for L in (13, 16):
        w = list(gen.STREAM_ON) + [gen.NOP] * 200
        for i in range(L + 4):
            w += gen.asm("ldi s5, #%d" % i) + gen.store(5, 0x7A0)
            w += gen.asm("x16.getb #0, #7") + [gen.NOP, gen.NOP] + copy_a1 + gen.store(10, 0x760 + i)
        w += gen.asm("ldi s5, #0xD0E") + gen.store(5, 0x7A1)
        name = "sover%d" % L
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(w).bin())
        data = bytes((0x11 * (k + 1)) & 0xFF for k in range(L))
        with open(os.path.join(out, "pk_%s.stream" % name), "wb") as f:
            f.write(data)
        lines = ["# pk_%s: a %d-byte stream (pk_%s.stream: %s), read a byte at a time, then 4 past its end" % (
                     name, L, name, " ".join("%02x" % b for b in data)),
                 "# run: sm1run -s pk_%s.stream, one packet, nothing queued after it" % name,
                 "# Y:0x7A0 = index of the last read started; Y:0x760 + i = byte i; Y:0x7A1 = 0d0e when every read returned",
                 "# +0xC10 / +0xA98 at the end tell a stop at a read (784: +0xA98 = 0x04C00206) from a finish",
                 "expect Y:0x760..0x%03x = the %d bytes above" % (0x760 + L - 1, L),
                 "# the question (Q37): with Y:0x7A0 = %d, did read %d (the first byte past the end) stop, as 784 says," % (L, L),
                 "#   or return a byte with no stop?  If reads %d..%d return, note their values and whether 0x7A1 = 0d0e" % (L, L + 3),
                 "# x17 models 784: it stops at read %d (Y:0x7A0 = %d, 0x7A1 unwritten)" % (L, L)]
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(lines) + "\n")


def load24(reg, v):
    """asm lines putting the 24-bit value v in s<reg> (s13 is scratch)."""
    v &= 0xFFFFFF
    sv = v - 0x1000000 if v & 0x800000 else v
    if -0x8000 <= sv < 0x8000:
        return ["ldi s%d, #%d" % (reg, sv)]
    hi, lo = v >> 16, v & 0xFFFF
    lines = ["ldi s%d, #%d" % (reg, hi), "ldi s13, #-16", "alu s%d, s13, s%d, #6" % (reg, reg)]
    if lo:
        lo_s = lo - 0x10000 if lo & 0x8000 else lo
        if lo_s < 0:                     # lo >= 0x8000: add 0x10000 + lo_s by adding lo_s and 1 << 16
            lines = ["ldi s%d, #%d" % (reg, hi + 1), "ldi s13, #-16", "alu s%d, s13, s%d, #6" % (reg, reg)]
        lines += ["ldi s13, #%d" % lo_s, "alu s%d, s%d, s13, #14" % (reg, reg)]
    return lines


def relu(out):
    """alu.m D, s0, D, #0x28, #5, #0 = max(0, b) (871): measured for b = -15, -0x8000, 1, 0x10,
    0x7000 only.  Each kit runs it on six 24-bit values in s1..s6 and copies each result >> 8
    into s7..s12 (s14 = 8), so the dump's 16 bits show all 24."""
    sets = {"relu_a": [0, 1, -1, 0x7FFF, -0x8000, 0x018000],
            "relu_b": [0x400000, 0x7FFFFF, -0x800000, -0x400000, 0x00FFFF, 0x3FFF00]}
    for name, vals in sets.items():
        lines = []
        for k, v in enumerate(vals, 1):
            lines += load24(k, v)
        lines += ["ldi s14, #8"]
        lines += ["alu.m s%d, s0, s%d, #0x28, #5, #0" % (k, k) for k in range(1, 7)]
        lines += ["alu s%d, s14, s%d, #6" % (k + 6, k) for k in range(1, 7)]
        body = gen.asm(*lines)
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(body).bin())
        got = run(lines)
        out_lines = ["# pk_%s: alu.m sK, s0, sK, #0x28, #5, #0 = max(0, b) on six 24-bit values" % name,
                     "# s1..s6 = the results' bits 15:0 (0x701..0x706); s7..s12 = bits 23:8 (0x707..0x70c)"]
        for k, v in enumerate(vals, 1):
            v24 = v & 0xFFFFFF
            want = v24 if not v24 & 0x800000 else 0
            x = got["s%d" % k] if got else None
            out_lines.append("b = %06x (%+d): max(0, b) = %06x -> s%d %04x, s%d %04x;  x17 gives %s" % (
                v24, v, want, k, want & 0xFFFF, k + 6, (want >> 8) & 0xFFFF,
                ("%06x" % x) if x is not None else "refused"))
        out_lines.append("# a 16-bit compare would clamp 0x018000, 0x00FFFF and 0x3FFF00 (positive, bit 15 set) to 0: watch those lines")
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(out_lines) + "\n")


def raw_kits(out):
    relu(out)
    stream_overread(out)
    store_s0_near(out)
    store_s0(out)
    a_carry(out)
    styr_late(out)
    mpy_after_load(out)
    vs = gen.asm("x02.vs s0, A12, A12, A0, A12, s9, s3, s4, s11, #1, #0, #0, s0, s0, #0, #0, #7, #0, #0, R0")
    ainc = gen.asm("x02.ainc #9, #9")
    agu = gen.asm("x02.agu R7, R3, #0, #0")
    aa = gen.asm("x02.aa A1, A2, R3, #0, A0, A0")
    for op in ("add", "sub", "and"):
        raw_kit(out, "vs_" + op, vs, op, "x3 inside x02.vs: multiply (s9, s11), X store of s7 at A12, A12 step")
        raw_kit(out, "ainc_" + op, ainc, op, "x3 inside x02.ainc: A9 <- A9 + 1")
    for op in ("sub", "and"):
        raw_kit(out, "agu_" + op, agu, op, "x3 inside x02.agu (w4 mode 0, fact 549 measured add)")
        raw_kit(out, "aa_" + op, aa, op, "x3 inside x02.aa (w4 mode 0, fact 549 measured add)")


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, (pack, ctrl, reg, note) in KITS.items():
        write_kit(out, name, pack, ctrl, reg, note)
        print("pk_%s" % name)
    raw_kits(out)
