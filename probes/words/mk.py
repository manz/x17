"""Unmodelled bundles, measured whole before they are split by field.  Each word in WORDS gets:

  NAME_rJ_pP  seeds (fields.py set J), p1..p15 all P, the bundle, two nops, the sweep dump
              (304 bytes; slot 74 stays 0xBAD if the bundle jumped away first).
  NAME_fP     the flow file, p1..p15 all P: 16 counter bundles before the bundle and 40 after
              it, counter k at Y:0x7A0 + k (the replay list zeroes them), then a halt.  Each counter
              adds 1, so a jump shows as a skipped range or, backwards, a range counted twice.
              Counters 0..15 run before the bundle, 16.. after it (16 and 17 fill its delay slots).
              Read 448 bytes (Y:0x700..0x7DF); only 0x7A0.. matter here.

    python3 -I mk.py [OUTDIR]
"""
import importlib.util
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SW = _load("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
FL = _load("shadow_fields", os.path.join(HERE, "..", "shadow", "fields.py"))

WORDS = {
    "w3b3": [0x00000019, 0x5AD00000, 0x04040000, 0xA2000037],
    "w113": [0x00000002, 0x0002A040, 0x00000090, 0x00680000, 0x00000808, 0x40020000],
}
CBASE = 0x7A0
PRE, POST = 16, 40


def counter(k):
    """Y:[CBASE + k] += 1 (e15, s12, s13 as scratch)."""
    a = CBASE + k
    w = K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s12, e15") + [K.NOP, K.NOP]
    return w + K.asm("ldi s13, #1", "alu s12, s12, s13, #14") + [K.NOP] + K.store(12, a) + [K.NOP]


def zero_runs(body, addrs):
    n = struct.unpack_from("<I", body)[0]
    runs = b"".join(struct.pack("<III", 0x22038000 + 2 * a, 4 | 4 << 28, 0) for a in addrs)
    return struct.pack("<I", n + len(addrs)) + runs + body[4:]


def regs(word, j, p, index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
            + K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump()))


def flow(word, p):
    w = list(FL.seed_set(0)) + K.asm(*K.p_all(p)) + [K.NOP]
    for k in range(PRE):
        w += counter(k)
    w += word
    for k in range(PRE, PRE + POST):
        w += counter(k)
    return zero_runs(K.program(w), [CBASE + k for k in range(0, PRE + POST, 2)])


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for name, word in WORDS.items():
            for j, p in ((0, 0), (0, 1), (1, 1), (2, 1)):
                i += 1
                K.write(out, "%s_r%d_p%d" % (name, j, p), regs(word, j, p, i))
                f.write("%d %s_r%d_p%d one 304\n" % (i, name, j, p))
            for p in (0, 1):
                i += 1
                with open(os.path.join(out, "%s_f%d.bin" % (name, p)), "wb") as g:
                    g.write(flow(word, p))
                f.write("%d %s_f%d one 448\n" % (i, name, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out"))
