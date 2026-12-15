"""x17 image (one init pass, rows 0..5, no data) -> host replay list with
the own-all gate's measured tail in rows 6..11 (Y:2 <- s5).

Replay list: u32 run count; per run u32 addr, u32 len | width << 28, bytes.
One run per lane."""
import struct
import sys

# ROWS: six zero rows past the stop at row 9 clear an older program's
# leftovers from the fetch window (fact 1196).
PROG, LANE, ROWS, CODE_ROWS = 0x22020000, 0x4000, 16, 6
# (row, lane, word): st.y Y:2, ldi s1 #0x123, x17, mv [a1] <- s5, stop.
TAIL = [(6, 2, 0x2000004F), (6, 3, 0xCA20246B), (7, 3, 0x00000017),
        (8, 0, 0x35308000), (9, 0, 0xA0000002)]

img = open(sys.argv[1], "rb").read()
assert img[:4] == b"X17I" and struct.unpack_from("<HH", img, 4) == (1, 1)
kind, pas, _, addr, rows = struct.unpack_from("<BBHII", img, 8)
assert (kind, pas, addr) == (1, 0, 0) and len(img) == 20 + 16 * rows
words = struct.unpack_from(f"<{rows * 4}I", img, 20)
lanes = [[0] * ROWS for _ in range(4)]
for r in range(rows):
    for lane in range(4):
        w = words[4 * r + lane]
        assert r < CODE_ROWS or w == 0, f"code past row {CODE_ROWS - 1}: r{r}l{lane}"
        lanes[lane][r] = w
for r, lane, w in TAIL:
    lanes[lane][r] = w
runs = b""
for lane in range(4):
    data = b"".join(struct.pack("<I", w) for w in lanes[lane])
    runs += struct.pack("<II", PROG + lane * LANE, len(data) | 4 << 28) + data
open(sys.argv[2], "wb").write(struct.pack("<I", 4) + runs)
