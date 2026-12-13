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
    lands at X:[A8]?  Both stx and x02 store xd[15:0] << 8, the last X word read (709, 1175,
    1176)."""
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
                 "# x17 predicts s4 = s5 = %s" % ("0000" if name == "s0_zero" else "1100 (the latch, 1175)"),
                 "pack? 0x704 s4   0000  stores 0",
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
            x17 = "s4 0000, s7 0000 (a read right before zeroes the store, 1175)"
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


STORE_VS = "x02.vs s0, A8, A8, A0, A8, s0, s0, s0, s0, #1, #0, #0, s0, s0, #0, #0, #0, #0, #0, R0"
NOP_LINE = "alu s0, s0, s0, #0"


def store_s0_dist(out):
    """How many bundles before a store from s0 must an X read be to reach the latch it stores?
    xld10 s3 <- X:0x600 = 0x0ABC, d - 1 nops, then stx / x02.vs from s0 at A8 = 0x1b8b
    (facts 1175: distance 1 stores 0)."""
    pre = ["lda A8, #0x280", "ldi s15, #0x5A5A", "stx A8, s15",
           "lda A10, #0x600", "ldi s15, #0xABC", "stx A10, s15",
           "lda A17, #0x1b8b", "ldi s15, #0x1E1E", "stx A17, s15",
           "ldi s15, #0xF23", "ldi s4, #0", "ldi s5, #0", "ldi s9, #8",
           "lda A8, #0x1b8b", "lda A1, #0x600", NOP_LINE, NOP_LINE]
    post = [NOP_LINE] * 4 + ["lda A1, #0x1b8b", NOP_LINE, NOP_LINE, "xld10 s0, #1, #0, s4, #0", NOP_LINE, NOP_LINE,
                             "lda A1, #0x280", NOP_LINE, NOP_LINE, "xld10 s0, #1, #0, s5, #0", NOP_LINE, NOP_LINE,
                             "alu s7, s9, s4, #6", "alu s8, s9, s5, #6", NOP_LINE, NOP_LINE]
    lines = ["# pk_ld_*: xld10 s3 <- X:0x600 = 0x0ABC, then d-1 nops, then a store from s0 at A8 = 0x1b8b (X:0x1b8b seeded 0x1E1E).",
             "# readback: s4/s7 = X:0x1b8b bits 15:0 / 23:8; s3 (0x703) = 0abc checks the load.",
             "# 0abc00 (s4 bc00, s7 0abc): the load reached the latch; 000000: distance 1 (1175).",
             "# x17 predicts 000000 for d = 1, 0abc00 for d >= 2."]
    for kind, store in (("vs", gen.asm(STORE_VS)), ("stx", gen.asm("stx A8, s0"))):
        for d in (1, 2, 3, 4):
            body = gen.asm(*pre) + gen.asm("xld10 s0, #1, #0, s3, #0") + [gen.NOP] * (d - 1) + store
            name = "pk_ld_%s%d" % (kind, d)
            with open(os.path.join(out, name + ".bin"), "wb") as f:
                f.write(gen.straight(body + [gen.NOP, gen.NOP] + gen.asm(*post)).bin())
            lines.append("%s: %s from s0, load %d bundle(s) before" % (name, "x02.vs" if kind == "vs" else "stx", d))
    with open(os.path.join(out, "pk_ld.expect"), "w") as f:
        f.write("\n".join(lines) + "\n")


def store_s0_tap(out):
    """An x03.tap0 or xld10 X read in the bundle right before a store from s0 (1175: both give 0)."""
    tap = [0x40000003, 0x00006001, 0x000A0000, 0x00000005, 0x00002818, 0x00040002]  # s3 <- X:[A5], A5 += 1
    pre = ["lda A10, #0x600", "ldi s15, #0xABC", "stx A10, s15",
           "lda A17, #0x1b8b", "ldi s15, #0x1E1E", "stx A17, s15",
           "ldi s15, #0xF23", "ldi s4, #0", "ldi s9, #8",
           "lda A8, #0x1b8b", "lda A1, #0x600", "lda A5, #0x600", NOP_LINE, NOP_LINE]
    post = [NOP_LINE] * 4 + ["lda A1, #0x1b8b", NOP_LINE, NOP_LINE, "xld10 s0, #1, #0, s4, #0", NOP_LINE, NOP_LINE,
                             "alu s7, s9, s4, #6", NOP_LINE, NOP_LINE]
    lines = ["# pk_tp_*: an X read of X:0x600 = 0x0ABC in the bundle right before a store from s0 at A8 = 0x1b8b.",
             "# readback: s4/s7 = X:0x1b8b bits 15:0 / 23:8; s3 (0x703) = 0abc checks the read.",
             "# 0abc00 (s4 bc00, s7 0abc): the read reached the store at distance 1;  000000: the 1175 zero.",
             "# x17 predicts 000000 for all four."]
    for rname, rd in (("tap", tap), ("xld", gen.asm("xld10 s0, #1, #0, s3, #0"))):
        for sname, st in (("stx", gen.asm("stx A8, s0")), ("vs", gen.asm(STORE_VS))):
            name = "pk_tp_%s_%s" % (rname, sname)
            body = gen.asm(*pre) + rd + st + [gen.NOP, gen.NOP] + gen.asm(*post)
            with open(os.path.join(out, name + ".bin"), "wb") as f:
                f.write(gen.straight(body).bin())
            lines.append("%s: %s then %s from s0" % (name, "x03.tap0" if rname == "tap" else "xld10",
                                                     "stx" if sname == "stx" else "x02.vs"))
    with open(os.path.join(out, "pk_tp.expect"), "w") as f:
        f.write("\n".join(lines) + "\n")


def store_s0_w24(out):
    """Which 16 bits of a 24-bit X word does the store from s0 keep (1176: bits 15:0, << 8)?"""
    post = [NOP_LINE] * 4 + ["lda A1, #0x1b8b", NOP_LINE, NOP_LINE, "xld10 s0, #1, #0, s4, #0", NOP_LINE, NOP_LINE,
                             "alu s7, s9, s4, #6", NOP_LINE, NOP_LINE]
    lines = ["# pk_w24_*: X:0x600 = a 24-bit word W; xld10 s3 <- it, a nop, then a store from s0 at A8 = 0x1b8b (distance 2).",
             "# readback: s4 (0x704) = X:0x1b8b bits 15:0, s7 (0x707) = bits 23:8; s3 (0x703) = W bits 15:0 checks the load.",
             "# x17 predicts W bits 15:0 << 8."]
    for wname, w in (("123456", 0x123456), ("abcdef", 0xABCDEF)):
        for kind, store in (("vs", gen.asm(STORE_VS)), ("stx", gen.asm("stx A8, s0"))):
            pre = load24(15, w) + ["lda A10, #0x600", NOP_LINE, "stx A10, s15",
                                   "lda A17, #0x1b8b", "ldi s15, #0x1E1E", "stx A17, s15", "ldi s4, #0", "ldi s9, #8",
                                   "lda A8, #0x1b8b", "lda A1, #0x600", NOP_LINE, NOP_LINE]
            body = gen.asm(*pre) + gen.asm("xld10 s0, #1, #0, s3, #0") + [gen.NOP] + store
            name = "pk_w24_%s_%s" % (kind, wname)
            with open(os.path.join(out, name + ".bin"), "wb") as f:
                f.write(gen.straight(body + [gen.NOP, gen.NOP] + gen.asm(*post)).bin())
            lo, hi = (w << 8) & 0xFFFFFF, (w >> 8) << 8
            lines.append("%s: W = %06x. bits 15:0 << 8 -> %06x (s4 %04x s7 %04x); bits 23:8 << 8 -> %06x (s4 %04x s7 %04x); "
                         "W unshifted -> s4 %04x s7 %04x" % (name, w, lo, lo & 0xFFFF, lo >> 8, hi, hi & 0xFFFF, hi >> 8,
                                                             w & 0xFFFF, w >> 8))
    with open(os.path.join(out, "pk_w24.expect"), "w") as f:
        f.write("\n".join(lines) + "\n")


def x3_abs_or(out):
    """x3 |b| (adder code 0x0E, m 7) and x3 OR (codes 22 / 31, m 2) at 24 bits (594, 628)."""
    vals = [-0x800000, -1, 0x7FFFFF, 0x018000, -0x8000, 0x00FFFF]
    s15 = 0x0A5A5A

    def vc(dest, a, b, code, m):
        return "x02.vc s0, A0, A0, A0, A0, s13, s3, s4, s14, #1, #%d, #%d, %s, %s, #%d, #0, #%d, #0, R0" % (
            dest >> 2, dest & 3, a, b, m, code)

    kits = {"x3abs": (0x0E, 7, lambda v: abs(v) & 0xFFFFFF, "|b|", "s0"),
            "x3or22": (22, 2, lambda v: (v | s15) & 0xFFFFFF, "b | s15", "s15"),
            "x3or31": (31, 2, lambda v: (v | s15) & 0xFFFFFF, "b | s15", "s15")}
    for name, (code, m, fn, what, a) in kits.items():
        lines = []
        for k, v in enumerate(vals, 1):
            lines += load24(k, v)
        lines += load24(15, s15)
        lines += [vc(k, a, "s%d" % k, code, m) for k in range(1, 7)]
        lines += ["ldi s14, #8"] + ["alu s%d, s14, s%d, #6" % (k + 6, k) for k in range(1, 7)]
        with open(os.path.join(out, "pk_%s.bin" % name), "wb") as f:
            f.write(gen.straight(gen.asm(*lines)).bin())
        got = run(lines)
        txt = ["# pk_%s: x02.vc third slot code %d, m %d: sK <- %s, K = 1..6 (s15 = %06x); the multiply -> s13/s14 (scratch)"
               % (name, code, m, what, s15),
               "# s1..s6 (0x701..0x706) = bits 15:0; s7..s12 (0x707..0x70c) = bits 23:8"]
        for k, v in enumerate(vals, 1):
            w = fn(v)
            x = got["s%d" % k] if got else None
            txt.append("b = %06x: %s = %06x -> s%d %04x, s%d %04x;  x17 gives %s" % (
                v & 0xFFFFFF, what, w, k, w & 0xFFFF, k + 6, (w >> 8) & 0xFFFF, "%06x" % x if x is not None else "refused"))
        txt.append("# x3 runs nothing: sK keeps b; a 16-bit |b| shows on 0x018000 / 0x00FFFF / -0x800000")
        with open(os.path.join(out, "pk_%s.expect" % name), "w") as f:
            f.write("\n".join(txt) + "\n")


def mpy_sign(out):
    """x02's multiply with sgn w1[17:15] = 4 (unsigned x unsigned, floor P / 2^24) and 1 (signed, round
    P / 2^23; -1 x -1 saturates both halves, 402 / 1183) on operands with bit 23 set."""
    m24 = 0xFFFFFF
    vals = [0x800000, 0xFFFFFF, 0x7FFFFF, 0x000001]

    def sx(v):
        return v - 0x1000000 if v & 0x800000 else v

    post = ["ldi s13, #8", "alu s12, s13, s9, #6", "alu s14, s13, s11, #6"]
    lines = ["# pk_ms_<sgn>_<a>_<b>: s3 = a, s4 = b; x02.vc s9 (high), s11 (low) <- s3 * s4, sgn field w1[17:15] = 4 or 1.",
             "# 24-bit readback: hi = s12 (0x70c) << 8 | s9 (0x709) & 0xff; lo = s14 (0x70e) << 8 | s11 (0x70b) & 0xff.",
             "# sgn 4: lo is the same for every signedness; hi tells uu / ss / su / us apart."]
    for g in (4, 1):
        for a in vals:
            for b in vals:
                x = "x02.vc s0, A0, A0, A0, A0, s9, s3, s4, s11, #%d, #0, #0, s0, s0, #0, #0, #0, #0, R0" % g
                src = load24(3, a) + load24(4, b) + [x]
                name = "pk_ms_%d_%06x_%06x" % (g, a, b)
                with open(os.path.join(out, name + ".bin"), "wb") as f:
                    f.write(gen.straight(gen.asm(*(src + [NOP_LINE] * 2 + post))).bin())
                r = run(src)
                x17 = "x17 hi %06x lo %06x" % (r["s9"] & m24, r["s11"] & m24) if r else "x17 refuses"
                if g == 4:
                    hyp = {"uu": a * b, "ss": sx(a) * sx(b), "su": sx(a) * b, "us": a * sx(b)}
                    alt = "  ".join("%s hi %06x" % (k, (p >> 24) & m24) for k, p in hyp.items())
                    lines.append("%s: %s | %s" % (name, x17, alt))
                else:
                    lines.append("%s: %s" % (name, x17))
    with open(os.path.join(out, "pk_ms.expect"), "w") as f:
        f.write("\n".join(lines) + "\n")


def stall_slope(out):
    """Stall pairs timed by slope: OUTER x INNER iterations of M copies of a pair plus a 4-bundle
    inner overhead; time OUTER = 40 and 160, slope / (120 * INNER * M) = time per pair."""
    inner, copies = 100, 128
    pairs = {
        "xstld_same": ["stx A8, s9", "xld10 s0, #1, #0, s7, #0"],
        "xstld_other": ["stx A9, s9", "xld10 s0, #1, #0, s7, #0"],
        "xst_nop": ["stx A8, s9", NOP_LINE],
        "yld_use": ["ldy s4, e6", "alu s7, s4, s4, #14"],
        "yld_nouse": ["ldy s4, e6", "alu s7, s11, s11, #14"],
        "nop2": [NOP_LINE, NOP_LINE],
    }

    def program(pair, outer, n_inner):
        src = ["        ldi s2, #1", "        ldi s5, #0", "        ldi s8, #%d" % (outer - 1),
               "        ldi s12, #%d" % (n_inner - 1), "        ldi s9, #0x123", "        ldi s11, #5",
               "        lda A8, #0x280", "        lda A1, #0x280", "        lda A9, #0x300", "        lde e6, #0x7F0",
               "        " + NOP_LINE, "        " + NOP_LINE, "outer:  ldi s6, #0"]
        body = ["        " + x for x in pair] * copies
        body[0] = "inner:  " + pair[0]
        src += body
        src += ["        ptst p1, s6, #7, #0x0B", "        jmp #2, #1, inner",     # s6 vs s12 (inner limit)
                "        alu s6, s6, s2, #14", "        " + NOP_LINE,
                "        ptst p2, s5, #6, #0x0B", "        jmp #2, #2, outer",     # s5 vs s8 (outer limit)
                "        alu s5, s5, s2, #14", "        " + NOP_LINE,
                "        x17.halt"]
        return src

    notes = ["# pk_sl_<pair>_o<OUTER>: OUTER x %d inner iterations, each %d copies of the pair + 4 overhead." % (inner, copies),
             "# per pair = (t(o160) - t(o40)) / (120 * %d * %d); compare against pk_sl_nop2 for the stall." % (inner, copies)]
    for name, pair in pairs.items():
        for outer in (40, 160):
            p = gen.Prog()
            p.put(0, gen.asm(*program(pair, outer, inner)))
            with open(os.path.join(out, "pk_sl_%s_o%d.bin" % (name, outer)), "wb") as f:
                f.write(p.bin())
        notes.append("pk_sl_%s: %s" % (name, " ; ".join(pair)))
    with open(os.path.join(out, "pk_sl.expect"), "w") as f:
        f.write("\n".join(notes) + "\n")


def raw_kits(out):
    relu(out)
    stream_overread(out)
    store_s0_near(out)
    store_s0(out)
    a_carry(out)
    styr_late(out)
    mpy_after_load(out)
    store_s0_dist(out)
    store_s0_tap(out)
    store_s0_w24(out)
    x3_abs_or(out)
    mpy_sign(out)
    stall_slope(out)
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
