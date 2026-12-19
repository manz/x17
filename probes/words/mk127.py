"""Hundred-and-twenty-seventh round: which word of 1353's sequence reads 8 stream bits into s6?

Kit 126: the jump 30a72404 .. 3300001d, slots b0a689d6 00a04500 60002180 (q + 6) and 8050302b
(q + 9), landing 80362a8b (q + 0x28), from the decoder's registers with the stream on, put the next 8
stream bits in s6 (FF / 00 / 0x12).  Here one word at a time is kept (the others nops); stream FF;
slot 0 = s6.  Read 4 bytes.
  jump_only, jump_slot1, jump_slot2, jump_land, slots_land_only (no jump: the slots and the landing
  word run in a row)

    python3 -I mk127.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk124", os.path.join(HERE, "mk124.py"))
M124 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M124)
WORD, SLOT1, SLOT2, LAND = M124.WORD, M124.SLOT1, M124.SLOT2, M124.LAND
ENABLE = K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]
N = K.NOP


def body(jump, s1, s2, land):
    w = (WORD if jump else [N] * 6) + (SLOT1 if s1 else [N] * 3) + (SLOT2 if s2 else [N])
    if jump:
        w += [N] * (0x28 - len(w))
    return w + (LAND if land else [N]) + [N, N]


CASES = (("jump_only", (True, False, False, False)), ("jump_slot1", (True, True, False, False)),
         ("jump_slot2", (True, False, True, False)), ("jump_land", (True, False, False, True)),
         ("slots_land_only", (False, True, True, True)))


def kit(flags):
    full = M124.kit(False, False)
    seeds = K.seeds()
    head_len = len(full) - len(K.out_s(6, 0)) - (len(WORD) + 0x28 - len(WORD) + len(LAND) + 2)
    assert full[head_len:head_len + len(WORD)] == WORD
    return seeds + ENABLE + full[len(seeds):head_len] + body(*flags) + K.out_s(6, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, flags) in enumerate(CASES, 1):
            K.write(out, name, kit(flags))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xff" * 256)
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out127"))
