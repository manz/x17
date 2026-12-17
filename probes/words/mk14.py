"""Fourteenth round: does a jmp mode-4 call arm the halt deadline, and the MP3 word at 0x22A.

A decoder parks at stream reads on its first packet once it calls with jmp mode 4 (returns back
on x00 control 5 park too).  x17 arms the halt deadline on no call.
  call_kK   main writes Y:0x700 = 0x111, calls SUB (q 0x200, 0x4080000B | SUB << 5); the call's two
            delay slots are nops; SUB writes nothing, runs K nops, then halts (no return).  The
            halt comes K + 2 words after the call.  Read 16 bytes; +0xA98 / +0xC10 tell completion
            from a park (an armer's deadline is 7 words).
  jmp_kK    the same with jmp mode 1 (always, relative) to SUB instead of the call: the control.
w22a  01a2f2b7 020c0000 80500604: an x17 (low5 0x17) with an S2 of class 100, which x17 has no
      row for.  w22a_sJ_pP as mk11's files; w22a_fP as mk.py's flow files (a stop shows as
      counters 16.. never run, a jump as a skipped range).

    python3 -I mk14.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
MK = M11.MK

SUB = 0x200
W22A = [0x01A2F2B7, 0x020C0000, 0x80500604]
KS = (0, 2, 4, 5, 6, 8, 12, 24)


def deadline(jump, k):
    q = {}
    main = K.seeds() + K.asm("ldi s10, #0x111") + K.store(10, K.YOUT) + [K.NOP]
    at = len(main)
    main += [jump(at), K.NOP, K.NOP] + K.asm("ldi s10, #0xbad") + K.store(10, K.YOUT) + K.asm("x17.halt")
    assert len(main) < SUB - 4
    q.update(enumerate(main))
    q.update((SUB + i, w) for i, w in enumerate([K.NOP] * k + K.asm("x17.halt")))
    return K.lanes_bin(q)


def call(at):
    return 0x4080000B | SUB << 5


def jmp1(at):
    return 0x4020000B | ((SUB - at) & 0xFFFF) << 5


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        def put_bin(name, data, n):
            nonlocal i
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(data)
            f.write("%d %s one %d\n" % (i, name, n))
        for k in KS:
            put_bin("call_k%d" % k, deadline(call, k), 16)
        for k in (0, 5, 12):
            put_bin("jmp_k%d" % k, deadline(jmp1, k), 16)
        for j, p in ((0, 0), (0, 1), (1, 0)):
            i += 1
            K.write(out, "w22a_s%d_p%d" % (j, p), M11.regs(W22A, j, p, i))
            f.write("%d w22a_s%d_p%d one 312\n" % (i, j, p))
        for p in (0, 1):
            put_bin("w22a_f%d" % p, MK.flow("w22a", W22A, p), 448)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out14"))
