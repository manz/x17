"""One frontier word alone: the standard kit for a form x17 refuses.

    python3 -I alone.py OUTDIR Q W0 [W1 ..]

Files (wipe the result block first; INDEX column 4 is the read size):
  wQ_S_P_H   census.py's frame: seed set S (A gen.py, B shifted), p all P, dump half H (_a: 73
             slots, _b: e1 / s13 / s14).  No marker 0x5A5 = the word jumped.
  oK_Q, xK_Q _a, A seeds, p all 0 but pK / p all 1 but pK: which p a jump or write follows.
  nP_Q       near frame: the word at q 0x100 and two nops (its delay slots), then s9 += 1 on
             every bundle to 0x3F00, p all P: s9 = 0x3F00 - target for a forward jump past
             them (fall-through reads 0x3F00 - 0x102 - len).  4 bytes.
  bP_Q       mk338's backward frame (word at q 0x3E00, slide 0x180 .. 0x3D00), p all P:
             s9 = 0x3D00 - target.  4 bytes.
x17 replays every file into PRED.txt where it can ("error" where it refuses the word).
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "words"))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk337 import frame  # noqa: E402
from mk338 import END, SLIDE, backward, jmp  # noqa: E402


def near(word, p, at=0x100):
    w = K.seeds() + K.asm(*K.p_all(p)) + K.asm("ldi s13, #1", "ldi s9, #0") + [K.NOP]
    w += jmp(len(w), at)
    w += [K.NOP] * (at - len(w)) + list(word) + [K.NOP, K.NOP]
    w += SLIDE * (END - len(w))
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def files(q, word):
    for shift in (0, 1):
        for p in (0, 1):
            for half in ("a", "b"):
                words, slots = C.kit(word, shift, p, half)
                yield "w%04x_%s_%d_%s" % (q, "AB"[shift], p, half), words, slots
    for k in range(1, 16):
        for tag, preset in (("o", (0, (k,))), ("x", (1, (k,)))):
            words, slots = frame(list(word), preset)
            yield "%s%d_%x" % (tag, k, q), words, slots
    for p in (0, 1):
        yield "n%d_%x" % (p, q), near(word, p), 1
        yield "b%d_%x" % (p, q), backward(list(word), tuple(range(1, 16)) if p else ()), 1


def replay(path, slots):
    r = subprocess.run([K.X17, "replay", "--steps", str(C.STEPS), "--read", str(2 * slots), path],
                       capture_output=True, text=True)
    out = r.stdout.split()
    if r.returncode != 0:
        return "error" if "error" in (r.stdout + r.stderr) else "timeout"
    return " ".join(out)


def main(out, q, *ws):
    q, word = int(q, 16), [int(w, 16) for w in ws]
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as idx, open(os.path.join(out, "PRED.txt"), "w") as pred:
        for i, (name, words, slots) in enumerate(files(q, word), 1):
            K.write(out, name, words)
            idx.write("%d %s one %d\n" % (i, name, 4 * slots))
            pred.write("%s %s\n" % (name, replay(os.path.join(out, name + ".bin"), slots)))
    print("%d files" % i)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
