"""Four-hundred-and-fifty-seventh round: what 00029dd7 37208000 .. stores at Y:[e1].

ck59: silicon has Y:[0x14F1] = 0x480 by 20029daf 21438000; the st.wr run around 00029dd7 37208000 .. stores s<k> at the
old e1, and 00029dd7 37208000 .. (1588's call, e1 <- 0x14EE) is the only bundle between, entered with
e1 = 0x14F1.  On the route R1 = R4 = s7 = A4 = 0x480.  Each file is kit 443's "run" (route
frame, 00029dd7 37208000 .. to 40000005) then e15 <- 0x14F1, R15 <- Y:[e15], then the dump; rows give one
candidate a distinct value: base, r1 (R1 = 0x501), r4 (R4 = 0x504), s7 (s7 = 0x507),
a4 (A4 = 0x50A).  Read R15.  Read 292 bytes.  Wipe first.

    python3 -I mk457.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk443  # noqa: E402

READ = K.asm("lde e15, #0x14f1", "ldy.r s0, e15, R15") + [K.NOP] * 3


def kit(s=mk443.S, e=mk443.E, r=mk443.R, a=mk443.A):
    body, _ = mk443.C.dump_a()
    return mk443.frame(s, e, r, a) + mk443.RUN + READ + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    B = mk443.bump
    rows = [
        ("base", kit()),
        ("r1", kit(r=B(mk443.R, 0, 0x501))),
        ("r4", kit(r=B(mk443.R, 3, 0x504))),
        ("s7", kit(s=B(mk443.S, 6, 0x507))),
        ("a4", kit(a=B(mk443.A, 3, 0x50A))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out457"))
