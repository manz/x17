"""Three-hundred-and-fourth round: does 30a72404 00a0051a ..'s 8-bit stream read consume?

Silicon reads s6 0x68 at 30a72404 00a0051a .. on both band passes of packet 0; x17 (1354: the next 8 stream
bits) gets 0x68 then 0xD.  Kit 127's jump_only body (30a72404 00a0051a .., its jump landing on nops at
q + 0x28) twice in a row, with the stream on, s6 copied out after each.  Slot 0 = the first s6,
slot 1 = the second.  Read 8 bytes.
  twice_pat   stream 12 34 56 78 9A BC DE F0 repeated (peek: 0x12, 0x12; consume 8: 0x12, 0x34)
  twice_ff    stream FF.. (control: 0xFF, 0xFF)

    python3 -I mk304.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk127  # noqa: E402

PAT = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32


def kit():
    full = mk127.M124.kit(False, False)
    seeds = K.seeds()
    w = mk127
    head_len = len(full) - len(K.out_s(6, 0)) - (len(w.WORD) + 0x28 - len(w.WORD) + len(w.LAND) + 2)
    assert full[head_len:head_len + len(w.WORD)] == w.WORD
    one = w.body(True, False, False, False)
    return seeds + w.ENABLE + full[len(seeds):head_len] + one + K.out_s(6, 0) + one + K.out_s(6, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, stream) in enumerate((("twice_pat", PAT), ("twice_ff", b"\xff" * 256)), 1):
            K.write(out, name, kit())
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(stream)
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out304"))
