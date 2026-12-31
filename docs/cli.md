# x17 commands

`x17 <command> --help` prints a command's flags. The syntax of `.sm` files is in [ASSEMBLY.md](../ASSEMBLY.md).

## asm, disasm, fmt

- `x17 asm FILE.sm` assembles one program at q0: two passes, labels, `.const`, constant expressions, branch targets,
  `.assert`, `.include`, macros and `.if`. `examples/labels.sm` and `examples/macros.sm` show them.
- `x17 disasm WORDS...` or `x17 disasm FILE.bin` decodes words back to source.
- `x17 fmt FILE.sm...` rewrites files in the canonical layout. `--check` only reports, for CI.

## image

`x17 image -o OUT.x17i [-g OUT.json] FILE.sm` writes the init passes, the decoder at row 0x40, the X and Y data of
each pass and the parameter block as one image file, plus a JSON debug sidecar with `-g` (ASSEMBLY.md, Placement and
layout).

## run

`x17 run FILE.sm` assembles a program, runs it to its halt and prints the registers and the memory it wrote. It says
so when the program stops in a way that never completes on the chip.

- `--steps N` stops after N bundles and prints the state there.
- `--profile N` prints the N bundles run most often, with their source.

A bundle of any form takes about 37.4 ns on the chip with the clock divider at 3, and about 9.27 ns at divider 0. The
sm1 clock itself is unread, so "one bundle per cycle" is inferred.

## play

`x17 play IMAGE.x17i -p PACKETS -o OUT.pcm` runs an image as the host does: the init passes at q0, then each packet
through `src/host.zig` from q256. It writes the drained s16 PCM. A packet file is, for each packet, its length as a
little-endian u32, then its bytes.

A form x17 doesn't model stops the run with its packet, pc and words. A run where packets went in, nothing came out and
every run ended waiting on the stream fails with exit 2: the program likely wants a word from the host.

What the host gives the program:

| Flag | Effect |
|---|---|
| `-r HZ` | sample rate |
| `-y ADDR=VAL`, `-x ADDR=VAL` | a word written to Y or X |
| `--len-y ADDR`, `--len-y-bits ADDR` | each packet's length, in bytes or bits, written to Y:ADDR before that packet |
| `--p-entry BITS` | p1..p15 before the first init pass (bit k = p<k>) |

Where it goes wrong:

| Flag | Effect |
|---|---|
| `--trap-list` | skips unmodelled forms as nops and ranks them by hits, instead of stopping |
| `--trace N` | prints the first N bundles run, with the registers and predicates each changed and its X and Y reads and writes; `--trace-from PKT` starts at a packet |
| `--trace-sat` | lists every q where an ALU subtraction saturated on signed overflow, with its hits: the places code that counts on a wrap goes wrong |
| `--stop-at Q` | stops before the bundle at decoder q; `--stop-skip K` lets K arrivals through first |
| `--stop-after N` | stops after N bundles |
| `--dump-after-packet N` | stops once packet N's run has ended and its output was drained |
| `--dump FILE` | writes the state at the stop, or at any trap, as JSON: registers, predicates and every X and Y word written |
| `--profile N` | where the time goes, N rows per table: packets, functions, blocks and bundles |

What an earlier program left behind:

| Flag | Effect |
|---|---|
| `--after IMAGE=PACKETS` | plays another image first and starts on the P, X and Y words, registers and latches it left, as a host that loads the next image does; repeatable |
| `--clear-p` | with `--after`, zeroes P's first 64 KB in between |
| `--leftover-y BASE=FILE`, `--leftover-x BASE=FILE` | words left in the SRAM before the first pass loads; the x17i's own data and rows replace them where they overlap |
| `--poison SEED` | starts with junk in every register, and makes every word nothing stored read as junk |
| `--poison-mem SEED` | the same for memory only |
| `--unset-reads` | counts the X and Y reads of words nothing stored |
| `--unset-list` | lists each such address with the q that read it |
| `--unset-stop` | stops at the first one |

## export

`x17 export -o OUT.bin MODE=IMAGE.x17i...` packs one image per configure mode for a host. It holds, for each pass, the
runs a host's CPU uploads into the engine's SRAM (P lane by lane, X, Y and parameters through the x17i's map or the
mode's view), and the decoder's entry q when it sits below row 0x40. The format, and what it refuses, are in
`src/export.zig`.

## patch

`x17 patch --halt-at Q -o OUT.x17i IN.x17i` copies an image with `x17.halt` and two nops over decoder q to q+4. A stop
on the chip can then be compared with `x17 play --stop-at Q --dump FILE`. Q should start a bundle.

## The rest

`x17 replay` runs a probe kit's program; `--after KIT.bin` runs another one first and keeps the memory, registers and
program words it left, `--fill BYTE` gives every cell nothing stored that byte, as a host that clears
the memory leaves it, and `--poison SEED` starts on junk, so a cell that changes with it reads something the kit never
set. `--twice` runs the kit two times with no init passes between, so the second run finds the flags the first one left, and
`--boot` starts as the first kit after a boot does, with p15 set. `x17 map` prints the memory map an image runs under, `x17 check` replays measured results through
the emulator, `x17 forms` lists the known forms, and `x17 doc` prints the instruction reference.
