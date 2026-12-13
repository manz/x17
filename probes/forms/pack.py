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
    "waw": ([x02vc(x3_d=11, m=3, code=31)],
            [x02vc(), "x18.and s11, s5, s6"],
            "s11", "x3 and the low product both write s11: which one lands is unmeasured"),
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


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for name, (pack, ctrl, reg, note) in KITS.items():
        write_kit(out, name, pack, ctrl, reg, note)
        print("pk_%s" % name)
