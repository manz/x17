# SM1 programmer's handbook

The sm1 is the audio DSP in the S5L8702 (iPod Classic 6G). This handbook describes it as a
programmer sees it: memories, registers, bundles, timing, arithmetic, addressing, program control
and the host contract. The per-form encodings live in the instruction reference
(`reference.md`, generated from `src/isa.toml` by `x17 doc`).

The layout follows the period DSP family manuals (Motorola DSP56000, ADSP-2100). That is a layout
choice only: nothing here assumes those parts behave like this one.

## How to read this handbook

Every fact carries one of three levels:

- **Measured**: observed on silicon with a probe program of ours. The cite is `§N` or `fact N`, a
  numbered measurement, or an x17 silicon gate (`src/silicon_gates.zig`, `own-*`).
- **Inferred**: follows from measured facts but was not observed directly. It is always labelled.
- **Undefined**: either never measured, or measured to wedge or to be inconsistent. Programs must
  not rely on it. Appendix A lists these.

This document carries interface facts only: what the machine does. It describes no
particular program.

## 1. Overview

- One sequencer issuing **bundles** of 1 to 7 32-bit **syllables**. A bundle's slots all read
  their operands before any slot writes (§47, §491).
- Two data memories: **X** (24-bit words) and **Y** (16-bit halfwords), plus a 4-lane program
  memory.
- A 24-bit data path, with a 48-bit multiply-accumulator (§701).
- Three address banks: **e** (Y addresses), **A** (X addresses) and **R** (modifiers). Several
  address units combine them: AGU10, AGU10B, AGU3, AGUA and agu_xr.
- No interrupts, no traps, no flags register (none found). Hazards are the programmer's job.

**Identity.** The block's PrimeCell ID registers (+0xFD0..+0xFFC) read designer 0x3B (ARM), part
0x902, class 0xD. OpenOCD's part table names 0x902 "OptimoDE DESS", ARM's
configurable VLIW data engine. The patent lineage is AudioDE (US 7,920,584 B2) and PICO/VLIW. These corroborate the identity; no encoding in this handbook comes from them.

## 2. Memory map

| Space | Unit | Host view | Notes |
|---|---|---|---|
| X | 24-bit word | `0x22030000 + 4*a`, one word per 32-bit cell | stores keep 24 bits (§51, §371); some read paths see only [15:0], placed at [23:8] (§161, §236) |
| Y | 16-bit halfword | `0x22038000 + 2*a` | 16-bit addresses; only some windows exist (below) |
| P | 32-bit syllable | lane n at `0x22020000 + n*0x4000 + 4*row` | 4 lanes x 0x1000 rows = 0x4000 syllables (§2) |

- **Y windows.** The descriptor table the host uploads at +0x938 sets which X and Y ranges the
  program can reach, per codec mode (fact 960); some Y ranges are 32 bits wide (§2). Chapter 12
  covers it. Y:0xFD80..0xFDFF sits at 0x2203FF00 in every mode, and the status mailbox is
  Y:0xFD94 = 0x2203FF28 (§18, §81).
- **Program order.** The sequencer's q order runs column-major over row pairs:
  `q = 8*(row/2) + 2*lane + (row%2)` (§45). The pc counts syllables in q order.
- **Mode 0** (chapter 12) programs use X:0..0x1BFF. X is 0x1C00 words with no alias: above it, stores vanish
  and reads give 0 (§649, §653). Y:0..0x2E7F is 16-bit and host-visible in place (§653).
  Y:0x2E80..0x2EFF is one 32-bit host word per address: a store keeps s[23:0] in bytes 0..2 and
  leaves byte 3 untouched, so the host masks or sign-extends it (§656). 128 24-bit samples per
  fill.
- **A0 is a bus (§2206 to §2212).** A load or store through A0 goes where the bundle before says, for that one bundle;
  behind a nop that is X:0. A bundle that writes A0 leaves the word it sends there: `lda A0, #0x344` gives X:0x344.
  Any other leaves the sum of its address slot, whatever the register it writes gets (§2212): an `agua` step leaves
  the new address, and an idle slot adds 1 to A0, which is why `lda A7` with any number gives X:1. The long words 0x00
  to 0x03 write two A registers: the bus takes the word of the first write that names A0, and 0 when neither does. The words without
  an address slot leave their bits h[20:5], a number there or not: `ldi s8, #0x344` gives X:0x344, `alu s0, s6, s7,
  #0xe` X:0x18E. `ldy` leaves the word it read and `stx` 0. Behind an `lda`, a 0x18 class 110 load through A0 gives 0
  and not X:1 (§2208). So `x A0, s10` right behind a step of A6 stores at the stepped A6: leave a nop between them if
  you mean X:0. In an `agua` sum A0 is always 0, and a compare on A0 does not read the bus either. Behind words not
  measured, x17 refuses `stx`, 0x0F and 0x12 stores through A0 and lets a load read X:0.
  `x03.acp An, A0, ...` right after a head immediate may read A0 as that immediate (§1206,
  inferred): x17 refuses its #0 form (A0 feeds it) right after lde, ldi or rimm. The #1 form
  (a Y read) matches x17 after lde at 0, 1 and 2 nops.
- **Mirrors and wrap** above the top of any space: undefined. Runaway pcs reached 0xEDBB (§18).

## 3. Registers

| Bank | Count | Width | Notes |
|---|---|---|---|
| s | 16 | 24 | data; s0 reads 0 and drops writes (§438), but x17's `mv` reads the real s0 (§70) |
| e | 16 | 16 | Y addresses, wrap at 16 bits (§59, §88); `rop` passes e and R to s sign-extended (§810) |
| R | 16 | 16 | modifiers; R0 is hardwired 0 (§88) |
| A | 32 | 16+ | X addresses; A0 is a bus that reads 0 when idle (§122, §2206); tst sees A as 16-bit signed (§375); wider bits unknown. A25..A31 are not registers (§1907, below) |
| p | 16 | 1 | predicates; p0 is hardwired true (§86) and writes to it are undefined (after §608) |

- **Every A destination is 5 bits wide (§1903, kit 662).** The second word's field beside the head is
  {S[3:0], h[31]} on 0x0E, 0x14, 0x16 and 0x17; 0x0F class 101 uses h[29:25] and 0x0B h[19:15]. S[3], h[29] and
  h[19] had looked like switches that turn the write off: with them set the word writes A16..A30.
- **A25..A31 are not registers (§1907, kits 668 and 673).** A write to one, by `lda` or by `x03.agu`, is seen by the
  very next bundle and by no later one; a 0x14 word's A<h[29:25]> write is not even seen by that one (§2200). Any other read gives `A<k-8> | A24`: A25 reads as `A17 | A24`, A31 as
  `A23 | A24`. So keep pointers in A1..A24, or write A25..A31 in the bundle just before the one that reads it. With A24 = 0
  they are copies of A17..A23; with a base in A24 whose low bits are clear, and offsets in A17..A23 that fit in those bits,
  they are base + offset. This is also why pins there looked lost after a call (§1202) and why `stx` through A31 went to
  X:0 (§649).

**Latches**, readable through slot muxes:

- **yd**: a 16-bit Y-read latch. Every Y read sets it, whichever slot takes the word (§571, §2173),
  and 0x18 class 000 can load it alone (§2170). Y stores don't (§550), but one in the same 0x17
  class-101 word as a read leaves 0. The timing within one bundle is unmeasured: don't read yd in
  the bundle that refreshes it.
- **e0**: a bus, not a register. For one bundle it reads what the bundle before sent to an e
  destination of 0, or that bundle's `#h[20:5]`, or 0 (§2171). Don't keep anything in it. A counter's source and an
  address unit's wrap length read 0 for e index 0, not this bus.
- **xd**: the last X read (§161).
- **xa**: the X-store address, used before its own bundle updates it (§90).
- **ax**: the dual-load X address (§58).
- **xi**: the X index (§116).
- **MAC**: the 48-bit accumulator, read out as hi = [47:24] and lo = [23:0] (§701). Older
  readings of [39:24] and [15:0] were 16-bit dumps (§203, §213).

**Index-0 conventions.** e index 0 as an address is the e0 bus above: "the previous word's [20:5]"
(§466), or Y:0 behind a word that sends 0 (§505).

**0x01's shared word D (§2123, kit 741).** w5[26:25] picks it for R, e and A: 0 the Y word (a fresh one with
w5[13:12] = 1, else the last one read), 1 the product, 2 the ALU's result, 3 `#h[20:5]`, where 0x00 has `#h[26:11]`.
`ldy` and `dld` both set the last Y word (§2122).

**Reset.** s, e, R, A, p and the latches persist across runs and across the driver's reset (§85,
§88, §90). Power-on values are unknown: initialise everything a program reads.

**Hidden state.** Some internal loop state survives a run and is not visible over MMIO (§26,
*inferred*).

## 4. Bundles

- **Length** comes from the head syllable's low 5 bits; only bits [4:1] are decoded (§39, §44):

  | low5 | syllables |
  |---|---|
  | 0x00-0x01 | 7 |
  | 0x02-0x04 | 6 |
  | 0x05-0x0D | 1 |
  | 0x0E-0x15 | 2 |
  | 0x16-0x17 | 3 |
  | 0x18-0x19 | 4 |
  | 0x1A-0x1F | **undefined**: jumps back to the previous head |

- **No alignment.** A bundle may start at any q and cross rows. Inserting a syllable shifts every
  later bundle (§46).
- **Class bits.** Each non-head syllable's [31:29] is its class. Many forms dispatch on the
  (head low5, syllable classes) tuple. Some class bits are aliases (§551), and some are fields of
  a register index (§555, §556). The reference lists each form's accepted classes.
- **Two slots, one register.** When two slots of one bundle write the same s, e or A register, it takes the OR of both
  values (§2118, kit 740: 59 rows over ten opcodes). R is assumed to do the same; predicates are open. The assembler does
  not warn, so give each slot its own destination unless the OR is what you want.

## 5. Pipeline and hazards

Reads precede writes within a bundle. Across bundles, results land late, and nothing interlocks:
a violated distance gives a lost or wrong value, never a trap.

| Hazard | Minimum distance |
|---|---|
| `ldi`, `lde`, `lda`, then a bundle reading that register | none: the next bundle sees it (§659; supersedes §157's 4 nops). Measured for ldy via a new e, an x19a43 read via a new A, and x17sty of a new s |
| alu, then ptst on its result, then a conditional jump | none; the branch goes the right way both ways (§662) |
| x02's A step (A<k> + 1), then a bundle using A<k> | none; steps chain back to back, and the x02's own X read uses the old A (§660) |
| x16ld's A write, then a load through it | 2 instructions (§122) |
| x16ld's own A write and its own X read through that A | none: the read uses the old A (§1303) |
| x02, then an x02 reading its result; a shift, then an alu reading it; a store, then two `ldi` | none (§666). The old §46, §91 and §188 windows were a sticky wedge left by earlier runs, not hazards |
| an e or R written by 0x17 class 000 or class 011, or an e or A by 0x16 class 111, then a load, a store or a step using it; a Y word stored, then loaded; an s loaded by 0x17 class 000, then stored | none: the next bundle sees it (kit 730 at dividers 0 and 1; kits 732 and 733, for the class 000 cases, at 0) |
| an A written by 0x18 class 011, or an e or R written by 0x17 class 111, then a load through it or a step of it | none: the next bundle sees it (kits 726, 727) |
| `x17.styr`'s R write, then a bundle reading that R | none: the next bundle sees it (§1168) |

**Delay slots.** Every jump and branch executes the next 2 bundles (§83, §94, §302), of any class
and length: ldi, lde/ldy, x17sty, a 6-word x02, a 4-word x18 and a 4-word x19a43 read all run
there, and the jump still lands right (§661). The target counts words from the jump, so long slot
bundles add to the offset; labels handle it. Fill slots with work, not nops.

**A jump in a delay slot (§1533, §1591, §1675).** It cancels nothing: both jumps are taken, each
after its own two slots, and each target counts from its own jump. With the second jump in the
first one's first slot, control reaches the first target, runs one bundle there (the second jump's
second slot), then goes to the second target. In its second slot, two bundles run there (Inferred
from the same rule). Measured with an x03 jump behind a jmp, both on p2 (§1675), and with br and
x16 jumps (§1591). A third jump issued while two are in flight is undefined.

**Side writes (§345, §349, §360, §429, §654, §658).** Several templates carry a second
destination field that writes even when the program never asked for it. Zero it unless the
write is meant:

| Form | Side write |
|---|---|
| 0x19 class 011 | A<h[29:25]> <- function w3[24:20] of A<w3[19:15]>, whatever the s mux |
| x18 class 011 | A<2*w1[3:0] + h[31]> <- the result |
| x03 (A-copy mode) | e<2*w4[2:0] + w3[31]> <- e<w3[26:23]> - 1 |
| x17sty, x17ld, x17agu2 | e<2*w1[2:0] + h[31]> <- AGU10[w1[10:7]](x = e<w1[18:15]>) |
| x02 multiply templates naming A1 | A1 <- A1 + 1 |
| x02.asrc An, x02.esrc | A1 <- An + 1, or A1 + 1 (§157, §795): read A1 before them |
| x01 | an R, two e and two A registers, from its address units (chapter 8, §1870) |
| x18 class 111 MAC templates | A14 <- A14 + 1 (§668; field unknown, not modelled) |
| x16 class-100 jump | e<2*S1[2:0] + h[31]> <- #h[20:5] (§1549) |
| x03 A copy | A<w2[21:17]> <- A<w3[4:0]> (fn w2[26:22] = 5) or + 1 (fn 0) (§670, §672) |

The assembler's templates clear these fields. Used on purpose, they are free post-increments and
decrements: a pointer step rides on a compute or store bundle instead of costing an x18.eagu.

## 6. Timing

- About **37.4 ns per bundle** (≈26.7 M bundles/s, §379), flat from 36.8 to 37.4 ns across a
  1-word alu, the 6-word x02 multiply, a Y load, an X store and alu/ldy interleaved. Lengths 2-5
  and 7, and a bundle reading X and storing together, are not timed.
- A taken jump costs 3 bundle times: the jump and its two delay slots, no extra stall (§379).
  The emulator's bundle count already includes them. A not-taken jump still runs its slots
  (§680); its cost is untimed, so count 3.
- One bundle stream: no second issue path is known. The one hardware assist found is the ALU's
  variable-length decode (chapter 11). The packet feed
  (§82) is filled from the host side and the engine waits on it: an I/O wait, not parallel work.
- The four program "lanes" are interleaved banks that let one fetch cover a whole bundle, not
  parallel execution units.
- The clock rate (~27 MHz at levels 0 and 1) is *inferred* from the bundle rate; the clock gate is
  undefined (§12).
- **The bundle rate follows the CPU perf level.** sm1's clock divides by d0 (domain 0) times d8
  (0x38501000 holds d8 - 1). Measured with the §379 loop on silicon (§965, `probes/bundle-rate`):

  | level | d0 | d8 | d0·d8 | ns per bundle |
  |---|---|---|---|---|
  | 0 | 1 | 4 | 4 | 37.0 |
  | 1 | 2 | 2 | 4 | 37.0 |
  | 2 | 6 | 2 | 12 | 109 (2.94x) |
  | 3 | 12 | 2 | 24 | 223-233 (6.0-6.3x) |

  Levels 0 and 1 run at the same rate, so the real-time decode budget holds only at those two.
  At level 2 it shrinks to a third, and at level 3 to a sixth: a program that keeps up at
  level 0 stutters at levels 2 and 3. At levels 2 and 3 the host polls for completion with a
  1-tick sleep, and that wake is late and erratic, so those rows read high by an unknown margin:
  level 2's slope rests on one good 1600-pass run, and level 3's on two pairs whose completion is
  known only from +0xA98 bit 2.
- **Fast state, for whole programs (§1160).** With 0x38501000 = 1 at level 0, full program
  builds run at 9.68-9.94 ns per bundle. A blind prediction of two builds, x17 bundle counts
  over 200 packets × 9.9 ns, landed within 0.5% of silicon (2.909 vs 2.91 ms, 2.827 vs 2.84 ms
  per packet). The rate came partly from those runs, and identical code moved 4.5% between two
  builds (9.27 vs 9.71 ns per bundle), so the working rule is **count × ~9.8 ns, ±3%**: rank
  builds by bundle count, and run any change predicted under 3% on silicon.
- **Stalls (§1215).** At playback's divider (9.26 ns a bundle), with code below q 0x4000, every
  kind timed costs exactly one bundle: a Y load then its use, back-to-back x18.mpy, stx, taken
  and not-taken jumps, and a range-decoder loop. Code fetched from X and Y's SRAM rows
  (q 0x4000 on, chapter 12) is slower: +0.06 bundle a bundle, +0.57 a Y load, +0.49 an X store.
  Calls and returns and dld are not timed yet.

`x17 play --profile N` (§10) gives the bundle counts to set against this rate.

**Time per bundle is not uniform in real code (§1117).** One long program, profiled two ways:
emulator bundle shares on a tone stream, and silicon time shares sampled from +0xC10 on
music streams. Its transform and window loops took about 28% of the bundles but about 7% of
the time. Its stream-read code (the bit-read macro, the refill and their padding) took about
15% of the bundles but about 26% of the time. Its load/store/pack macros came out about even
(30% and 31%). The streams differ, and spectral content moves the work between stages, so
only the gross mismatch is safe: tight arithmetic loops cost less than their count, and
stream-read code costs more. §1215 rules out Y-load use, multiply chains, stores and jumps in
low P; what does cost more is open. Rank hot spots on
silicon before trusting them (chapter 10, Measuring).

## 7. Arithmetic

### The ALU's 64 codes

One table covers the class-05 `alu` word and the ALU slots of the other units (§2179). It was measured whole on the `alu`
word: every code but the stream's three (0x20 to 0x22), under every m and `#`, with operands at their limits. The fields
are the code h[10:5], m h[25:23] and `#` h[22:19]; a and b are the two operands, 24 bits signed unless it says unsigned.

Three functions of m do the work. S(x, b) and L(x, b) take a, or `#` where the table says so, as x:

| m | S, the adder | L, the logic |
|---|---|---|
| 0 | x + b | x ^ b |
| 1 | b - x | ~(x ^ b) |
| 2 | b | x \| b |
| 3 | b + 1 | x & b |
| 4 | b - 1 | ~x |
| 5 | x - b | b's bits that repeat its sign; unsigned, its leading zeros |
| 6 | -b | x |
| 7 | \|b\| | b where x + b is negative or, unsigned, carries, else x |

M(x, b) is x, or b where S(x, b) is negative or, unsigned, carries: the lesser at m 1, the greater at m 5.

| Code | Result |
|---|---|
| 0x00, 0x02 | S << `#`; 0x01 saturates |
| 0x03 | S >> `#`; 0x04 rounds and saturates; 0x05 shifts the unsigned sum's 25 bits, carry or borrow on top |
| 0x06 | S(`#[2:0]`, b) >> a, or << a with `#[3]`; 0x07 rounds and saturates; 0x08 is 0x05's unsigned sum |
| 0x09 | S(`#`, b); 0x0A saturates |
| 0x0B, 0x0D, 0x0E | S; 0x0C and 0x0F saturate |
| 0x10, 0x11 | S while the slot adds, else x - b (m 0), and under another m b complemented the same way |
| 0x12, 0x13 | the same with x complemented: b - x at m 0; m 3 gives b - 1 |
| 0x14, 0x15 | the same with both: -x - b - 2 at m 0. The even code of each pair saturates |
| 0x16, 0x17 | L << `#`, signed and unsigned |
| 0x18, 0x19 | L >> `#`, arithmetic and logical |
| 0x1A, 0x1B | L(`#[2:0]`, b) >> a, or << a with `#[3]`, arithmetic and logical |
| 0x1C | L(`#`, b) |
| 0x1D, 0x1F | L; 0x1E unsigned |
| 0x23 | S while the slot adds, else a; 0x24 saturates |
| 0x25 | b while the slot adds, else L; at m 7 b where b is negative, else a |
| 0x26, 0x2A | M; 0x27 and 0x2B unsigned |
| 0x28 | M(`#`, b); 0x29 unsigned |
| 0x2C | M << `#`, saturated; 0x2D M >> `#`, rounded |
| 0x2E | M(`#[2:0]`, b) >> a, or << a with `#[3]`; 0x2F unsigned |
| 0x30, 0x32 | b << `#` while m's function of the two predicates is false, else b; 0x31 saturates |
| 0x33 to 0x35 | the same to the right: arithmetic, rounded, logical |
| 0x36 | b by a: m 0 b, 1 << a, 2 >> a, 3 << a while the slot adds, else b, 4 >> a while it does, else b, 5 >> a while it does, else << a, 6 turned left, 7 turned right |
| 0x37, 0x38 | the same, rounded and saturated, and logical |
| 0x39 | b >> a while the slot adds, else b << a; arithmetic at an odd m |
| 0x3A | b << `#` below m 4, else b >> `#`, arithmetic at an odd m |
| 0x3B | m 4: a's low 16 bits under b's low byte, whose top bit is also 1 where b[14:8] is not 0; m 5: a's low 16 bits; else 0 |
| 0x3C | S saturated; `#` 2 gives a, `#` 12 wraps |
| 0x3D | S; `#[1:0]` 2 saturates the unsigned sum, 3 the signed one |
| 0x3E | b shifted by a, or from m 4 on by `#[2:0]`; left with `#[3]`; m[0] is b's sign, m[1] rounds and saturates |
| 0x3F | `#` below 4 as 0x3D; else S by a: right with `#[3]`, else left; `#[0]` is the sign, `#[1]` rounds and saturates |

- **"While the slot adds"** is `#`'s function of the unit's two predicates being false (§1966). The `alu` word has no
  predicate field and reads both as 1: it adds under `#` 2, 5, 6, 7 and 9, and its 0x30 to 0x35 shift at m 2, 5, 6 and 7
  (§2180).
- **The second predicate alone (§2182).** Clear, it swaps 0x3A's two ways, makes 0x3C under `#` 2 give S and not a, and adds 1
  to 0x3F's sum, but at m 2 and 6.
- **A shift by a** is signed, and a negative a turns it round. In 0x39 and 0x3F a is unsigned: from 25 on only the sign is left.
- **Turning** (0x36 to 0x38 at m 6 and 7) leaves b alone for an a of 0 or past 23 either way. 0x36 and 0x37 read a negative b's
  low bit as 1 when they turn it.
- What does not saturate wraps to 24 bits, so a saturating add costs nothing extra.

### Around the ALU

- **x0e is an `alu` plus an `ldi` in 2 syllables (§221, §1241).** Its ALU half equals the
  one-syllable `alu` for every code at m = 0 (63 codes, 24-bit operands), and the head register
  takes head[20:5] sign-extended (mux 1: 0xFFFF gives 0xFFFFFF, §1255), after the operands are
  read: an operand that is the head register, as A or B, reads its old value (§1255). With S[18] = 0
  and h[31] = 0 it also arms the halt deadline (§1983). Keep S[18] = 1: with S[19:18] = 00 and a set predicate named a word
  with immediate 0 ran again and again (§2186).

- **Absolute value (§1227, §1231).** x18 class 011 under op 7 with b = s0, by code: |a| for
  0x06, 0x08, 0x09, 0x0B, 0x0D, 0x0E, 0x3D, 0x3F (n ignored); |a| saturated (0x800000 gives
  0x7FFFFF) for 0x07, 0x0A, 0x0C, 0x0F, 0x3C; |a| << n for 0x00 / 0x02, saturated 0x01; |a| >> n
  for 0x03, saturated |a| >> n rounded 0x04; min(a, 0) for 0x1D, 0x1F, 0x27, 0x2B; #n for 0x28;
  a >> n for 0x33 / 0x3A, rounded 0x34, logical 0x35; 0 for 0x17, 0x19, 0x1E, 0x20-0x22, 0x26,
  0x2A, 0x2C, 0x2D, 0x3B; a for 0x36-0x39. R<w3[10:7]> takes the low 16 bits. 
- **Right shifts of a sum (§1968).** Codes 3, 4 and 5 shift the whole a + b, past 24 bits too: a halved sum cannot
  overflow.
- **Multiply (Q23):** rounds half up. Only -1 x -1 saturates, to 0x7FFFFF (§386, §402; x16.mul
  #1 and #5 too, §1210); x02's
  low product saturates with it, to 0xFFFFFF, not 0 (§1183). Its
  >>23 form is floor(x + 1/2) on both signs; its >>24 form (the MAC high part) is a true floor
  (§657).
- **0x01's multiply (§1875).** 24-bit operands, and a result saturated to 24 bits. Mode w1[13:11] gives the product P (4),
  X + P (5), P - X (6) or X - P (7); 0 gives 0. P is the product >> 23, rounded half up with w1[15]; w1[17] = 1 shifts 24
  instead and never rounds. X is s<w2[13:10]> with w1[14] = 1, else xd << 8 whatever that field holds. 72 rows match;
  modes 5 to 7 on s<w2[13:10]> past 16 bits are inferred.
- **0x02's load slot (§1881, §2194)**, s<w4[6:3]> by w4[13:11]: 0 the third slot's flag negated, 1 and 2 the word of w5[29:28],
  signed or not, 3 the load word << 8 (a 16-bit fraction as a 24-bit one), 4 << 7, 5 as it is, 6 a 0, 7 the third slot's other
  half (chapter 7). The load word is X with w5[14], else Y. A port that reads nothing gives the last word it read.
- **0x17's head ALU** is the whole one-syllable `alu` word, m h[25:23] and # h[22:19] included (§1867).
- **max and min (§1443, §1878).** The class-05 ALU's code 0x2A is the signed min with m = 1 and the signed max with m = 5.
- **Low products.** Every low-product slot measured (x02's second destination, x03's, x18's)
  holds 2P mod 2^24 (w1[17] = 0 on x02/x03) or P mod 2^24: signed 24-bit, not masked to 16
  (§655, §657, §663). Mask with x18.and when 16 bits are
  wanted. An X read into s0 is dropped (§652).
- **MAC:** 48-bit accumulator, saturating on overflow (§701).
- **Shifter (op 23):** left shifts saturate; right shifts round half up. Counts of 24 or more
  saturate or shift everything out (§366, §515). `asrrs` rounds (§66).
- **Adder code 4:** a right shift with rounding (§211, §549).
- **|b|** exists (§238). **norm(b)** returns the redundant sign bits at 24-bit width (§502).
- **Other multiplies, one bundle each.** Operands are 24-bit signed unless noted.
  - `x16.mul`: s <- (a b) >> 23, truncated (§118). `x16.mul2`: (a b [+ 2^22]) >> 23 [>> 1]
    by its round and half bits, and writes 0 when head[28] = 0 (§121); S2[3:2] = 11 adds an X
    store in the same bundle (§209). Two more s, S1[21:18] and S1[12:9], take a 0 (§2189). `x16.agumul` runs the multiply beside an AGU slot (§212).
  - `mul13`: s <- round(a b / 2^23) (§128, §697), plus a head ALU slot and, with
    S[16:15] = 11, the `x13.st` X store, all reading before any write (§535): a Q23 product, an
    ALU op and a store for the cost of one bundle.
  - `x19.mac`: a multiply whose s slot takes the product's high part and whose low part can go
    to an e or R (§145, §386), with no saturation through |xy| = 2^41, the measured range. A
    head ALU op, an A step and an X store share the bundle (§312, §384, §385). By w1[17]:
    - 0: low = (2xy)[15:0], the doubled product; high at 24 bits by w1[15]: 1 (the pmul form)
      rounds half up, round(xy / 2^23) (1.5 -> 2, -1.5 -> -1); 0 truncates, floor(xy / 2^23)
      (0x7FFF^2 -> 0x7F, -1 x 0x7FFF -> -1) (§312, §386);
    - 1: high = floor(xy / 2^24), low = low16(xy), undoubled (§145, §312);
    - undefined (§312): w1[16] = 1 gives d + x instead, and w1[12:11] add a high-byte term that
      depends on state. The emulator refuses both.
    The head ALU runs for w1 classes 010, 011 and 101; w1[31:29] is also the X store source's
    low bits, s<{w2[0], w1[31:29]}> (§384, §807).
    The low part goes to e<w1[6:3]> only with w2[24] = 1: with 0 that e is left alone, not
    cleared (§1561). With w2[28] = 1, R<w3[10:7]> takes e<w3[28:25]> + R<w3[14:11]> (16 bits)
    in place of the low part, so a mac can also step a pointer (§1561).
- **Third-slot ops on x02 (§627, §628).** Besides the adder codes, the third slot runs code 6
  (asr b by a, no rounding, no saturation), code 7 (asrrs: rounds right, saturates left), codes
  22/31 (a logic table: xor, xnor, or, and, not a, the count of b's bits that repeat its sign for code 1F (§2051), a, a; code 22 then shifts left by w5[5:2]) and
  codes 32/34 (clear). w5[5] negates the shift count. Code 0x10 is a - b, as the alu's
  (§1165, m = 0 and #0). The third slot and the low product (plo) on one register both land,
  ORed (§1165); the assembler refuses that pairing. Against the w2 product, the third slot's
  value stays (§184). Every other code is the 0x05 word's (§2025). The slot runs add, sub and and the same way inside x02.vs, x02.ainc,
  x02.agu and x02.aa, beside each form's own store or step (§1167).
- **x02's multiply into e, with a flag (§1566, §1569).** x02's w1 and w2 carry x19.mac's
  multiply fields. With op w1[13:11] = 4 and w1[17] = 1, e<w1[6:3]> <- low16(s<w2[8:5]> x
  s<w2[4:1]>), undoubled, and p<w2[16:13]> <- (that low part != 0), in place of the mode-1
  row's plain p <- 1. A product used as an address or a count can therefore branch on zero in
  the same bundle.
- **An x02's multiply reads s before its own X read writes it (§1167).** A bundle loading s3
  while multiplying s3 multiplies the old s3, as the third slot does. The assembler refuses
  such a line when a product is kept.
- **Product accumulate (§603-§605, §600, §601).** x03's high product adds 2ab to the 48-bit
  accumulator built from two s registers and takes [47:24], rounding half up on request. x18's
  class-110 multiply gives (2ab)>>24 doubled or integer, signed or unsigned. x18's MAC can add
  2^23 for round-to-nearest. 0x16's S2 class 110 has the same accumulator, X = s<{S2[0], S1[31:29]}> : s<S1[27:24]> and
  P = 2ab: S2[15:14] = 0 gives P, 1 X + P, 2 P - X, 3 X - P, its high part rounded with S2[18] (§2043).
- **x16alu post-op (§563, §564).** On the 3-syllable x16alu form with S2 class 111,
  head[30:25] selects a post-operation and S2[7:4] a shift count n. The operation is a shift
  (left, arithmetic right, or rounded right) of the native ALU result, of a logic result, of a or
  of b, or else one of a few fixed functions. Operands are 24-bit signed, and the shift sees the
  exact sum: (0x5505 + 0x4404) asr 4 = 0x0990, not a wrapped value. The full table is in the
  reference. Cells outside the six measured (op, S1[15]) rows are undefined.

Other rounding modes: unknown.

## 8. Address generation

**Units.** AGU10, AGU10B, AGU10Q, AGU3 and AGUA are 16-entry tables. AGU10Q adds a third input
q = e<k>: q, q+1, and in entries 12 to 15 y, -y, y+1, y-1 brought towards 0..q once: q is
added below 0 and taken off from q on, signed (§636, §2070). AGU10B is AGU10Q with q = 0. They hold only add, subtract, ±1,
negate and immediate, plus one AGUA entry, (x-1)//2+i (§109, §120, §144, §149). agu_xr is the
one-A, one-R adder that x02, x03, x16alu and x19agu share (§338, §403). Post-modify slots exist
(§100, §157). The two-syllable words' units are in a table below (§2200).

**x03.agu's second A write (§1225).** A<w3[14:10]> <- T[fn](x = A<w3[4:0]>, r = R<w5[25:22]>)
+ i over 16 bits, all 32 fns w2[26:22] measured (with w3[18:15] = 0): fns 0-15 are agu_xr's
period-6 table (x+1, x-1, x+r, x-r, -x, x); 16 is x >> 1 (a halving step), 17 x, 18 r+1, 19 r-1,
20 -r, 22 r, 23 / 24 x-r, 25 0; 21 and 26-31 give x - i, the immediate subtracted.

**x02.aa's second write (§1232).** A<w3[14:10]> <- sum + A<w3[9:5]> holds for fns 16-31
too, except fn 16, (x >> 1) + y, and fn 21, x alone.

**pcond (§1230).** With R dest 0, fns 0-21 set p to agu_xr(fn, A, R) > 0 (signed 16 bits);
fn 16 sets it when A is even, the bit x >> 1 drops. Fns 22-31 test R alone or R against A.

**Wrap-once modulo (§566-§568).** agu_xr's result can wrap once by a modulus register:
`M = R<k>`, with k taken from a 4-bit field in the bundle (k = 0 means no wrap).

    sum <  0 (16-bit signed)  ->  sum + M
    sum >= M                  ->  sum - M
    otherwise                 ->  sum

Measured on x02's A-slot sum and its R slot, and on x16alu's R slot. This is circular-buffer
addressing for buffers of length M, provided each step moves by less than M. x02's second A
write wraps the sum, then adds A unwrapped (§626).

On x02 the wrap also needs the right function (§963): only fn 6..11 wrap. fn 0..5 and 12..15
never do, whatever k says. fn 6..11 repeat fn 0..5's operations (x+1, x-1, x+r, x-r, -x, x), so
fn 8 is x+r with the wrap and fn 2 is x+r without it. The same rule holds in the mode-5 bundle
(x02.vc, §962, §964) and on x16alu's R slot (§964). On x02, fn 16..31 (§1219) are
x for 16, 17 and 21, r + 1 for 18, r - 1 for 19, -r for 20, r for 22..27 and x - r for 28..31,
none wrapping: the same table agu_xr has elsewhere. The assembler refuses a `#k` on an x02 form
whose fn never wraps.

**Bit-reversed addressing (§1758, §1892).** With fn 12 or 17, x02's second A write, A<w3[14:10]>, is A<w3[9:5]> plus the
sum with its low n bits reversed, n = R<w3[18:15]>. The first write keeps the plain sum, so one bundle steps a counter and
forms the reversed address from it. Fns 13 to 15 are inferred to do the same. In 0x14, 0x17
class 110 and 0x18 class 010 the second write reverses with fn 21 too, the plain A (§2003, inferred). n seems to be the register's low 4 bits: 0x40 reversed nothing (§963).

**x10 class-101 AGU10 (§1559).** y is R<h[28:25]>. Fn 6 with S[20] = 0 is a post-modify:
e<S[28:25]> += y and R<S[24:21]> <- #h[20:5], one bundle stepping a pointer and reloading its
stride. With S[20] = 1 the sum lands in R<S[24:21]> as the other fns do. Fn 0 with no x and no
R dest is a countdown: e<S[8:5]> <- e - 1 and p<S[12:9]> <- (new e > 0, signed 16), the
counter that feeds the counted back-jump (chapter 9).

**x16's e to R step (§1553).** S1[27:24] picks the step from e into R: 0 copies, 3 is -1, 8
is +1; S1[28] = 1 writes the result back into the e as well. Three words measured.

**x12's and x13's A step (§1554, §1560, §1850).** A<{S[3:0], h[31]}> <- fn h[25:21] of A<h[30:26]> and
R<h[16:13]> (R<S[16:13]> in x13): 0 is x + 1, 1 is x - 1, 2 is x + y, 4 is -x, 5 is x, 22 is y. A
class-101 x12 also counts: with S[20] = 1, e<S[24:21]> <- e<S[14:11]> - 1 and p<S[28:25]> <- (that > 0,
signed); with S[20] = 0 the head's own e value takes the count's place. With S[9] = 1 the p is the compare of A<h[30:26]>
with R<h[16:13]> under fn h[25:21] instead, and a class-001 x12 sets the same p with S[19] = 0 (§2081). 0x01's second
A sum takes all three inputs, x + R<h[30:27]> + i under fn 2 (§2082).

**x02's immediate (§1345, §1851).** With w5[31:30] = 3, #h[26:11] goes to R<w3[22:19]> (w5[27:26] = 0),
e<w1[6:3]> (w5[17] = 1) and A<w2[21:17]> (w5[18] = 1), each picked on its own.

**x16's S2 class 010 (§568, §1038, §1852, §1876).** The sum is fn S2[10:6] of A<S1[29:25]> and R<{S2[1:0], S1[31:30]}>.

| dest | value |
|---|---|
| A<{S1[2:0], h[31]}> | the sum, unless S1[3] = 1 (wrapped too with S1[24] = 1: inferred) |
| R<S2[16:13]> | the sum with S1[24] = 1, else #h[20:5] |
| e<S1[23:20]> | #h[20:5] |
| p<S2[20:17]> | the sum tested with the condition of the same number as the fn |

**The address units of 0x00, 0x01, 0x03, 0x04 and 0x19 class 000 (§1855, §1856, §1860, §1863, §1870).** These words
carry the same units, which run in every one of them and read everything before any write:

- *ten*: a function of an e register x, an R register y and, where the word has one, a constant i. With the count bit set it is
  AGU10 (8 is i, 10 y + i, 11 y - i); clear, it is the table with q: x, y, q, -x, -y, q + 1, x + y, x - y, 0, 0, y, y, y - q,
  q - y, y - q + 1, y - q - 1.
- *three*: agu_xr's function of an A register x and y: 0 x + 1, 1 x - 1, 2 x + y, 3 x - y, 4 -x, 5 x, 22 y. Fns 6 to 11 repeat
  the first six and wrap once by the wrap register. On 0x00 fns 23 to 31 have two tables (§2211): with w5[0] clear 23 to 27 give y
  and 28 to 31 x - y; set, 23 and 24 give x - y, 25 gives 0 and 26 to 31 x. On 0x02 w5[21] picks between the same two. The bit also
  acts on the second A write, three plus another A register: set, only fns 21 and 25 to 31 add that register (§2216).
- *count*: q - 1 with the count bit set, else ten.
- *D*: a word the slots share. 0 is the Y word at x of ten, fresh with the Y bit and else the last one read; 1 the multiply's low
  half; 2 the ALU slot; 3, on 0x00 only, #h[26:11]. On 0x01 the Y read is always fresh, and 2 is the ALU slot ORed with it.

| | 0x00 | 0x01 | 0x03 | 0x04 | 0x19 class 000 |
|---|---|---|---|---|---|
| fn of ten | w1[10:7] | w1[10:7] | w1[10:7] | w1[10:7] | w1[27:24] |
| x of ten | e<w4[8:5]> | e<w4[8:5]> | e<w3[30:27]> | e<w3[30:27]> | e<w3[28:25]> |
| q | e<w4[4:1]> | e<w4[4:1]> | e<w3[26:23]> | e<w3[26:23]> | e<w2[7:4]> |
| y, of both | R<w4[27:24]> | R<h[30:27]> | R<w5[25:22]> | R<h[30:27]> | R<w3[14:11]> |
| i of ten | #h[26:11] | #h[26:11] | none | #h[26:11] | none |
| count bit | w5[3] | w5[11] | w5[20] | w5[24] | w2[25] |
| fn of three | w2[31:27] | w2[31:27] | w2[26:22] | w2[26:22] | w3[24:20] |
| x of three | A<w3[9:5]> | A<w3[9:5]> | A<w3[4:0]> | A<w3[4:0]> | A<w3[19:15]> |
| wrap register | R<w3[28:25]> | none | R<w3[18:15]> | R<w3[18:15]> | none |
| D | w5[26:25] | w5[26:25] | w5[31:30] | w5[31:30] | none |
| Y bit | w5[4] | none | w5[21] | w5[25] | w2[26] |
| ten goes to | e<w1[6:3]> | e<{w1[2:0], h[31]}> | e<w1[6:3]> | e<{w1[2:0], h[31]}> | e<w1[23:20]> |
| D there instead, with | w4[20] | w5[4] | w5[4] | w5[17] | w2[24]: #h[20:5] |
| count goes to | e<w4[12:9]> | e<w4[12:9]> | e<{w4[2:0], w3[31]}> | e<{w4[2:0], w3[31]}> | e<w2[11:8]> |
| three goes to | A<w3[24:20]> | A<w3[24:20]> | A<w2[21:17]> | A<w2[21:17]> | A<{w1[3:0], h[31]}> |
| D there instead, with | w4[21] | w5[5] | w5[5] | w5[18] | w3[2]: #h[20:5] |
| three + this A | A<w3[14:10]> | A<w3[14:10]> | A<w3[9:5]> | A<w3[9:5]> | none |
| goes to | A<w3[19:15]> | A<w3[19:15]> | A<w3[14:10]> | A<w3[14:10]> | none |
| an R register | R<{w4[0], w3[31:29]}> | R<{w4[0], w3[31:29]}> | R<w3[22:19]> | R<w3[22:19]> | R<w3[10:7]> |
| takes, by | w5[22:21] | w5[22:21] | w5[27:26] | w5[27:26] | w2[31]: 0 ten, 1 three |
| a p | p<w2[17:14]> | p<w2[17:14]> | p<w2[16:13]> | p<w2[16:13]> | p<w2[30:27]> |
| takes, by | w5[31:30]; w6[0] for the sum's fit (§2154) | w5[31:30] | w4[16:14]: 4 set, 5 and 6 as 1 and 2, 7 clear (§2151) | w4[15:14] | w3[0]: 0 count > 0, 1 the compare |

The R takes 0 D, 1 ten, 2 three, 3 ten OR three (§2158). The p takes 0 the ALU slot's flag, 1 count > 0 (signed), 2 D is
even (open on 0x01), 3 the compare.

- **The compare** looks at the inputs of three. Fns 0 to 21 are three > 0, but 16, x is even. 22 is y > 0, 25 to 27 y <, !=, == 0 and
  28 to 31 y <, >=, !=, == x, all signed; 23 and 24 are x > y and x <= y, unsigned (y >= 0 and y <= 0 when x is A0). With a
  constant, 21 is x - i > 0, 25 i > 0 and 26 to 31 x >=, <, >, <=, !=, == i. 0x0C has the same compare.
- **The second A write of 0x00 and 0x03** takes x >> 1 for three in fn 16, and in fn 21 three alone.
- **The constant of 0x01 and 0x03** is i = #{w5[0], w4[31:17]}. On 0x01 three always has it: fns 21 and 26 to 31 are x - i, 4 is
  i - x and 25 is i. On 0x03 only w5[8] brings it in: fns 21 and 26 to 31 are then x - i, 25 is 0. With w5[8] the second A
  write adds i, not an A, but in the fns that already took it.
- **s slots of 0x03 and 0x04.** s<w4[6:3]> is by w4[13:11]: 1 (signed) or 2 the word of w5[29:28], which is 1 three, 2 ten, 3 the Y
  word. 3 is a word << 8 and 4 the same << 7: the Y word on 0x03, D on 0x04. 5 is the X word with w5[1] on 0x03, else the Y word,
  and on 0x04 with w5[14], else the last X word read. That word is whatever the X unit last read, taken by a slot or not,
  and it outlives the run: a multiply that adds X without a read of its own sees the previous program's (§2153). 0x00's modes 3 to 7 are 48-bit sums that saturate; with w6[0] the p says whether the result fitted (§2154, §2156). On 0x04 the ALU slot goes to s<{w5[1:0], w4[31:30]}>. Both multiplies add a pair
  whose low half is s<w5[12:9]> (§1928).
- **s slots of 0x01.** s<w6[19:16]> takes X:[A<w2[22:18]>] with w5[6], and s<w6[15:12]> the Y word << 8 with w6[3:1] = 3.
- **The word 0x19 reads** is X:[A<w2[21:17]>] with w3[1] (loaded with w2[23:22] = 1), else Y:[e<w3[28:25]>] (loaded with w2[26] = 1,
  w2[16] = 0); without its load it is the last one read. It goes to s<w2[15:12]>. s<h[24:21]> is by w1[14:12]: 0 and 7 zero,
  1 (signed) or 2 ten, 3 the word << 8, 4 << 7, 5 as it is. s<w1[11:8]> takes the ALU slot, code h[30:25], m w1[17:15], of
  s<w1[7:4]> and s<w3[6:3]>. Stores: X:[A<w2[21:17]>] <- s<w1[31:28]> with w2[23:22] = 3, and Y:[e<w3[28:25]>] <- s<w2[3:0]>
  with w2[26] = w2[16] = 1.

**The two-syllable words (§2200).** They have the same *ten* and *count*, with the word's own count bit. Where no field names q it is
0, so functions 2 and 5 give 0 and 1 while the bit is clear: set it for x + 1 and y - 1. An immediate also adds to the count
under functions 12 to 15, but not to 15's with the bit set.

| Word | fn | x | y | q | Count bit | ten goes to |
|---|---|---|---|---|---|---|
| 0x0F class 001 | S[4:1] | e<S[20:17]> | R<h[28:25]> | e<S[8:5]> | S[9] | s<h[24:21]> |
| 0x0F class 101 | S[10:7] | e<S[18:15]> | 0 | none | S[19] | e<S[6:3]>, unless S[21] puts #h[20:5] there |
| 0x10 class 010 | h[20:17] | e<h[8:5]> | R<h[16:13]>, i = {S[11:0], h[31:28]} | none | S[20] | e<h[12:9]> with h[27] clear, R<S[28:25]> with h[26]; the count to e<S[24:21]> |
| 0x10 class 101 | S[4:1] | e<S[28:25]> | R<h[28:25]> | e<S[8:5]> | S[17] | e<{S[0], h[31:29]}>, R<S[24:21]> with S[20]; the count to e<S[16:13]> |
| 0x11 class 001 | S[20:17] | e<S[24:21]> | R<S[16:13]> | none | S[8] | e<S[12:9]>, R<S[28:25]> |
| 0x12 class 001 | h[20:17] | e<h[8:5]> | R<h[16:13]> | none | S[20] | e<h[12:9]>, R<S[24:21]>, s<{S[2:0], h[31]}> signed |
| 0x12 class 101 | h[20:17] | e<h[8:5]> | R<h[16:13]> | e<S[14:11]> | S[20] | e<h[12:9]>; the count to e<S[24:21]> |
| 0x13 class 001 | S[20:17] | e<S[24:21]> | R<S[16:13]> | none | S[8] | R<S[28:25]> |
| 0x14 class 000 | S[20:17] | e<S[24:21]> | 0 | none | S[9] | s<h[24:21]> |
| 0x14 class 100 | S[20:17] | e<S[24:21]> | R<S[16:13]> | none | S[8] | e<S[12:9]>, R<S[3:0]>, s<h[24:21]> |
| 0x14 class 110 | h[20:17] | e<h[8:5]> | R<h[16:13]> | none | S[17] | e<h[12:9]>, s<{S[2:0], h[31]}> |

- **The word beside them** is the one the port reads, or with the port off the last one of that bank. 0x10 class 010 gives it to
  A<h[25:21]>, to the e with h[27] and to the R with h[26] clear. 0x10 class 011 gives e<S[6:3]>, R<S[14:11]> and A<h[29:25]> one
  word: #h[20:5] with S[15], else the Y word.
- **0x10 class 110** is an ALU slot: code h[10:5], m S[13:11], n 0, on a 0 and b s<S[21:18]>, into e<S[6:3]>. Its s<S[10:7]> takes
  the load mux. Keep S[14] set: with it clear the engine never finishes.
- **0x15 class 001** has an ALU slot without operands: only its flag comes out. Code h[30:25] and # S[10:7] work on two zeros, a =
  p<S[14:11]> and b = p<S[6:3]>. p<S[28:25]> takes the flag, s<h[24:21]> its opposite. Code 0x0E makes it a `plog`.
- **The s of 0x14** takes, by S[28:27], 0, the value signed, the value bare, or the last word << 8: a Y word, but on class 100 an
  X word.

**0x14 with a class-110 second (§1859).** Two syllables, S[25] = 1, both address units and up to four writes, all
reads first. *ten* is fn h[20:17] of e<h[8:5]> and R<h[16:13]> (AGU10 with S[18:17] = 1); *three* is fn h[25:21] of
A<h[30:26]> and R<h[16:13]>.

| dest | value |
|---|---|
| e<h[12:9]> | ten, or the Y word with S[18]: Y:[e<h[8:5]>] with S[24:23] = 2, else the last one |
| s<{S[2:0], h[31]}> | S[28:27]: 0 zero, 1 ten signed, 2 ten, 3 that Y word << 8 |
| A<S[7:3]> | three + A<S[12:8]> |
| R<S[16:13]> | three |

**Shifted loads.** x16agu's s mux 3 loads the whole Y word << 8 (§638, kit 670), and so does 0x19's (§1863). x16 b16's Y load places the word by S1[13:12]: 00 gives 0, 01 sign-extends,
10 zero-extends (§800), 11 shifts it left 8.

**Immediates into A.** ldi2 and ytst heads also load their immediate into an A register (§634,
§635); A0 is never written there (*inferred*). On ytst and xst heads that takes S1[10]; without
it the A gets the Y word S1[16] reads, or 0 (§2177).

**Widths.** Y addresses are 16 bits; e and R wrap at 16 (§5, §88). A's width beyond 16 bits is
unknown.

## 9. Program control

### Stopping

- **Halt:** the 3-syllable `[x17, mv, stop]`; stop has [31:29] = 101 and bit 1 set (§31, §47,
  §97). Exactly two bundles after the stop still execute, as after a jump; the third does not
  (§72, §1233). Whatever sits there runs: a zero head over uninitialised 0xB5B5B5B5 syllables
  is a 7-syllable x00 that stores and writes registers (§1233, §1234), so end a program's
  image with zero rows covering both shadow bundles. In normal flow that word writes
  s5 <- s13 + round(2 s5 s11 / 2^24), s11 <- -s13 << 6 (e6 its low half), e10, R13 and
  A11 <- R5, and stores s13 to Y:[e13] (§1237). Both s results are ORed with yd's 16 bits, e6
  is not (§1240). A stop that carries its S2[1] store (`x17.stopx`) also sets the store's e to
  head[20:5] for its shadow bundles: with head[20:5] = 0xFDFF a shadow `st1` through that e
  lands at Y:0xFDFF (§1262). A halt leaves no state of its own: yd reads 0 from reset and holds the last
  Y read (ldy sets it), and registers carry into the next arm (§1235, §1240).
- **Halt deadline.** Certain bundles **arm** the engine. After one, the halt must come within 7 nops (8 after a bare
  continuing x17) (§98, §484). Miss it and about 20 more bundles run, then the engine parks (+0xA98 = 0x04C00002): completion
  never rises, and the next run wedges until a reset. Whether the deadline counts words or cycles is undefined. These arm it:
  - **A bundle whose "what next" bits read 10** (§2125). 01 there runs on, which is what the assembler writes, and so does 11. 00
    makes the bundle a jump on 0x18 class 000 and 0x19 classes 001 and 110. On 0x18 classes 001, 010, 100 and 111 and 0x19
    class 000 the bundle repeats for ever, on class 100 only while p<w1[6:3]> is set (§2130, §2150):

    | Opcode | Class | Bits |
    |---|---|---|
    | 0x0E (h[31] = 0), 0x10 classes 010, 011, 101 | | S[19:18] |
    | 0x11, 0x12, 0x13, 0x15 | S[31] alone | S[30:29] |
    | 0x14 | any | S[26:25] |
    | 0x18 | 000 / 001 / 010, 100, 111 | w2[18:17] / w1[27:26] / w1[19:18] |
    | 0x19 | 000, 001 / 010 / 011 / 100 / 110 | w1[19:18] / w1[27:26] / w1[28:27] / w1[15:14] / w2[30:29] |

    So on 0x11, 0x13 and 0x15 a class 010 word is the class 001 word, armed, and 110 is 101, armed.
  - **A jump** in mode 8, or in 12 to 15 as the table below says (§2111, §2126).
  - A continuing x17 (of the 0x17 words of S2 class 000 only `x17.cont`, §2098), x02 with w2[31:27] = 8 (§2149), and 0x16 class 111 with
    S1[18] = 0, whose ALU op is S1[17:15] all the same (§1902).
- **A backward jump that arms the deadline misses (§2214).** With modes 9 to 15, a jump taken to a target older than the 24
  syllables before the fetch limit, 27 past the jump's word, lands 24 syllables after that target. So a loop's jump
  must not be the word that arms.
- **Loops lift the deadline (§1900, kit 659).** So does a plain jmp with a mode over 15 (§2113; 17 measured). 0x03's modes 16, 19 and 22 do, 2 and 3 do not (§2071). So does a not taken 0x08 br 15 or 23 syllables ahead; 1 ahead does not (§2178). A 0x01 word with control 0x16 (w3[4:0]) after an arming word cancels
  its deadline, taken or not, when it ends within 27 syllables of the arming word's start; at 28 the engine parks.
  0x10's bcc in its place does not. The branches keep their two delay slots, and the loop runs its count as unarmed.
- **Yield.** A halt inside an armed deadline is a yield, not an end (§1196), whichever word armed it. The next per-packet arm
  (+0x98C) then ignores +0x988's entry and resumes at the syllable after that halt; after a plain halt it starts at the
  entry. An engine reset clears a yield. So a program that must restart at its entry each packet ends with a plain halt, and
  one that yields continues where it stopped. The deadline goes on counting there (§2137): halt in time or lift it, or the
  run stores a little and never completes.
  - A pass-1 arm (+0x984) after a yield is undefined: in most layouts it stores nothing and never completes. x17 refuses it
    (ArmAfterYield).
  - After a rop with h[31:30] = 00 the later stores land nowhere in Y:0x600..0x7FF: dropped or elsewhere (OPEN). With h[30] = 1
    they land.
- **A store that jumps to itself (§1965).** 0x17 with S2 class 011 and S1[27] = 0 is a jump (below). With offset 0 it runs
  again with its two slots while p<S1[6:3]> is set, so a count in a slot makes it a fill loop: 0x10's `00000010 a0062220`
  counts e1 into p1 (§1259). When nothing clears the p the engine stays there: no completion, and neither a queued packet nor
  a +0x98C arm releases it, only a reset (§1254). x17's host reports that as `spin_at`. The store templates set S1[27], so a
  plain store never jumps.
- **Halt after halt.** The two bundles after a halt still run. A second halt or a 0x00 END (control 6 or 7) in either
  of them stops the engine for good: completion never rises, and the engine sits at q0 or q1 until a reset (§1196,
  §2108, §2109). In the third bundle both are harmless. Jumps, calls, returns and 0x00's controls 1, 3, 8, 0xD and
  0xF there complete, and no jump is taken. So do an x17.alu and a lone 0x17 syllable. The second halt is usually an older program's, left in P: clear P past
  the program's end, at least the 20-syllable fetch window. x17 images end each pass with four zero
  rows (16 syllables). A zero word is 7 long, so the two bundles after a last halt take 14: with only 8 zeros the second one ran
  into an older program's words, and a decoder that had played its packet never raised completion. A loader that leaves P
  as it was needs those zeros in the image; x17's probe generators zero six rows past their code.
  x17 models the hang as a stop with no completion, and `x17 run` and `x17 replay` say so. It refuses the ends not measured there.
- **Wedges:** runaway words (§16, §44), low5 0x1A-0x1F after the stop (§72), a missed halt
  deadline, and the per-form wedge bits in the reference (for example xld10 S1[18] = 0, §559).
  `x19.ld` never completes with 0, 1 or 2 bundles between it and an `st.wr` (§804); 7 between
  is measured clean, 3 to 6 are not, so keep 7 or more. `x17.sty` before it is harmless.

### Jumps

Every jump is relative to its own q, in syllables, and runs the next two bundles before it lands (chapter 5). A
jump in another's slot queues behind it (§1591). The predicate is read as it was before the bundle. p0 reads 1, so
index 0 means always, except where noted.

| Form | Target | Predicate | Jumps when |
|---|---|---|---|
| jmp | q + sx16(h[20:5]) | p<h[29:26]> | by the mode h[25:21], below |
| br | q + sx11(h[21:11]) (§1310) | p<h[29:26]> | set |
| bcc | q + 4 sx9(S[8:0]) + h[31:30] (§1833) | p<S[18:15]> | set |
| 0x10 class 100 | q + 4 S[12:0], forward only (§948) | p<S[20:17]>, 0 open | set |
| jr2 | q + sx15(w1[18:4]) (§617, §2011) | none | always |
| 0x00, 0x01 | q + sx15({w2[0], w1[31:18]}) (§575) | 0x00 p<w4[31:28]> (§772), 0x01 p<w1[6:3]> (§946) | control w3[4:0]: 1 always, 2 clear, 3 set |
| 0x03 | q + sx11(w1[28:18]) (§394) | p<w5[17:14]> | w2[28:27]: 1 always, 2 clear, 3 set |
| 0x04 | q + sx11(w1[28:18]) (§940) | p<w1[6:3]> | w2[31:27]: 1 always, 2 and 12 clear, 3 and 15 set |
| 0x16 S2 class 000 | q + sx15(S2[23:9]) | p<S1[27:24]>, or p<S1[6:3]> when that is 0 (§1279, §1294) | set; with offset 0 it jumps to itself, only on a named p and with S1[18] clear (§1573, §2084) |
| 0x16 S2 class 100 | q + sx15(S2[23:9]) (§1007) | p<S1[6:3]> (§1551) | S1[21:19]: 0 never, 1 always, 2 clear (inferred), 3, 6, 7 set (§1869); 6 with offset 0 is the END (§1996) |
| 0x16, 0x17 S2 class 011 | q + sx11(S2[24:14]) (§1007, §1844) | p<S1[6:3]> | set; on 0x17 only with S1[27] = 0 (§1965) |
| 0x17 S1 class 000 or 011, S2 class 100 | q + sx11({S1[8:0], h[31:30]}) | p<S2[15:12]> | by S1[24:20], jmp's modes (§1879, §1921) |
| 0x17 S2 class 010 | q + sx11(S2[24:14]) | p<{S2[0], S1[31:29]}> | by S2[13:9], jmp's modes (§1873) |
| 0x18 class 000 | q + sx11(w2[29:19]) (§1853) | p<w3[10:7]> | set, with w2[18:17] = 00 |
| 0x19 | q + sx15({w2[0], w1[31:18]}) (§1868); class 110 q + sx11(w1[28:18]) (§1992) | p<w1[6:3]>, p0 always, with w2[14] clear (§2196); class 110 p<{w3[2:0], w2[31]}> | set |

An offset field of 0 means no jump in 0x16's S2 classes 011 and 100 and 0x17's 100. In bcc, 0x18 and 0x17's S2 classes 010
and 011 it is a jump to itself:
the bundle and its two slots run again while p is set as the pass begins (§1916). So does 0x00 with control 0x16 (§1919).

**jmp's modes (§94, §982, §1247, §1248, §1871; on 0x17, §1873, §1879).** On 0x17 modes 4, 6 and 7 are
open, the others follow this table. 0x16 class 100 has modes 8, 12 and 15 too, at
S1[22:19] (§2111). 0x03 and 0x04 have the mode at w2[31:27], 0x00 and 0x01 at w3[4:0] (§2126). 0x01's 5 returns as
0x00's does (§2127).

| Mode | Jumps | Arms the halt deadline |
|---|---|---|
| 0, 16, 24 to 31 | never | no |
| 1, 17 | always | no |
| 2, 18, 20, 21 | p clear | no |
| 3, 19, 22, 23 | p set | no |
| 8, 9, 10, 11 | as 0, 1, 2, 3 | always (§2203) |
| 12 | p clear | when it jumps |
| 13 | p clear | when it does not |
| 14 | p set | when it does not |
| 15 | p set | when it jumps |
| 4 | a call, whatever p holds | no |
| 5, 6, 7 | a return, whatever p holds | no |

What the forms do beside their jump:

- **0x16 class 100** writes e<{S1[2:0], h[31]}> <- #h[20:5] (§1549), R<S1[14:11]> <- #h[20:5] (§1583) and s<h[24:21]> <-
  e<S1[18:15]>, or that + 1 with S1[10:7] = 2 (§1680, §1819). The ALU's s write lands whether it jumps or not, and the first delay slot reads it (kit 730). The R write is
  measured only when it does not jump.
- **0x19 class 111** jumps with w2[14] clear. Taken or not, it writes fn w1[10:7] of
  x = e<w3[28:25]>, y = R<h[30:27]> and i = h[26:11] to e<{w1[2:0], h[31]}> and R<w2[19:16]> (§1868). So a 0x19 that
  looks like plain arithmetic may also branch.
- **0x18 class 000** keeps its load, its A step and its count: e<w2[5:2]> <- e<{w2[1:0], w1[31:30]}> - 1 and p<w1[7:4]> <-
  (that > 0, signed) (§1854). With w2[18:17] = 10 the word arms the halt deadline instead; a loop branch
  soon after it lifts that (§1900). Such a
  branch reads its p as the bundle before it found it (§1862, inferred), so a count of n there runs n + 1 passes.
  Armed code stops 32 syllables after the start of the arming word (kits 641, 642).
- **0x10 class 100** runs its ALU slot too (§948), as does jr2's head (§617).

### Calls and returns

- **Call:** jmp mode 4 (`call LABEL`, one syllable), or x00 control 4 (seven). Both land at the arm's base (the +0x988
  entry, 0 under pass 1) + their field, not relative to q (§888, §1257). The assembler writes LABEL minus the pass's
  entry, also in a configure-armed flow's packet-0 run (§1597). One landing at the bare field was seen under another
  host's player flow, which x17 does not model (§1042). A 0x16 with S1[23:21] = 001, S2[31] = 1 and S2[29] = 0 calls base +
  S2[21:9] (§923, §924, §928).
- **Return:** jmp mode 5, 6 or 7 (`ret`), or x00 control 5. It comes back past the call's two delay slots, after two of its
  own (§911, §1248), in a decode arm too (§1258).
- **Calls nest**, six deep at least (§2205): a return goes to the newest call still open, the next one to the call around it.
  A return in a jump's slot, or a jump in a return's, lands after its own two slots, as two jumps do.
- **Never return more often than you call.** The return points are a ring of eight whose entry 0 always reads 0 (§2213), so
  one return too many starts the program again at q 0. The ring then stands one entry lower: the next outermost call is
  lost and returns to 0 too, over and over. A second extra return lands on whatever an earlier program left there.
  A run's first return with no call before it lands where the last call of an earlier program would have come back to
  (§2157); `x17 replay --link` gives that address. A call in another call's delay slots is unmeasured and refused.
- A25..A31 hold a write for one bundle only (chapter 3, §1907).
- **What a run starts with.** The registers, the flags, the last X word read and the link register are what the run before
  left (§2153, §2157, §2166). The last Y word read is 0. A host that runs its own init passes changes them (§2159).

### Loops

There is no hardware loop (§71, §449). A loop is a jump back on a p that a count in the body writes,
p <- (new count > 0, signed 16 bits), so the body runs until the count reaches 0. The two delay slots run on every pass.

Under functions 14 and 15 of the slot's AGU the count is half an R, or the counted e plus it, and the p is instead whether that R is
even (§2197; 0x01, 0x02, 0x03 and 0x17 class 000).

A jump reads the p from before its own bundle. One word that both counts and jumps therefore runs one pass more than
its count (§1853).

| Counting form | Count | p |
|---|---|---|
| 0x00, 0x01, 0x03, 0x04, 0x19 | the second e slot (chapter 8) | the p slot's count row |
| 0x02 | e<{w4[2:0], w3[31]}> <- e<w3[26:23]> - 1, in every row of w4[15:14] | p<w2[16:13]>, with w4[15:14] = 01 (§1889) |
| 0x12 class 101 | e<S[24:21]> <- e<S[14:11]> - 1, with S[20] = 1 | p<S[28:25]> (§1850) |
| 0x15 class 101 | e<S[18:15]> <- e<S[14:11]> - 1, with S[19] = 1; 0 without it | p<S[28:25]> (§1883, §2083) |
| 0x17 AGU2 form | e<S2[5:2]> <- e<{S2[1:0], S1[31:30]}> - 1 | p<S2[20:17]>, with S2[6] = 1, even when S2[5:2] = 0 keeps no count (§1874); without it the p takes the ALU slot's flag. Keep S1[27] = 1: with 0 the run ends when p<S1[6:3]> is set (§2102). With S1[29] = 0 the e takes the e AGU's value instead (§2098) |
| 0x17 S1 class 000, S2 class 100 | e<S1[16:13]> <- e<S2[19:16]> - 1, with S1[17] | p<S1[12:9]> (§1879) |
| 0x17 S2 class 010 | e<S1[15:12]> <- e<S1[4:1]> - 1, or the sum where S1[4:1] is 0 | p<h[14:11]>, with h[21] = 0 (§2085) |
| 0x17 S2 class 110 | e<S2[9:6]> <- e<S2[19:16]> - 1 | p<S1[7:4]>, with S1[28]; the p takes it with S1[27], else the ALU slot's flag (§1877, §2063) |
| 0x18 class 000 | e<w2[5:2]> <- e<{w2[1:0], w1[31:30]}> - 1 | p<w1[7:4]> with w2[6] (§1854); without it the p takes the ALU slot's flag: code h[30:25], m w1[14:12], # w1[11:8], a s<w2[23:20]>, b s<w3[6:3]>, steered by p<w3[10:7]> (§2073). With w2[15] = 0 the e takes the e AGU's value instead (§2076) |
| 0x18 class 100 | e<w2[11:8]> <- e<w2[7:4]> - 1, with w2[20] = 1 | p<w2[30:27]> (§1888) |

- **Back-jump on 0x17.** The class-011 row of the jump table, beside the bundle's other slots, runs on under p1 with no
  stop (§968, §1283).
- **x03's jump to itself**, counted by its e counter through p3, is the shortest counted loop (§675, §679, §680; chapter
  10). §263's "repeat" was this jump.
- **A bcc to itself (§1818, §1833).** With the whole offset 0, as in 00018410 00020000, a bcc jumps to its
  own q while its p is set, its two delay slots being the loop's body. That word also reads one
  stream bit into s3 each pass: its head is an ALU word (§846), here the stream read (§1729).
- **Two chained bccs (§1533, §1833).** A bcc to the next bundle, then the loop's body, then a bcc back to
  that body: the first jump is still in flight at the second, so the body repeats alone and the
  bundles after the second bcc run once, at the exit.

### Predicates

- **Predicate dest:** ptst writes p0..p15; h[29] is the dest's bit 3, so p8..p15 are the
  class-011 words (§219). Measured on silicon with p13 following s12 == 0 and s12 > 0.
- **Relation field:** ptst h[18:15] picks how the value of code h[10:5] under m h[25:23] compares with 0 (§823, §2184): 0 <=,
  1 >=, 2 <, 3 >, 4 !=, 5 ==, 6 to 11 the same again, 12 even, 13 b >= 0, 14 >=, 15 the value fits 24 bits signed. Code 0x0B
  adds, and code 0x1D takes the logic, so 0x1D or 0x1E under m 3 is a bit test. `alu` codes that do not compare write
  their own flag, below.
- **R zero test:** 0x0F with a class-001 second also sets p<w1[28:25]> when that index is
  nonzero: 1 iff R<h[28:25]> and R<w1[12:9]> are both 0, not their sum (§827).
- **0x02's p (§1889):** w4[15:14] picks what p<w2[16:13]> takes: 00, the ALU slot's own flag (below); 01, the count is above
  0 (the table above); 10, the word w5[31:30] picks is even: the Y word, 0 without
  w5[12], or the third slot (§1927); 11, the A slot's compare (§930, §1564): its fn 26
  is R<w5[25:22]> != 0, fn 27 the inverse.
- **The ALU slot's own flag (§1953, §2183).** Every unit that writes a p from its ALU slot uses one table, measured whole, and
  the `ptst` word writes the same flag for every code (§2184). There are three kinds of code:
  - **Logic:** 0x0E, 0x0F, 0x1F, 0x2A and 0x2B give `plog`'s function `#` of the slot's two predicates.
  - **Compare:** 0x0B, 0x0C, 0x0D, 0x1D, 0x1E, 0x26 and 0x27 compare their value with 0 by ptst's relation `#`. Relation 13 is
    b >= 0 (§2097) and 15 whether the value fits 24 bits signed.
  - **Does it fit? (§2096)** The others tell whether the value, before it is cut or saturated, fits 24 bits signed. A shifting
    add (code 0x00 or 0x01, `#` its left shift) so gives a scaled value and its overflow test in one bundle. Codes 0x09,
    0x0A, 0x18, 0x1C, 0x25, 0x28, 0x29, 0x2D, 0x33, 0x34, 0x39, 0x3A and 0x3C always fit.
  - 0x3F with `#[1]` clear tells whether its sum is 0 or more.
- **0x18 class 001 is the exception (§2185):** its p<w1[14:11]> takes the compare w3[24:20] of A<w3[19:15]> with R<w3[14:11]>.
- **Logic on flags (§1899).** ALU code 0x0E on 0x00 and 0x01 with w5[31:30] = 0 writes p<w2[17:14]> <- f(a, b), f by w2[9:6]:
  3 and, 4 or, 7 not (a and b) (seen with a set), 9 clears, 10 sets. a = p<w2[26:23]>; b = p<w4[31:28]> on 0x00,
  p<w1[6:3]> on 0x01; index 0 reads as set. x15pt has the same functions in {S[10:8], S[7]}.
- **Compare beside the ALU.** 0x19 class 100 with w3[24] = 1 sets p<w2[17:14]> to the compare w3[24:20] of A<w3[19:15]>
  with {w3[14:0], w2[31]}, whatever the ALU slot does (§1970, table in chapter 9). The assembler's x19.alu carries
  p15 <- (A3 != 0x10) there, so do not keep a value in p15 across it.

### Other slots and odd forms

- **0x10 head ALU:** under S classes 100 (x10alu) and 000 (bcc) the head is also an ALU word
  into s<h[18:15]> (§846); bcc's copy is measured on the fall-through only.
- **yld10 e write:** yld10 also writes e<2*S[2:0] + head[31]> <- #head[20:5] beside its Y load, and has an
  ALU slot, s<S[6:3]> <- s<S[15:12]> op s<S[10:7]>, read for the signed minimum only (§1861)
  (§844, §845).
- **x00 double:** an x00 with w2[17:14] = 1, w4[4:1] = 2 and w5[3] makes the x18 class-000
  step + store and ystm bundles execute twice until the run halts; rop, x17.styi and the
  class-000 step without its store (x18.eagu, §1218, under the selector and 31 neighbours of it)
  run once, other forms are unmeasured; the next run starts single (§841, §842).
- **b16 A17:** x16 b16 loading xa from head[20:5] (head[31], S1[3]) writes A17 too (§840).
- **0x15 class 101 (§1883)** is three things at once: the head's whole class-05 ALU word (m and # included), s<S[10:7]> <-
  X:[A<{S[2:0], h[31:30]}>] with S[24:21] = 1011, and a count (chapter 9's table). S[24:22] = 111 copies the ALU result
  to s<S[10:7]> instead.
- **0x10's pair and its s (§1885):** S[24:22] picks what s<h[24:21]> takes: 5 is X:[A<{S[2:0], h[31:30]}>], read before
  A<h[29:25]> takes the immediate; 1 is the immediate.
- **0x02 writes one word to three places (§1890).** w5[31:30] picks it: 00 the Y side, 01 the product's low half, 10 the
  third slot, 11 #head[26:11]. R<w3[22:19]> takes it with w5[27:26] = 00, e<w1[6:3]> with w5[17], A<w2[21:17]> with w5[18].
- **0x02 jumps too (§1893, §2149):** w2[31:27] is the plain jmp's mode, to q + the signed w1[28:18]. It has no p field: the p
  reads set. Do not set mode 1 by accident: with offset 0 the bundle runs forever.
- **0x02 loads in its other slots too (§1892, §2194).** w5[16] gives the third slot the X word, w5[19] the high half's s; w5[20] gives
  the low half's s the load word of w4[13:11]'s modes.
- **0x02 stores to Y (§2194)** with w5[13:12] = 11: Y:[e<w3[30:27]>] takes what the bundle before sent to s0. 01 there reads the
  same address instead, and the word stays in the Y latch even when no slot takes it.
- **Step beside an immediate (§1898).** 0x14 with S class 101 writes R<S[3:0]> and e<S[12:9]> <- fn S[20:17] of e<S[24:21]>
  and R<S[16:13]> while s<h[24:21]> takes #h[20:5].
- **0x16 class 101 (§1896)** also steps an address: R<S2[16:13]> and e<S1[25:22]> take AGU10[S1[29:26]] of e<S2[24:21]> and
  R<S1[21:18]>. Its ALU slot is steered by the same two p (§2000). In that word p<S2[20:17]> takes 0x00's flag function h[24:19] of p<S2[12:9]> and p<S1[8:5]>: 3 and,
  4 or, 7 not both, 9 clear (§1923).
- **0x16 class 100's e (§1896)** follows the same choice as its R: #h[20:5] with S1[24], else the ALU value.
- **0x16 class 100's step (§1964):** s<h[24:21]> takes fn S1[10:7] of x = e<S1[18:15]>: x, 0, x + 1, 1, x - 1, -1, x, x
  for 0 to 7, and x for 13.
- **0x16 class 011 (§1895)** sends one address-unit value to s<S2[6:3]>, sign-extended, and to e<{S1[2:0], h[31]}>. Beside it
  s<S1[27:24]> takes a 0x05 ALU result: code h[10:5], a = s<S1[19:16]>, b = s<S2[28:25]>, modifier S1[13:11] and # S1[23:20].
  Code 0x20 without a modifier reads the next # + 1 stream bits instead. Code 0x21 reads the stream where # would add,
  else it gives 0 and reads nothing (§2005): an escape's extra bits in one word. Its modifier picks the read (§2202): 0 the next
  a bits, 1 the same left in the stream, 2 the a bits 16 further on, 4 a symbol by the table at X:[a], 5 a unary code. Code 0x33 with modifier 7 shifts b right by #
  only while p<S1[6:3]> is set.
  S1[30:28] = 0 clears s<S2[6:3]> instead; 3 with S2[12] loads it with Y:[x] << 8 (§1964). p<S2[10:7]> takes the
  flag of that ALU slot.
- **0x16 class 111 (§1894)** computes one ALU value v and can send it to three places. s<S1[11:8]> takes v.
  e<S1[23:20]> takes #h[20:5] with S2[20] and S2[17], v with S2[20] alone, and a step of e<S2[24:21]> by S1[27:24]
  with S2[20] = 0 (0 when S2[19:18] = 01). A<{S1[3:0], h[31]}> takes #h[20:5] with S2[17], else v. The same word can
  store s<S1[31:28]> at X:[A<S2[12:8]>] (S2[14:13] = 11) and s<S2[3:0]> at Y:[e<S2[24:21]>] (S2[18] and S2[16]).
- **0x16's other s slots (§2016, §2017, §2032, §2033).** Class 101's s<S1[12:9]> goes by S1[17:15]: 0 is the complement of the
  ALU slot's flag and 5 the Y word. Class 010's s<h[24:21]> goes by S1[14:12]: 1 is #h[20:5] with its sign, 2 and 6 without.
  Class 010's ALU slot is the common one: code h[30:25], m S1[17:15], a s<S1[7:4]>, b s<S2[28:25]>, into s<S1[11:8]>; it needs
  S1[18].
- **yld10's ALU slot (§2014)** is the common one: code h[30:25], m S[11:9], a s<S[15:12]>, b s<S[21:18]>, into s<S[6:3]>.
- **A 0x0F store's p (§2030).** With a class-001 second, p<w1[28:25]> takes the address unit's compare w1[14:10] of
  R<h[28:25]>: 24 <= 0, 26 != 0, 27 == 0 (section 8 has the whole table).
- **Compares wrap from # 6 on (§2044).** # 0 to 5 judge the exact sum, # 6 to 11 the sum wrapped to 24 bits.
- **0x16's X loads are 24 bits wide (§1884)**, S1 mux 5, S2 classes 000 and 111.
- **Pair (§1836):** 0x10 with a class-011 second, S[7] = 0 and S[18] = 1, writes one value to both
  e<S[6:3]> and R<S[14:11]>: #head[20:5] with S[15] = 1; with S[15] = 0, Y:[e<S[28:25]>] when
  S[19:16] = 6 and 0 when it is 4. s<head[24:21]> takes the immediate beside it. S[18] = 0 is
  another form, not modelled.

### Writing a word as its parts

Any word but 0x0B's can be written as a list of the parts it runs at once:

    loop:
      x17.3 { agu e1, R0, e1, R4, #10 | jmp #1, loop }

The digit in `x17.3` is the class, the top three bits of the word's last syllable, or the lowest of the classes that share a shape; a name with no digit is the opcode's only shape. The parts of each class, with their operands and bits, are at the end of `reference.md`.
The disassembler writes a word this way when it has no name, or when its name would leave some of its bits out.
Parts come in any order; a part or a trailing operand left out is 0. Bits whose meaning is not known show up as a part
named `bits`. The assembler does not check that the machine, or this emulator, runs the combination.

### 0x17, slot by slot

S2[31:29] is the class; it says which slots the bundle has and where their fields are (§1965). Every slot reads the
registers as they were before the bundle, and a destination of 0 writes nothing.

| S2 class | Address step | ALU slot | Beside them |
|---|---|---|---|
| 000 | v = AGU10[S1[10:7]] of e<S2[24:21]>, R<h[30:27]>, #h[26:11], into e<{S1[2:0], h[31]}>, R<S1[14:11]> and s<S2[13:10]> | code h[10:5], m S2[16:14], # S1[26:23], a s<S1[18:15]>, b s<S2[28:25]>, p<S1[6:3]>, into s<S1[22:19]>, flag p<S2[20:17]> | a count, e<S2[5:2]>; S2[7] reads Y:[x], and S2[8] puts that word instead of v into the s, signed (§2103, §2198): mask it for a word of 0x8000 or more. With S2[7] and S2[9] it stores 0 there |
| 001 | none | code S1[28:23], m S1[14:12], # S1[11:8], a s<S1[18:15]>, b s<S2[28:25]>, p<{S2[0], S1[31:29]}>, into s<S1[22:19]> | A<{S1[3:0], h[31]}> and R<S2[8:5]> <- #h[20:5]; p<S1[7:4]> <- cond h[24:21] of R<S2[4:1]> - A<h[30:26]> |
| 010 | v = function S1[27:24] of e<S1[8:5]>, R<S2[4:1]>, into s<S1[23:20]>, e<S1[19:16]>, R<S2[8:5]>; w = function h[26:22] of A<h[31:28]> and the same R, into A<h[19:15]>, and into the R with h[20] | with h[27], code h[10:5], m S1[11:9], b s<S2[28:25]>, into e<S1[19:16]> | a count, e<S1[15:12]>; p<h[14:11]>; a jump |
| 011 | v = AGU10[S1[10:7]] of e<S1[18:15]>, R<h[30:27]>, #h[26:11] | code h[10:5], m S2[10:8], # S1[26:23], a s<S2[7:4]>, b s<S2[28:25]>, p<S1[6:3]>, into s<S1[22:19]> | S2[12:11] = 10 loads Y:[e<S1[18:15]>], 11 stores s<{S2[0], S1[31:29]}> there; S2[3:1] picks v, the ALU or the Y word for e<{S1[2:0], h[31]}> and R<S1[14:11]>; a jump |
| 100 | v = function S2[28:25] of e<S2[7:4]>, R<{S2[1:0], S1[31:30]}>, into e<S2[11:8]>; w = function S2[24:20] of A<S1[29:25]> and the same R, into A<h[29:25]> | none | #h[20:5] into e<S2[11:8]> with S1[18]; s<h[24:21]> takes the immediate, w or v by S2[3:2]; a count; a jump |
| 101 | none | a flag only: code h[30:25], m S1[14:12], # S1[11:8], a s<S2[23:20]>, b s<S2[28:25]>, into p<S1[7:4]> (§1967, §2198) | the halt; Y at e<S1[18:15]>, a load into s<h[24:21]> by mux S2[4:2], or a store of s<S1[27:24]> with S1[28] and S2[1]; #h[20:5] into R<S2[8:5]>, e<{S2[0], S1[31:29]}> and A<{S1[3:0], h[31]}> |
| 110 | w = function S2[24:20] of A<h[30:26]>, R<S1[21:18]>, into A<{S1[3:0], h[31]}>; w + A<S1[12:8]> into A<S1[26:22]> | the one-syllable word: code h[10:5], m h[25:23], # h[22:19], a s<h[14:11]>, b s<S2[28:25]>, into s<h[18:15]>, flag p<S1[7:4]> | s<S2[13:10]> by S1[17:15]: 5 the X word, 2 w (§2058); a count with S1[28], whose flag takes the p with S1[27] |
| 111 | none | code h[10:5], m S1[13:11], # S1[23:20], a s<S1[19:16]>, b s<S2[28:25]>, p<S2[12:9]> and p<S2[8:5]>, into s<S1[27:24]>, e<S1[6:3]>, R<S2[16:13]>, flag p<S2[20:17]> | S2[4:3] = 01 loads Y:[e<S2[24:21]>], 11 stores s<{S2[2:0], S1[31]}> there; s<S1[10:7]> by mux S1[30:28] (§1999) |

- **What steers an ALU slot (§1966).** The codes that add or subtract by a predicate add while plog(#, pa, pb) is 0, plog
  being code 0x0E's function. Class 111 names both predicates; the other classes name pb, and pa reads 1.
- **The other half (§2195).** A shift moves the word through 48 bits. The ALU slot's result is one half; mux 7 of the s slot on 0x02,
  0x18 classes 000 and 111 and 0x19 class 111 takes the other, the bits that went out. So a word and what its shift lost
  can go to two registers at once, which makes a 48-bit shift or a split of a field a single bundle.

  | Codes | The other half |
  |---|---|
  | 0x00, 0x02, 0x03, 0x05 | the sum shifted the other way by 24 - `#`; 0x00 signed, 0x02 with the carry on top |
  | 0x30, 0x32, 0x33, 0x35 | the same of b, under m 2, 5, 6 and 7 |
  | 0x06, 0x08, 0x2E, 0x2F, 0x36, 0x38 | the same with the count in a, which stops at 25 |
  | 0x3F, `#` 4, 5, 8, 9, 12, 13 | the same of the sum, a unsigned |
  | 0x3A by `#`, 0x39 by a | b's top bits at the bottom (m 0, signed 1) or in place (2, 3). 0x3A m 4 to 7: its low bits at the bottom (4, signed 5) or at the top (6, 7); 0x39 repeats m 0 to 3 there |
  | 0x16 to 0x1B | the word unshifted |
  | 0x20 / 0x21, 0x22 | b + `#` + 1 / a + b |
  | 0x3B | the top of a 32-bit float whose low bits are the result: 0x7FC0 a NaN (m 0), 0x7F80 an infinity (m 1), b[14:7] (m 4), b[7:0] as the exponent over a[22:16] (m 5) |
  | 0x3C, by `#` | 0, 1 the sum; 10 the sum saturated; 5 its sign; 2, 6 b; 12 b - a; 7 that saturated; else 0 |
  | the rest | the ALU's value again |

- **One load mux (§2198).** An s slot beside the ALU slot picks what it writes with three bits, and they mean the same on every
  unit: 0 the ALU slot's flag negated, 1 the unit's value signed from 16 bits, 2 that value bare, 3 the word << 8, 4 the
  word's low 16 bits << 7, 5 the word, 6 the immediate `#h[20:5]`, 7 the ALU slot's other half. With the port off, the word
  is the last one that bank read, so a second load of the same cell needs no address.

  | Unit | Mux | Value (1, 2) | Word (3, 4, 5) | Port |
  |---|---|---|---|---|
  | 0x00 | w6[3:1] | by w5[24:23] | X with w4[17], else Y | Y: w5[5:4] = 1 reads, 3 stores; X: w5[2:1], the same |
  | 0x01 | w6[3:1] | by w5[24:23] | Y | w5[13:12] = 1 reads, 3 stores |
  | 0x0E | `put` | `#h[20:5]` | last X | none |
  | 0x10 class 011 | S[24:22] | `#h[20:5]` | X | S[21:20] = 2 reads |
  | 0x10 class 110 | S[24:22] | `#h[26:11]` | last Y | `#{S[2:0], h[31:11]}` |
  | 0x15 class 101 | S1[24:22] | last Y | X | S1[21:20] = 2 reads |
  | 0x16 class 000 | `put` | last Y | X | S2[3] reads |
  | 0x16 class 010 | `put` | immediate | Y | S2[12:11] = 2 reads |
  | 0x16 class 011 | `agu` | address step | Y | S2[12:11] = 2 reads |
  | 0x16 class 101 | `put` | address step | Y | S2[7:6] = 1 reads, 3 stores |
  | 0x16 class 111 | `put` | Y | X with S2[19], else Y | Y: S2[18] on, S2[16] stores; X: S2[14:13] = 1 reads |
  | 0x17 class 101 | `ld` | Y | Y | S1[28] on, S2[1] stores |
  | 0x17 class 110 | S1[17:15] | address step | X | S2[14] reads |
  | 0x17 class 111 | S1[30:28] | Y | last X | Y: S2[4:3] = 1 reads, 3 stores |
  | 0x18 class 010 | `put` | address step | Y | w1[28] reads |
  | 0x18 class 011 | w1[14:12] | Y | Y | w3[6] reads |
  | 0x18 class 100 | `put` | immediate | Y | w2[22:21] = 1 reads |
  | 0x18 class 101 | w1[14:12] | R step | Y | w2[24] reads |
  | 0x18 class 110 | w1[14:12] | immediate | X | w2[23:22] = 1 reads, 3 stores |
  | 0x18 class 111 | `put` | immediate | Y | reads |
  | 0x19 class 000 | w1[14:12] | address step | X with w3[1], else Y | see chapter 8 |
  | 0x19 class 011 | w1[17:15] | Y with w2[4], else address step | X | w2[12] on, w2[11] stores |
  | 0x19 class 100 | w2[3:1] | Y | X | Y: w2[12:11] = 2 reads, 3 stores; X: w2[10:9] = 1 reads |
  | 0x19 class 111 | w3[12:10] | Y | Y | w3[2:1] = 1 reads, 3 stores |

  0x19 class 011 has no ALU slot, so its 0 and 7 give 0. 0x17 class 000 has no mux: S2[8] picks the Y word, signed, over v.
- **The stream.** In classes 000 and 111 codes 0x20 and 0x22 read the stream as the one-syllable ALU does (chapter 11).

### One multiplier (§2191)

0x02, 0x03, 0x16, 0x18 and 0x19 share one multiplier, picked by seven bits. It takes four registers of 24 bits, a, b, c and l,
and gives a high and a low half. A is the pair a : b, X the pair c : l, both signed 48-bit numbers.

| Word | op, pair, round, other, whole | a, b | c, l |
|---|---|---|---|
| 0x02 | w1[13:11], w1[14], w1[15], w1[16], w1[17] | s<w2[4:1]>, s<w2[8:5]> | s<{w2[0], w1[31:29]}>, s0 |
| 0x03 | the same | the same | the same c, s<w5[12:9]> |
| 0x16 class 001 | h[28:26], h[29], h[30], h[31], S1[0] | s<S1[4:1]>, s<S1[29:26]> | s<S1[25:22]>, s0 |
| 0x16 class 110 | S2[16:14], S2[17], S2[18], S2[19], S2[20] | s<S2[4:1]>, s<S2[8:5]> | s<{S2[0], S1[31:29]}>, s<S1[27:24]> |
| 0x18 class 100 | as 0x02 | s<w3[24:21]>, s<w3[20:17]> | s<w1[31:28]>, s<w2[3:0]> |
| 0x18 class 110 | w3[20:18], w3[21], w3[22], w3[23], w3[24] | s<w2[4:1]>, s<w2[8:5]> | s<{w2[0], w1[31:29]}>, s<w3[13:10]> |
| 0x18 class 111 | w3[6:4], w3[7], w3[8], w3[9], w3[10] | s<w2[27:24]>, s<w2[31:28]> | s<w1[31:28]>, s<w2[3:0]> |
| 0x19 class 110 | as 0x02 | s<w2[4:1]>, s<w2[8:5]> | s<{w2[0], w1[31:29]}>, s<w3[6:3]> |
| 0x19 class 111 | as 0x02 | s<w3[24:21]>, s<w3[20:17]> | s0, s<w3[6:3]> |

P is the product: 2ab, signed, or with `whole` ab, signed with `round` and unsigned without. Y is what is added: X with `pair`;
without, l alone, on the high half of 2ab and on the low half of ab, signed there with `round`.

| op | `other` clear | `other` set |
|---|---|---|
| 0 | 0 | P with `pair` clear, P + X with it; with `round` P - X and X - P |
| 1 | A + Y | A |
| 2 | A - Y | A |
| 3 | \|X\| | A + Y |
| 4 | P | A + X; with `whole` P |
| 5 | P + Y | A - X; with `whole` P + Y |
| 6 | P - Y | P + Y |
| 7 | Y - P | P + Y |

- **2ab forms** saturate at 48 bits, and `round` adds one half to the high half only. Exceptions: op 0 wraps, ops 4 and 5 with
  `other` saturate only with `round`, op 4 there does not round, and op 5 rounds only with `pair` too.
- **ab forms** wrap and do not round. Ops 4 and 5 with `other` and no `pair` multiply a signed operand by an unsigned one: a is
  signed without `round`, b with it, and op 5 then adds l unsigned, or X with `round`.
- **ab forms, op 0,** are steps for longer arithmetic:
  - `pair` alone: X as it is. In 0x18 class 110 it is A while p<w3[17:14]> is clear (§2064).
  - nothing else set: one step of a long division. Where b >= l, unsigned, l is taken from b; then b shifts left with a 0 and c
    shifts left with the quotient's bit.
  - `other` and `round`: ab + l, l unsigned. With `pair`, twice that plus c's sign bit.
  - `other` alone: twice ab + l, plus c / 2^23 rounded.
  - the rest give 0.
- **s0 as c or l is not 0 (§2192).** It gives the word a store from s0 would (§2107): what the bundle before sent to s0, the first
  of its s slot, high half, ALU and low half that goes there; 0 if it sent nothing; or the last X word read, << 8, after a plain
  `alu`, `ragu`, `ptst` and the others that leave it alone. As a factor, a or b, s0 is 0 (§2193). To add a sure 0, clear a register.

### 0x18, slot by slot

w3[31:29] is the class (§1968). As in 0x17, every slot reads the registers as they were, and a destination of 0 writes
nothing.

| w3 class | ALU slot | Load and steps | Beside them |
|---|---|---|---|
| 000 | none | X:[A<w2[12:8]>] into s<w1[21:18]>, with w2[14:13] = 01; s<h[24:21]> by mux w1[17:15]: 5 the X word, 6 #h[20:5], 0 the flag's complement | with w2[15], e<w2[5:2]> <- e<{w2[1:0], w1[31:30]}> - 1 and p<w1[7:4]> <- (that > 0) |
| 001 | code w1[25:20], m w2[10:8], # w1[10:7], a s<{w1[2:0], h[31]}>, b s<w3[6:3]>, p<w1[18:15]>, into s<w1[6:3]> | #h[20:5] into e<h[29:26]>; R<w3[10:7]> wraps by R<w2[27:24]>; p<w1[14:11]> <- compare w3[24:20] of A<w3[19:15]>, R<w3[14:11]> (§2185) | a multiply; a Y store; e<w2[3:0]> <- e<w2[7:4]> - 1 (§2042, inferred from one word) |
| 010 | codes 0x0E and 0x0F only | R<w3[10:7]> <- function w3[24:20] of A<w3[19:15]>, R<w3[14:11]>, wrapped by R<w2[27:24]>; A<w2[9:5]> <- A<w2[4:0]> + that | a multiply, s<w2[19:16]> by s<w2[23:20]> |
| 011 | code h[30:25], m w1[17:15], # w2[9:6], a s<w1[7:4]>, b s<w2[5:2]>, p<w2[26:23]> and p<w2[31:28]>, into s<w1[11:8]>, R<w3[10:7]> and A<{w1[3:0], h[31]}>, flag p<w2[17:14]> | s<h[24:21]> by mux w1[14:12]: 0 the flag's complement, 1 Y signed, 2 and 5 Y, 6 #h[20:5]; Y is at e<w3[28:25]> | w3[5:4] = 11 with w2[22] = 0 stores s<w2[13:10]> at X:[A<w2[21:18]>]; a jump |
| 100 | code h[30:25], m w3[9:7], # w1[23:20], a s<w3[6:3]>, b s<w2[19:16]>, into s<w1[27:24]> | e<w2[11:8]> <- e<w2[7:4]> - 1 | a multiply; in modes 5 to 7 (w1[13:11]) it adds to the pair s<w1[31:28]>, s<w2[3:0]>, in mode 2 its operands are a pair themselves and that pair is subtracted (§2054) |
| 101 | code h[30:25], m w1[17:15], # w2[7:4], a s<w1[7:4]>, b s<w3[6:3]>, p<{w3[2:0], w2[31]}>, into s<w1[11:8]> | s<h[24:21]> by mux w1[14:12]: 1 the R value signed, 2 the R value, 6 #h[20:5]; A<{w1[3:0], h[31]}> <- Y with w2[24], else the sum | e<{w2[0], w1[31:29]}> <- w2[27:25]: 0 i, 1 0, 2 R + i, 3 R - i, 4 to 7 R, with i = w2[23:8] and R = R<w3[14:11]>; a jump |
| 110 | code h[30:25], m w1[17:15], # w3[28:25], a s<w1[7:4]>, b s<w3[6:3]>, p<w3[17:14]> and p<w2[31:28]>, into s<w1[11:8]>, flag p<w2[16:13]> | s<h[24:21]> by mux w1[14:12]: 5 the X word, 1, 2 and 6 #h[20:5] | a multiply with both halves (w3[20:18] its mode); w2[23:22] = 11 stores s<{w2[0], w1[31:29]}> at X:[A<w2[21:17]>]; with w3[0] = 0 a jump, q + sx11(w1[28:18]) on p<w2[31:28]> (§2007), offset 0 too, where it repeats for ever (§2150) |
| 111 | code h[30:25], m w1[17:15], # w3[14:11], a s<w1[7:4]>, b s<w2[19:16]>, into s<w1[11:8]> | the Y word at e<w3[28:25]> into s<h[24:21]>, by lane; e<w2[11:8]> <- e<w2[7:4]> - 1 | the MAC, mode w3[6:4], on s<w2[27:24]>, s<w2[31:28]> and s<w1[31:28]>, into s<w3[3:0]>; A<{w1[3:0], h[31]}> <- #h[20:5] with w2[23], else fn w3[24:20] of A<w3[19:15]> and R<w2[26:23]>, whose low bit w2[23] is (§2210) |

- **What x17 refuses.** Classes 100 and 111 name no steering predicate that is known, so a code that reads one is refused
  there. So is class 111's second e slot with w2[20] = 0.

### 0x19, slot by slot

w3[31:29] is the class (§1970 to §1976). As in 0x17, every slot reads the registers as they were, and a destination of 0
writes nothing. Class 000 is in chapter 8's
table of address units.

| w3 class | ALU slot | Address step and loads | Beside them |
|---|---|---|---|
| 001 | none | AGU10[w1[4:1]] of e<w3[28:25]>, R<h[28:25]>, #w2[30:15], or the Y word at e<w3[28:25]> with w2[5], into e<{w1[0], h[31:29]}> and s<h[24:21]>; X:[A<w2[10:6]>] into s<w1[23:20]> with w2[12:11] = 10 | R<w1[16:13]> <- the Y word (w2[3]) or #h[20:5] (w2[14]); p<w1[12:9]> <- compare w3[24:20]; a jump, q + w1[31:24] on p<w1[8:5]> |
| 010 | none | t = function w3[24:20] of A<w3[19:15]>, R<h[30:27]>, into A<w1[20:16]>; t + i into A<w1[7:3]> with w1[25]; Y << 8 into s<w2[30:27]> | function w1[31:28] of e<w3[28:25]> into R<w1[14:11]> and e<w2[3:0]>; p<w2[17:14]> <- compare w3[24:20]; w1[8] and w1[10] store s<w1[24:21]> at X:[A<w2[26:22]>] |
| 011 | none | t = function w3[24:20] of A<w3[19:15]>, R<w1[21:18]>, into A<h[29:25]>; t + i into A<w1[26:22]>; s<h[24:21]> by the load mux w1[17:15] | AGU10[w1[10:7]] into R<w1[14:11]>; the Y port at e<w3[28:25]>, into e<w1[6:3]> or from s<{w2[0], w1[31:29]}>; the X port, w2[12:11]: 10 reads, 11 stores s<w2[8:5]> |
| 100 | code h[10:5], m w1[13:11], # w1[23:20], a s<w1[19:16]>, b s<w2[21:18]>, p<w1[6:3]>, into s<w1[27:24]> | X:[A<w2[26:22]>] into s<w2[7:4]>; s<w2[30:27]> by the load mux w2[3:1] | AGU10[w1[10:7]] into e<{w1[2:0], h[31]}>; p<w2[17:14]> <- compare w3[24:20] (16 and up), else Y even |
| 101 | none | #h[26:11] into s<w2[30:27]> with w3[12:11] = 3; AGU10[w1[10:7]] into e<w1[6:3]> with w2[25:24] = 2 | w2[18] and w2[26] store s<w3[6:3]> at Y:[e<w3[28:25]>]; a jump, q + {w2[1:0], w1[31:18]} on p<{w3[2:0], w2[31]}> |
| 110 | the one-syllable word in h, into s<h[18:15]>, p<{w3[2:0], w2[31]}>, flag p<w2[16:13]> | function w3[24:20] of A<w3[19:15]>, R<w3[14:11]>, into A<w2[21:17]> | the multiply s<w2[8:5]> by s<w2[4:1]>, high half into s<w2[12:9]>, low half into e<w1[6:3]> (w2[25:24] = 1 or 3, else the AGU's value) and R<w3[10:7]>; an X store; a jump |
| 111 | code h[10:5], m w3[9:7], # w2[9:6], a s<w2[23:20]>, b s<w2[5:2]>, into s<w2[31:28]> | AGU10[w1[10:7]] of e<w3[28:25]>, R<h[30:27]>, #h[26:11], into e<{w1[2:0], h[31]}> and R<w2[19:16]>; the Y port at e<w3[28:25]> by w3[2:1]: 01 reads, 11 stores s<w3[6:3]>; s<w2[13:10]> by w3[12:10]: 0 the ALU's flag negated, 1 Y signed, 2 and 5 Y, 3 Y << 8, 4 Y << 7, 6 #h[20:5], 7 the ALU's other half (§2194) | the multiply s<w3[24:21]> by s<w3[20:17]>, high half into s<w3[16:13]>, low half into s<w2[27:24]>; with w2[14] clear a jump, q + {w2[0], w1[31:18]} on p<w1[6:3]>, p0 always (§2196) |

- **The compares on an A register (§1974).** i is the word's constant and r the step's R (in tst, R<h[16:13]>), at 16 bits: 16 x even,
  17 x > 0, 18 r + 1 > 0, 19 r - 1 > 0, 20 -r > 0, 21 x - i > 0, 22 r > 0, 23 x > r and 24 x <= r unsigned, 25 i > 0, and
  26 to 31 x >=, <, >, <=, !=, == i signed. On A0, 23 and 24 are r >= 0 and r <= 0 (§1979).
- **A jump of 0 is no jump on class 110 (§1973).** On class 111 it repeats the bundle for ever (§2196).
- **Class 110's p (§2065).** With w3[9:8] = 2 it is whether the pair s<w2[4:1]> : s<w2[8:5]>, 48 bits unsigned, is at least
  the pair s<{w2[0], w1[31:29]}> : s<w3[13:10]>. With w3[23:21] = 001 and mode 0 the multiply's two outputs are one of those
  two pairs, picked by p<w3[17:14]> (§2064).
- **What x17 refuses.** Class 101's multiply but for one word (§1909).

### 0x0E and 0x14 hold the same ALU slot (§1972)

| Word | ALU slot | s<h[24:21]> |
|---|---|---|
| 0x0E | code h[30:25], m S[17:15], # S[23:20], a s<S[7:4]>, b s<S[31:28]>, p<S[27:24]>, into s<S[11:8]> | by S[14:12]: 0 the flag's complement, 1, 2 and 6 #h[20:5], 3 X << 8, 4 X << 7, 5 X, 7 the ALU's value |
| 0x00, 0x01 | code h[10:5], m w5[29:27], # w2[9:6], a s<w6[23:20]>, b s<w2[5:2]>, p<w2[26:23]> and the jump's p, into s<w6[7:4]> (§1982) | |
| 0x14, second class 010 or 011 | code h[30:25], m S[14:12], # S[11:8], a 0, b s<S[22:19]>, flag p<S[7:4]> | by S[28:27]: 0 the flag's complement, 1 and 2 #h[20:5] |

## 10. Writing fast code

### Cost model

- **Time is issued bundles.** Every bundle costs one bundle time whatever its width (§379): a
  7-syllable x02 costs the same as a 1-syllable alu. Packing work into a wide bundle is free;
  splitting it into narrow ones is not.
- **A taken jump is three bundles**, the jump and its two delay slots (§379, §304). A not-taken
  jump still runs its slots (§680). Slots that do useful work make the jump cost one.
- **The budget is per packet.** A host feeds one packet per run, so the number that
  matters is the worst packet's bundle count, not the mean. Leave headroom: a packet that runs
  over its deadline is lost output.
- **Program memory is its own limit:** 4 lanes x 0x2000 rows = 32,768 syllables, shared by every
  pass (a pass overwrites only its own rows). Rows 0x1000 on (q0x4000 on) are the SRAM X and Y use
  (§1195, chapter 12), so code can grow there only where data leaves room. Unrolling trades it for
  time.
- **Rank by dynamic cost.** A bundle's cost is its width-free count times how often it runs.
  Static size says nothing about time: one inner loop is usually most of a packet.

### Keeping P small

Time is counted in bundles, but P is counted in syllables: a 6-syllable x02 costs six times
the P of an alu. A complete stereo audio program fits in about 8.4K syllables: about 4,000
bundles at 2.1 syllables each, half of them one syllable wide, and about 9% six or seven
wide (*measured* on a working program). A build at 15.9K had nearly twice the bundles (7,600)
with 15% of them six or seven wide, and half its syllables came from inlined memory macros.
The rules, in order of what they save:

- **No x02 for scalar moves.** Keep the six-syllable x02 templates for multiplies, MACs and
  vector work. A pack or store helper written as an x02 costs 6 syllables at every site:
  three such macros, inlined 810 times, held 4.9K syllables of the 15.9K build.
- **One-syllable memory forms.** `st1` stores s to Y:[e] in one syllable (§61, §101) where
  `x17.sty` takes three; `dld` reads X:[A] and Y:[e] into two registers in one syllable
  (§524, §854) where an ldy and an X read take two bundles.
- **No address bundle per access.** An `lde e6, #ADDR` before each fixed-address load or store
  doubles that access. Keep a base in an e register and step it with the access's own side
  write (Free pointer steps, below), or use a form with a head immediate address (`st`, §21).
  Separate `lde`/`ldi`/`rimm` bundles were 22% of the 15.9K build's bundles and about 9%
  of the 8.4K one's.
- **Count macro sites, not macro size.** Before inlining a macro, multiply its syllables by
  its call sites. Past a few hundred syllables in total, share one copy and
  enter it with `call` (one syllable, chapter 9). A shared routine may call
  another: calls nest (§2205).
- **Fewer jumps and nop slots.** Every jump carries two slots; the 15.9K build had 590 jumps
  and 838 nops, the 8.4K one about 200 and 523. Fill the slots (§661), merge tests
  into the jump bundle (Test and jump in one bundle, below), and prefer straight-line code
  with selects (§1966, §497) for short conditionals.

`x17 play --profile N` prints P use (syllables across every pass against 32,768); the x17i's
debug sidecar gives each bundle's width and source line, so sum syllables per macro to find
what to cut.

### Measuring

Measure before changing anything. `x17 play --profile N` runs an `.x17i` over a packet file
and prints, for the decoder pass only (init passes are not counted):

- total bundles, the configure run's share (945's arming), the mean and the worst packet, and
  the five heaviest packets;
- P memory use: syllables placed across every pass against 32,768, and the highest row;
- bundles **by function** (each label not starting with `__`, up to the next one) and **by
  block** (every label, so assembler-made loop heads in macros count separately), hottest
  first;
- the hottest bundles with file:line, source text and the macro they came from.

Labels and lines come from the assembler's sidecar (`<name>.json` next to the `.x17i`, or `--debug FILE`); without
one only the bundle table prints, as disassembly. A block runs from its label to the next
label, so a block's count can include straight code after its loop; read the bundle table to
see where the loop ends. `x17 run --profile N` gives the bundle table for a single `.sm` file.

To find what a build changed, profile it and the build before it over the same packets with
their sidecars moved away (copy each `.x17i` to a directory without its `.json`). The bundle
table then shows disassembly, so the encodings that only one build runs are its diff, whatever
labels and macros moved.

`x17 play --slots N` ranks where bundles could go away. It runs each q's first three passes
again with every register perturbed in turn, which gives what the bundle reads and writes,
and it counts which bundle follows which. It lists:

- **measured rules**: nops outside delay slots (§659-§662, §666), except a nop between a
  bundle that writes a register and one that reads it, which may be spacing for a writer whose
  latency is unmeasured; empty delay slots that the
  bundles just before the jump can fill, as long as each mover keeps its order and passes no
  bundle that reads, writes or overwrites what it touches (§83, §94, §661); and A or e steps
  that a neighbouring store, x17 load, x03 or x02 can carry as its side write (§345, §349,
  §429, §658, §660); and an alu or x18.and / x18.or next to an x02.vc whose third slot is
  free, which the slot can run (§1165); x02.vs, x02.ainc, x02.agu and x02.aa count as hosts
  too (§1167). The report also ranks the empty third slots, and lists any bundle whose multiply
  reads the register its own X read loads and any x02 X store from s0;
- **independent neighbours**: pairs where the later bundle reads nothing the earlier one
  writes, since a bundle reads before it writes (§47, §491). A chain is paired off in order. Most
  of these combinations have no measured template, so the figure is a ceiling;
- **kept apart**: neighbours with the register or memory word that blocks them.

Each line names the q, the label it falls under and the instruction. A per-block table
follows. The probes undo their stores, so the run's output is unchanged. `--slots` and
`--trace` cannot be used together.

Bundle counts are not time (chapter 6, §1117). To profile on silicon, sample +0xC10 while the
program plays: it reads 0 when idle and 0x10000 | q while running (a self-jump at q 0x1234 reads
0x11234..0x11236, the jump and its two slots). About 4000 samples at ~74 a second give each q's
share of busy time. The busy fraction agreed with the engine-time counter to within about 1 ms per
packet. Map the samples to source with the sidecar, as the emulator's profile does, and set each
region's time share against its bundle share: where the two disagree, the time share is the one to
optimise.

Order of work from §1117's profile: stream-read code first (about 26% of time for 15% of bundles:
try the one-bundle `x16.getb` against the software reader, and drop any padding nop that a measured
latency does not require), then load/store/pack code (about 31% of time: remove packing and copy
steps the data layout does not need), and transform and window loops last (about 7% of time for 28%
of bundles). Re-measure every change on silicon, as time per packet from the engine-time counter
plus +0xC10 shares, since the emulator's bundle count can move the wrong way.

### Idioms

Each is measured unless it says otherwise.

#### Delay slots and order

- **No padding.** Loads, A steps, alu results feeding branches and back-to-back multiplies all
  need no gap (§659-§662, §666). Every nop in a program should be a delay slot nobody could
  fill.
- **Fill both delay slots** (§661). Work from the fall-through path goes there when the taken
  path does not read what it writes; a loop's first bundles go there when the back edge jumps
  past them.
- **Break serial chains.** A run where each bundle reads what the one before wrote costs one
  bundle per link, however wide the bundles are. Results need no gap (§659-§662, §666) and a
  bundle's slots read before any writes (§47, §491), so a second chain that is independent of
  the first (the next pass's address work, the other channel, the other half of a butterfly)
  can share every bundle: each link then carries one operation of each chain, and an x02's free
  third slot takes a third. `x17 play --slots` lists the links under "kept apart", with the
  register that holds each pair apart.
- **Software pipelining.** Load the operands of pass i + 1 in the bundles that compute pass i:
  the read latency is zero (§659) but the slot is otherwise idle. The x03 tap (§671) is this
  pattern built into one form.
- **Measured forms only.** A fit on small operands can hide a different rule: x18 min/max
  matched a signed compare on every pair §644 measured, and a sweep over the extremes showed
  otherwise (§951). Before leaning on a form in a hot loop, sweep it over the extremes of
  its operands: 0, ±1, the 16-bit and 24-bit limits, and both operand orders.

#### Loops and jumps

- **Counted loop.** x03 with w2[28] = 1 is a jr by sext(w1[28:18]) on p<w5[17:14]>, any k:
  w2[27] = 1 jumps if set, 0 if clear; w2[31:29] is ignored (§394, §679). p0 reads 1, so k = 0
  with w2[27] = 1 always jumps (§682). w2[28:27] = 01 jumps unconditionally (§329, §679). Both delay slots run on every pass (§680). With
  w2[28] = 1 the e counter e<2*w4[2:0] + w3[31]> <- e<w3[26:23]> - 1 also writes
  p3 <- (e > 0, signed 16) after the jump has read p (§675). So an offset-0 jump on p3 is a
  counted loop of three bundles (the x03 and its two slots): preset e = N - 1 and p3 = 1 for N
  passes (N >= 2), leaving p3 = 0 and e = -1. The x03's X store steps its A every pass, ending
  at A + N. Measured on mode-0 store rows. On the x03 tap row the jump works with a nonzero
  offset, all three forms, but its counter does not count (§682, §1216): it writes p<w2[16:13]> <- 1
  and e <- 0 every pass, so a jump to itself there never ends. A counted tap loop must be a jump
  over a longer body, or unrolled. A halt in
  a taken jump's delay slot still lets the target bundle run once before the stop (§681).
- **Longer loops.** For a body of more than three bundles, a pcond on A against R plus a jmp whose two slots do work (§662) costs
  about one bundle a pass. Unroll when the body is short. A MAC row with w2[31:29] = 011 runs once and then hangs (§673): x17
  refuses it.
- **Bottom-tested loops.** Put the test and the back edge at the bottom, one jump per pass,
  with its slots filled. Guard a loop that may run zero times with one jump before it, not a
  test inside: x10's class-100 jump (§948) also runs its ALU slot, so the guard can carry
  the first step of the loop's setup.
- **Test and jump in one bundle.** x00 and x01 test p<c> in the jump bundle itself, beside
  their ALU and store slots (§772, §881, §946); x04 has the same codes in w2[31:27] and tests
  p<w1[6:3]> (§940, §1856).
  A separate ptst then jmp costs a bundle more per pass.
- **No computed jumps.** Every measured jump takes an immediate target: x00/x01 control
  relative and absolute (§230, §575), 0x04 (§304), §301/§302, and jmp/jmp-if (§661). None takes
  its target from a register or memory. Share code through absolute-jump dispatch, counted
  repeats and predicated jumps.

#### Memory and pointers

- **Free pointer steps.** Stores (x17.styi, §658) and x17ld loads (§429) post-increment an e; x03
  counts an e down (§349); x02 steps an A (§660). Each replaces an x18.eagu or aset bundle.
- **Free wraps.** agu_xr's wrap-once modulo (chapter 8, §566-§568) wraps a ring or window pointer
  inside the step it already takes, instead of an x17.mve or x18.eagu bundle per wrap. Each step
  must move by less than M, and the step must use fn 6..11 (§963, §964). Measured on x02's A
  slot and R slot and x16alu's R slot.
- **s0 is not a zero source for stores (§709, §1175).** `stx An, s0` and an x02 X store
  whose data field names s0 both store the xd latch's bits 15:0 << 8 (§1176): the last X word
  read, shifted. The latch survives from one run to the next until a reset (0 after one), so the
  stored word can come from an earlier run. With an X read in the bundle right before, the store
  writes 0; from two bundles on, it writes that read's word. A program that used one went wrong
  on silicon, and was bit-exact once that store took a register holding 0. x17 models the latch,
  and `x17 play --slots` lists every such store that runs. To zero memory, store a register
  cleared by `ldi #0` or an ALU result. As a destination, s0 drops writes:
  `x03.tap0 sL, #n, s0, s0, s0` is a pure X load and step.
  A Y store does the same (§2106, kit 735), cut to 16 bits. The bundle right before decides what either store writes
  (§2107, kit 736): after `alu`, `lde`, `lda`, `ptst`, `plog`, `stk` and some two- to four-syllable classes, the latch; after
  the others, whatever that bundle sent to s0, and 0 if nothing. A result sent to s0 lasts one bundle: a store right after
  `rli R1, s0, #0x540` writes 0x540. x17 models the latch, those immediates and the 0, and refuses the store after a bundle that may have
  sent a result, or one not measured.
  After `rimm R5, #0x1234` one kit read 0x003400 (§1205) and another 0 (§2107): x17 refuses it.
- **Latches at entry.** One X read latch (xd) serves x03 and x18; the latest read sets it,
  stores do not, and it carries from the previous run (§690). yd starts each run at a value
  the program did not set. Read before relying on either.

#### Several operations in one bundle

- **Packed bundles that are measured** (§155, §183, §185, §347-§350, §513, §174, §203):
  - x02: X read, multiply, second product, third-slot ALU, A step, and an optional X store
    (x02.vs: the multiply and low product run beside the store, §1166);
    a one-syllable alu (adder codes, sub, asr, asrrs, clear) or an x18.and / x18.or beside an
    x02.vc goes into its free third slot, reading before the products write (§1165), and the
    same holds in x02.vs, x02.ainc, x02.agu and x02.aa beside their own store or step (§1167);
  - x03: X read, multiply, accumulate, A copy, e counter, and a Y store;
  - x18 class 111: Y load, negate, e step and MAC;
  - x03 one-bundle tap (§671, §672): s <- X:[A], A <- A + 1 and {hi:lo} += 2 s b. The read
    lands after the multiply has taken its operands, so each bundle multiplies the value the
    previous bundle loaded: prime the register first, and the last bundle's load is a dummy.
    Measured with one stepping pointer and a fixed second operand.
  Other combinations are unmeasured.
- **Free e load.** 0x19 class 100 writes an AGU10 value, #h[26:11] with functions 8 and 10, to e<{w1[2:0], h[31]}> beside
  its ALU and X load (§1970).
- **Free R load.** x18 class 011 with w3[3] = 1 writes #head[20:5] to R<w3[10:7]> beside its
  ALU slot (§688), and to the A dest (§849); an immediate of 0 clears it. Load mux 000 puts
  the complement of the slot's p condition in s<head[24:21]> (§850).
- **Constants.** ldi is 16 bits, sign-extended: 0xFFFF costs ldi plus two adds, or a mask. Load loop constants once, before the
  loop, and from the free 16-bit immediate several forms carry in head[20:5] beside their main work (§130, §930, §933, §935, and the
  free e and R loads below), not with an ldi or lde of their own.

#### Products and sums

- **Running MAC.** Mode 5 computes acc = hi * 2^24 + lo + 2ab, lo unsigned, and returns lo' = acc mod 2^24. With rounding
  off, hi' = floor(acc / 2^24), so feeding (hi', lo') back is an exact running sum: one bundle per tap, rounded once at the end.
  - Two forms are measured: x18 class 111 as `x18.macf` (§665, §668) and x03 mode 5 with w1[15] = 0 (§670). Both take 24-bit signed
    a and b into a 48-bit acc (§701), saturating at both ends to {0x7FFFFF, 0xFFFFFF} and {0x800000, 0} (§702).
  - `x18.mac` (w3[8] = 1) is macf's sum with 2^23 added for hi, then saturated (§1217), so a rounded chain needs no rounding
    bundle. The x03 rounded row (w1[15] = 1) is measured at 16-bit operands only.
  - Zero hi and lo with a register cleared by `ldi #0`, not with s0: added, s0 gives what the bundle before sent to it
    (§1213, §2192). As an alu source s0 reads 0.
  - x18 chains of 4 or more wedged after the program's stores, values intact; x03 did not, so prefer x03 for long sums.
  - The sum is the named pair, nothing hidden: taps that rotate through several pairs keep each one an exact, independent sum
    (§798). So one loaded operand can feed several sums, one tap each: four sums sharing x[k] cost 1.25 bundles a product, with an
    x02 load every four taps.
- **One-bundle taps.** `x03.tap sL, #n, sB, sHi, sLo`: sL <- X:[An] after the multiply reads sL, An += 1, {sHi:sLo} += 2 sL sB.
  - Each bundle multiplies the value the one before it loaded (§671, §672): prime sL first, or run one tap before the loop, whose
    MAC is 0 * 0. The last load is a dummy.
  - `x03.tap0`, the same word in mode 4, writes {sHi:sLo} <- 2 sL sB (§702): use it as the first tap.
  - The Y-side twin is `x18.ytap sL, eN, sB, sHi, sLo` (§703); its Y load zero-extends (§705).
  - No bundle reads both an X and a Y operand (§703), so a tap with two stepping pointers takes two (§705): `x19.ld sB, #k, eN, #2`
    then `x03.tap`, or an x02 X load with an A step then `x18.ytap`. A separate load feeds the very next MAC.
  - Keep x19.ld's w1[20] and w1[5] clear: set, they write the tap's A pointer and grow the e step on each later load (§790,
    §791, §793).
  - Pure x03.tap chains with one or two X pointers are exact (§791, §792), and so are both pairs over 32 taps (§705, §794).
- **A tap plus an ALU op in one bundle (§1238).** The x03 tap also runs the head's ALU slot:
  OR x03.alu's head fields (dest head[18:15], a head[14:11], b head[29:26], op head[10:5], the
  same op table) into an `x03.tap` word, and s<dest> <- op(a, b) lands beside the tap, both
  reading before either writes; written `x03.tapalu sL, #n, sB, sHi, sLo, sD, sA, sB2, #op`.
  x03.xst's enable on the tap row stores nothing. `x03.tapjrc sL, #n, sB, sHi, sLo, p, #sense,
  target, p_side, e_side` is the tap with x03.jrc's jump (§682); its side writes p_side <- 1 and
  e_side <- 0 land every pass (§1216), so point them at registers the loop does not use.
- **A product plus a MAC in one bundle (§1238).** `x00.mac` modes 4-7 take full 24-bit signed
  operands. With X = (s<x_s> << 24) + x_lo, the MAC dest gets the low 24 bits of 2ab (mode 4),
  X + 2ab (5), 2ab - X (6) or X - 2ab (7), and the multiply dest gets s<x_s> + round(ab / 2^23)
  (mode 4: round(ab / 2^23) alone; 6: the product minus s<x_s>; 7: s<x_s> minus it). Mode 3's
  low half is x_lo. Older 16-bit readings of this low half (§755) were a Y store's low 16 bits.
  The bundle has no X load or pointer step: feed it from an
  x02 or x03 load.
- **Floor division on the multiply (§145, §185).** With w1[17] = 1 the x02 multiply returns
  floor(a b / 2^24), so b = 2^(24 - k) gives floor(a / 2^k) in the multiply slot. That leaves
  the third slot free for another op on the same value (a mask of the low k bits, say), where
  both would otherwise need it. Keep b below 2^23, or mark it unsigned (w1[15] = 0), so it is
  not read as negative.
  x03's X store writes all 24 bits of s, so a counted loop copies 24-bit words.
- **Masks.** Every low product is 24 bits (§655, §657, §663): x18.and when 16 are wanted.
  x18.or and x18.and are plain 24-bit bitwise ops over signed operands (§952).

#### Choosing and comparing

- **Selects without branches.** The steered ALU codes choose by a predicate in any unit that names one (§1966); the x01 slot's
  m = 7 gives the lesser of b and i (§2179). `psel` is a 24-bit select, s <- p ? a op b : b, with op from
  the x16 ALU table (add measured) and p's sense set by S[21]; its head write,
  s<head[24:21]> <- #head[20:5] or 0, runs in the same bundle (§497, §531, §607, §608).
- **24-bit logic, min/max and abs (§708).** `x18.or` (class 011) and `x18.una sD, sA, #7, R0, s0` =
  |a| over 24 bits. `x18.min` and `x18.max` do **not** compare a with b (§951): min gives
  a when a < 0 and max gives a when a > 0, otherwise b. With b = s0 that is a one-bundle
  clamp at 0 (max: relu); never use the pair to clamp against another bound, since
  min(0, 0x7FFF) = 0x7FFF. abs wraps at -2^23:
  abs(0x800000) = 0x800000, so a max|v| scan must treat 0x800000 as the largest magnitude.
  The clamp at 0 also fits one syllable: `alu.m` code 0x28 with m = 5 and #0 is max(0, b),
  and with #n it is max(n, b) (§870, §871). Code 0x2B with m = 1 and #0 is the unsigned
  24-bit min of a and b (§870). Each saves three syllables of P over the x18 form.
- **Count leading bits in one bundle.** The x01 slot's xori code with m = w5[29:27] = 5 gives
  s <- norm(b), the redundant sign bits at 24 bits: norm(0x100) = 14, norm(-0x100) = 15,
  norm(0x7FFF) = 8, norm(0) = 24, norm(-1) = 23, norm(-2) = 22 (§502, §666, §669). A run of
  k >= 1 leading ones gives norm = k - 1; test the sign first for k = 0. The result is ready for
  the next bundle. Use the clean word with both of §669's side writes cleared; it still steps A5
  by 2 (§1223):
  `28001381 00000580 280000e0 000280a0 00040002 28200900 00300090` = s9 <- norm(s8), written
  `x01.norm s9, s8`. Its m = 7 sibling is `x01.selneg sD, sB, #i` = b < 0 ? b : i.

#### Reading the stream

- **Huffman codes and unary prefixes in one instruction.** `alu.m` code 0x22 decodes a whole table-driven symbol (m 1 #3) or counts
  a unary prefix (m 3 #3): see Bit reads and Huffman codes in the ALU, chapter 11. A symbol costs 3k + 4 bundle times for k table
  steps (§2088) and a unary read of L bits, up to 7, costs L + 2 (§2089), but either is one syllable of P, and neither needs the
  test and jump of a bit-by-bit loop. x17 counts each as one bundle, so take these costs from here, not from the profile.
- **Few, wide reads.** Read a wider field once and split it with shifts, rather than narrow fields one at a time. A plain read or
  an `x16.getb` (§783) takes one bundle, up to 16 bits. Peek with m 2 #1 (§2086) when the next field's width depends on the bits.

## 11. Host interface

Offsets are from the sm1 block's MMIO base.

- **Ownership lock +0x100C.** While the engine holds it, SRAM reads return a per-boot sentinel and
  host writes don't land. Writing 0 releases it (§13). After a run, uploads don't land until the
  driver's release sequence.
- **Load.** The ARM copies the images in with plain CPU stores, in two passes. Pass 1 is data plus
  a 10-14-row stub at row 0; pass 2 is the main program at row 0x40 (§1, §2). How pass 2 is
  entered is undefined. Test programs enter at q 0 (§45).
- **Arm order:** +0x988, +0x98C, +0x118, +0xA8C.
- **Input:** a DMA descriptor chain at +0x100 feeds a stream port that is not visible in SRAM
  (§82). The program reads it as a bit stream:
  - `ld0e.sen #addr, #n` with s12 = 1 and s14 = 4 enables it (its low bits are the
    switches below). Until then reads give 0 and consume nothing (§783). It is a write to control register 1: ALU code 0x22 under
    m 2, # 2 writes s<b> to control register s<a>, and under m 3, # 2 reads it (§1969).
  - `x16.getb #k, #n` loads A<2k+1> with the next n+1 bits (1 to 13), MSB first, right-aligned.
    Each read continues where the last stopped within a packet (§783). The input is one
    queue: what a packet leaves unread comes before the next one's bytes, and a byte skip can run into them (§2079;
    an engine reset empties it, which is what §1173 measured). A read already waiting past the end takes the new bytes
    (§784). So a program that wants each packet from its byte 0 skips the last one's rest.
  - The x16 pair 10a6a416 02504501 60002000 and 18952416 03304501 60002000 reads S1[23:20] + 1 bits,
    6 into s2 and 4 into s3, beside its e load (§1355, §1813).
  - The channel takes descriptors ahead of the program's reads (§1864, 7G): with a list of 100 and 300 bytes, +0x100
    already held the second right after the write, with +0x114 = 4; it still did after 50 bytes read, and was 0 after
    250. So it buffers at least 150 bytes. +0x114 follows the list, not the bytes unread: 0 once the list is
    taken. The buffer's size is open.
  - A read with too few bits left stops the program at that read: +0xA98 = 0x04C00206, +0xC10 =
    0x10000 | the read's q. Arming the next packet resumes it, with no feed answer (§784).
- **Output:** a two-slot ring in Y, filled alternately per packet (§785):
  - slot k's samples at Y:0x80 + 0x800k, up to 2048 16-bit units;
  - slot k's entry: Y:2k+5 = 1 (owned), Y:2k+6 = length in units;
  - then Y:0xFD94 bit 0 = 1, and the stop with bit 2.
  - A slot is reused only once its owned word is 0; the host releases it by writing 0 there.
    With both slots owned, the program writes Y:0xFD95 = 0x21 and stops in the bit-12 feed
    wait (+0xA98 = 0x04801202), the descriptor still queued (+0x114 = 4) (§797). Whether
    releasing a slot and arming then resumes that program is unmeasured; a feed into that wait
    is not a §784 read wait, and x17 keeps the unread bits there (unmeasured).
  - A slot's length is that frame's samples times its own channel count: a mono frame stays
    mono, and an MPEG-2 frame is half an MPEG-1 one (§797).
- **Status, +0xA98:**
  - bit 2: completion, set by the program (§13). It raises VIC line 18; acknowledge with +0xC48 <- 4.
  - bit 26: running (§16).
  - bit 1: a continuing x17 ran (§98).
  - bit 12: feed wait, answered with +0x804 = 1 and +0x858 = 1 (§82).
- **+0xC10:** bit 16 = running, [15:0] = the q pc; 0 when idle. Readable while a program runs, so
  sampling it profiles a running program (§1117; chapter 10, Measuring). Bits 14-15 seen during
  stalls are undefined (§18, §35, §73).
- **Do not touch +0x1004.** It is a driver scratch flag; poking it dropped the unit off USB (§331).

### Bit reads and Huffman codes in the ALU

ALU functions 0x20 and 0x22 can work on the stream instead of a register. Like `x16.getb`, they
need the stream enabled, take bits MSB first, and wait when the packet runs out.

| Form | Does | Evidence |
|---|---|---|
| `alu.m sD, s0, s0, #0x20, #0x0, #n` | sD <- the next n + 1 bits, right-aligned | §1729 |
| `alu.m sD, sT, s0, #0x22, #0x1, #0x3` | sD <- one variable-length symbol, by the table at X:[sT] | §1727 |
| `alu.m s0, sA, s0, #0x22, #0x0, #0x1` | skips sA bits, 0 to 16 | §1829 |
| `alu.m s0, sA, s0, #0x22, #0x0, #0x2`, or `#0x1, #0x2` | skips sA bytes, unsigned, and keeps them in the history buffer; past the end the next read waits, and so does reading the position | §1829, §1987, §2077, §2136 |
| `alu.m s0, sA, s0, #0x22, #0x6, #0x1` | goes back to the first bit of the current byte, then puts the history buffer's last sA bytes in front of it | §2077, §2094 |
| `alu.m sD, s0, s0, #0x22, #0x1, #0x0` | sD <- the error flags, below | §2077, §2087 |
| `alu.m s0, sA, s0, #0x22, #0x3, #0x0` | clears the error flags sA names | §2138 |
| `alu.m s0, s0, s0, #0x22, #0x7, #0x1` | goes back to the first bit of the current byte, and counts the position from there | §1829, §2080 |
| `alu.m sD, sA, s0, #0x22, #0x2, #0x1` | sD <- the next sA bits, 0 to 16, left in the stream | §2086 |
| `alu.m sD, sA, s0, #0x22, #0x4, #0x1` | the sA bits 16 further on, 0 to 8, left in the stream | §2086 |
| `alu.m s0, sA, sB, #0x22, #0x2, #0x2` | control register sA <- sB | §1969 |
| `alu.m sD, sA, s0, #0x22, #0x3, #0x2` | sD <- control register sA | §1984 |
| `alu.m sD, sA, sB, #0x22, #0x3, #0x3` | unary code: takes bits up to and with the first one equal to sB's bit 0, at most sA, and gives how many | §2072 |
| `alu.m sD, s0, s0, #0x20, #0x2, #n` | the next n + 1 bits, left in the stream | §2060 |
| `alu.m sD, s0, s0, #0x20, #0x4, #n` | the n + 1 bits 16 further on, left in the stream; n up to 7 | §2074 |
| `alu.m sD, s0, s0, #0x22, #0x6, #0x0` | sD <- the bits taken so far, 16 bits wide, without the bytes skipped | §1829, §2080 |

For the decode, sD and sT are any of s1 to s15 and sD is ready for the next bundle. Decodes can
follow each other with no gap, and sT keeps its value unless it is sD too (§1828).

**The control registers (§2090 to §2093).** Only the low five bits of sA name one.

| Register | Holds |
|---|---|
| 0 | the error flags 1 to 0x20; write 0 to clear them |
| 1 | three switches: 4 the stream, 2 LSB-first reading, 1 the bit limit |
| 2, 3 | where the history buffer starts in X, and its size in bytes |
| 4 | the bits left to read, the low 16 of the count |
| 5 | the count's high 8 |

**LSB first (§2093).** Write 6 to register 1 for a format that fills each byte from its low bit, as Deflate and Vorbis do. The first
bit read is then a value's lowest, for plain reads, peeks, unary codes and each step of a symbol. Choose the order when you
first switch the stream on: after a later change, the 64 bits the chip already holds stay in the old order (§2141).

**Counting and limiting bits (§1985, §2091).** The count in registers 5 and 4 goes down with every bit read or skipped, and on
through 0: write a block's length there, and it reads what is left of it. Byte skips and going back to the byte's first bit do not count.
With 1 set in register 1 (write 5, or 7), a read, peek or skip of more bits than are left gives 0, moves nothing and sets error flag
1, so a damaged block can't run into the next. Write the count first: it starts at 0. To go on, write 0 to register 0 and a new count.
A host can switch the limit on as well, so a program that doesn't want one should not count on register 1 alone.

**Bytes from an earlier packet (§2077, §2078).** The engine has a history buffer for formats whose frames reach back into
the ones before, like MP3's bit reservoir. Write its size in bytes to control register 3 (0x200 for MP3) and an X address to
register 2, before or after the enable. Then:

- At a packet's end, skip its unread bytes with a byte skip: they go into the buffer. Bytes a read takes don't.
- In the next packet, where the older bytes belong, put the last n back with 0x22 under m 6, # 1. Reads give those n bytes
  first, then the rest of the packet, and the position goes back by 8n (below 0 it wraps at 16 bits).
- A byte skip of 1 or more, or a second put back, drops what was put back and not read yet. Only the skip's own bytes, from
  the packet, go into the buffer. So a frame that ends inside the older bytes skips its whole main part.
- n over the size sets error flag 8 and changes nothing. n over what was skipped so far reads whatever the X words held.

How the bytes pack into X words is open; x17 keeps them outside X, 512 at most.

The ALU slot of a wide word works the stream the same way (§1986): 0x00 to 0x03, 0x0E, 0x11, 0x15 to 0x19. With no
destination it skips the bits it would have read.

The ALU slot of 0x17's S2 class 000 makes the same reads with an e count-down beside them, which makes a loop over a
run of symbols (§1737) or of values of s<S1[18:15]> bits (§1736).

**No way back** (§1829) past the current byte's first bit: a bit skip of 100, 1000 or any negative
count moves nothing, and a negative byte skip goes past the packet. Counts of 17 to 99
are unmeasured; x17 moves nothing for them. How the position counts after going back from past the
first byte's bits is unmeasured too.

**The code table** (§1727, §1828) holds two 12-bit entries per X word. Entries count from the
table's start, high half [23:12] first: entry 0 is word 0's high half, entry 1 its low half, entry 2
word 1's high half. Decoding starts at entry 0 and repeats one step:

- entry[1:0] = 0: a leaf. The symbol is entry[11:2] (0 to 1023), and the decode ends.
- otherwise take the next entry[1:0] bits (1 to 3) as v; the next entry is number entry[11:2] + v.

So a node's entries sit in a row from any entry, odd or even, below 1024. A code of up to three bits
costs one step, and a node's fan-out (2, 4 or 8) can differ per node.

- Example: codes 0, 100, 101, 110, 111 for symbols 5, 1, 2, 3, 4 are the five words
  `005014 016000 000004 00800C 010000`.
- A table that never reaches a leaf wedges the program, as a read past the packet does: point sT at
  a real table before the first decode (§1727).
- Signs and escapes are not part of the decode: read them after it.

**Size and depth.** A complete code of N symbols laid out this way took 0.7 to 0.81 N words of X for codes of 16 symbols
and more: MP3's 17 tables come to 1,059 words, AAC's 12 to 959. Take up to 3 bits a node, but no more than the node's
shortest code has left, and no entry is wasted. On real AAC and MP3 music a symbol takes 1.7 to 2.4 steps on average, and
fewer than 1 in 100 takes more than 5.

**What it costs (§2088).** A decode of k table steps takes 3k + 4 bundle times, so about 11 for a typical symbol, however many
bits a step takes. The whole engine waits: work placed after the decode hides none of it. A plain bit read or `x16.getb`
takes one bundle time like any other, and so does a peek (§2089). Through a whole
fresh packet the decodes cost the same; only 8-bit reads in every bundle run ahead of the feed, about one bundle time more
each. So give the commonest symbols one step, and read signs and escapes with plain reads.

A unary read that takes L bits costs L + 2 bundle times, 3 to 9 for L from 1 to 7, whether a bit or its limit ends it (§2089).
Peeks and bit skips take one like a plain read.

**The error flags (§2087, §2090)** gather until the program writes 0 to control register 0, which clears those up to 0x20, or
names them to `alu.m` code 0x22 under m 3, # 0 (§2138; measured on flag 1, the others inferred).

| Flag | Set by |
|---|---|
| 1 | a read past the bit limit; every read then gives 0 and the position stays |
| 4 | a peek wider than its limit, which gives 0 |
| 8 | more bytes put back than the history buffer holds |
| 0x20 | a read, peek or skip with the stream off, which gives 0 and moves nothing (§2092) |
| 0x80 | a write to control registers 6 to 21, which aren't there |
| 0x400 | a symbol cut short by the limit, a flag or the stream being off |
| 0x800 | a unary code cut short the same way |

`alu.m s0, sA, s0, #0x22, #0x2, #0x0` sets the flags of sA's low 12 bits itself. 0x10 stops the reads as 1 does.

Function 0x22 has 32 variants, m by the low two bits of # (§2086). There is none for signs or escapes: the ones not in the
table above do nothing seen, but for m 4 #0 with an odd sA, which stops the stream, and m 7 #2, which sets
a flag for sA = 2 to 6, or for sA[4:0] = 0 with an odd second operand (§2201). Leave both alone.

### Fixed by the engine, chosen by the host

Some limits belong to the silicon, and some are choices the host makes and could make differently
(Q39, Q40, Q41).

| Limit | Who sets it | Status |
|---|---|---|
| P, 32,768 syllables | the engine's: q0..0x3FFF are the SRAM's first 64 KB and q0x4000..0x7FFF its second, the same lane layout in each, so code past q0x3FFF shares the SRAM with X and Y (§1195). +0x988 keeps 15 bits. Fact 1184's runaway at q0x4000 was zeros there, not a missing window. Entries 0 and 1 of the table can move and restrict fetch (chapter 12). | measured |
| X and Y maps | the host: the descriptor table it writes at +0x938 (chapter 12). The mode number is the host's own label for a table, and a table the host writes itself takes effect (fact 1185). An engine reset keeps it (§1864). | measured |
| The SRAM behind P, X and Y | the engine: one 128 KB SRAM at 0x22020000. P's q0..0x3FFF are its first 64 KB, and the stock modes put X in the next 32 KB (4 bytes a word) and Y in the last 32 KB (2 bytes a word), where P's q0x4000..0x7FFF also lie (§1195). A table reaching past a space's own 32 KB wraps onto the others mod 128 KB (fact 1186); where each line lands is the table's choice (fact 1188, chapter 12) | measured |
| Output rate | the host: the engine writes samples into the Y ring; the host copies them to the I2S transmitter and sets the DAC clock for each track. No codec-table or parameter word carries a rate to the program. | measured: the host's rate chain takes 32, 44.1 and 48 kHz, and 48 kHz sound plays on silicon |
| Ring layout | the program: slots, slot size and the entry words (chapter 11, Output) are the program's to declare; the rate does not change them | measured (§785, fact 788) |

- **48 kHz.** A program writes 16-bit samples to its ring the same way at any rate. The host picks
  the transmitter and DAC rate from the stream's header, not from the engine. A 20 ms mono frame at
  48 kHz is 960 units, inside one 2048-unit slot (§785).
- **Host stores into Y between packets land.** The host already writes Y once per packet: it hands
  a slot back by writing 0 to the slot's owned word before the next arm, and without that write the
  program stalls once the ring is full (§785, §797). So a host can also leave a per-packet value in
  Y before each arm. Y:0xFD80..0xFDFF is mapped in every mode (chapter 12), and a host value at
  Y:0xFD86 reaches the program (§1188). A convention such as "the host stores
  the packet length in bytes at Y:0xFD86 before each arm" is a host choice, not a silicon rule.
- **The engine's own per-packet bit count.** In mode 3 the host writes, before every arm, the mode
  word +0x40C = 0x801 (13 bits; other modes write 0x100 once per track), then sets bit 16 of +0x420
  and writes the packet's length in bits to +0x428, in the 16-word block at +0x420..+0x45C (§1187,
  correcting §806's offsets; +0x988 is the entry syllable, §770). Neither value reaches the program:
  its registers and Y:0xFD80..0xFD8F read the same with and without them, and a 40-bit +0x428 does
  not stop a 128-bit stream read (§1188). The per-packet arm does not use it either (§1194): with
  +0x428 = 0, 40 or 128, all 16 one-byte reads of a 16-byte packet are served and the run
  completes.
- **A stream read past the queued bytes waits forever.** On a 5-byte packet the sixth one-byte read
  stalls: the program stays running, with no completion and no feed bit 12, until an engine reset
  (30 s measured, §1194). Nothing bounds a read but the bytes queued, so the program must learn the
  packet's length from the host (Y:0xFD86 below, or in the stream itself) and never read past it.
- **The +0x420 block is inert.** The host writes it only when +0x400 & 3 = 1. On silicon
  +0x400..+0x45C read 0 and ignore writes when idle or after a reset; writing 1 to +0x400 mid-run
  latches 2 there until reset and moves +0x404 from 0x100 to 0x140. +0x420 never reads back
  non-zero (§1194).
- **Host Y before the arm reaches the program.** A value the host writes to Y:0xFD86 before the arm
  is what the program's load of Y:0xFD86 reads (§1188).

The codec-side contract (parameter block, input stream, output ring) is in `src/host.zig`.

## 12. Memory modes

The program does not see a fixed memory. Before it loads a codec's program, the host writes an
18-word **descriptor table** at +0x938 + 4i (one word per entry i), and the engine takes from it
which X and Y addresses exist. The host builds that table from a **codec mode**, a small number
it picks per stream format. The mode number itself never reaches the engine: only the table does.

### The descriptor word

| Bits | Field | Meaning |
|---|---|---|
| 31 | a | 1: the entry is live (with c = 0) |
| 30 | b | cell width: 1 = 2 bytes, 0 = 4 bytes |
| 29 | c | 1: the entry is off |
| 28:18 | base | in 0x100-byte units from the SRAM's start (host 0x22020000) |
| 17:9 | last | last block, inclusive |
| 8:0 | first | first block |

A block is 0x80 addresses, so an entry covers `first*0x80 .. (last+1)*0x80 - 1`, and address `a`
lives at SRAM offset `0x100 * base + width * a`, mod 128 KB (§960, §1188). Every mode's words
follow that rule; entry 12's base of 4 is what puts Y:0xFD80 at 0x2203FF00.

| Entries | Map | Status |
|---|---|---|
| 0, 1 | P | windows on fetch, the same word (§1195, below) |
| 2..9 | X | any of them maps X (§1188: entries 4..9 measured with one word) |
| 10..17 | Y | any of them maps Y (§1188: entries 13..17 likewise) |

An address two live entries of its space cover stores nowhere and reads 0 (§1188): a wide entry 10
over the parameter block's block 0x1FB hides Y:0xFD80..0xFDFF from entry 12.

### The four modes

The host picks mode 0 for one stream format and mode 1 for another (measured by watching the
host on tracks of each format). Modes 3 and 5 are not identified.

| Mode | X | 16-bit Y | Y window (32-bit) | Table words 2 / 3 / 10 / 11 |
|---|---|---|---|---|
| 0 | 0..0x1BFF | 0..0x2E7F | 0x2E80..0x2EFF | 84006E00 / 0 / C600B800 / 848CBA5D |
| 1 | 0..0x11FF | 0..0x177F | 0x1780..0x187F | 84004600 / 0 / C6005C00 / 8544602F |
| 3 | 0..0x20FF (entries 2 and 3) | 0..0x227F | 0x2400..0x267F | 84007E00 / 85808240 / C6008800 / 84D49848 |
| 5 | 0..0x37F | 0..0x15FF | 0x2000..0x20FF | 84000C00 / 0 / C6005600 / 84B08240 |

Every mode adds entry 12 (C013F7FB): Y:0xFD80..0xFDFF. Modes 0 and 1's entries 2, 10 and 11
were read off the engine after the host configured it, and mode 3's table was read live
(fact 960). The maps of modes 0, 1 and 3 are measured by store and read-back (facts 960, 961).
Mode 5's words are decoded from the host's setup only, and its map is unmeasured.

### Tables of the host's own

The modes are conventions, not engine states. Fact 1185: after a mode-0 configure, the host wrote
entry 10 = C600DE00 (16-bit Y blocks 0..0x6F) and entry 11 = 0, then armed. Stores to Y:0x2F00 and
Y:0x2F10, which mode 0 drops, landed. A codec can therefore be given the map it needs, up to the
SRAM behind X and Y (chapter 11), if its host writes that table before the arm.

### How far a table reaches

One 128 KB SRAM holds P, X and Y (fact 1186):

    host address of X:a = 0x22020000 + ((0x10000 + 4a) mod 0x20000)
    host address of Y:a = 0x22020000 + ((0x18000 + 2a) mod 0x20000)

The last-block field reaches block 0x1FF (address 0xFFFF), and the table only decides which addresses
a program may touch. With entry 10 = C600FE00 (blocks 0..0x7E) Y runs to 0x3F7F, the top below the
parameter block's halfwords. With blocks 0..0x1FF, Y:0x4000..0xBFFF are P's lanes (Y:0x4000 is lane 0,
row 0, so a store there overwrites q0) and Y:0xC000..0xFFFF are X's cells, low half first. X past
0x1FFF reaches Y's cells (X:0x2000 is Y:0 and Y:1), then P, then wraps (X:0x8100 is X:0x100).

- **Spare P is data.** A program shorter than 16K syllables leaves the top rows of each lane's first half unused.
  Lane n's rows R and up are Y:0x4000 + 0x2000n + 2R .. 0x4000 + 0x2000n + 0x1FFF, so a wide table turns
  them into Y. The program must keep its stores off its own rows.
- **Y:0xFD80..0xFDFF is entry 12's.** Entry 12 places it at 0x2203FF00, where entry 10's formula
  would put 0xFD80 at 0x22037B00. An entry 10 that also covers block 0x1FB makes those addresses
  doubly covered, and they store nowhere (§1188): keep wide tables below block 0x1FB.

### P windows

Entries 0 and 1 take the same descriptor word, read for fetch (§1195):

- **Stock: no live P entry.** With e0 = e1 = 0, as every mode leaves them, the engine fetches all of
  q0..0x7FFF where it lies.
- **A live entry (a = 1, c = 0) moves its blocks.** Blocks are 0x80 syllables, first..last. A q in
  them is fetched from q + 0x40 * base (0x100 * base P bytes at 4 a syllable), mod 0x8000; b is
  ignored. Bases 0x80, 0x100 and 0x180 run q0 from q0x2000, 0x4000 and 0x6000; 0x200 wraps back to
  q0. The base applies under the +0x98C and the +0x984 arm alike.
- **Live entries restrict fetch.** e0 and e1 union. Outside every live entry the fetch is undefined:
  the run sometimes ends and sometimes runs away. Under two of them the address drops and the
  program runs away. Read by this rule, fact 1188's words C003E1F0 (first block past last) and
  85808240 (blocks 0x40..0x41) stopped the program because q0 lay in no window.
- **a = 1 with c = 1** delivers nothing usable: the pc creeps some 18 syllables past the arm
  (0x40 to 0x49, 0x4B, 0x52), the block's stores never land, and the run never completes.
- **X data on P's lanes can go wrong at some alignments.** At divider 0, a loop that loads and
  stores X words placed in a lane's spare rows now and then left wrong words there. It depends on the
  lane and on where the loop starts, modulo 8 syllables. One in-place loop, 20,000 passes a run:

  | Data on | Loop starts at q mod 8 | Passes with a wrong word |
  |---|---|---|
  | lane 3 | 0 | 909 to 1024 (3 runs) |
  | lane 3 | 4 | 493 |
  | lane 1 | 0 | 76 |
  | lane 1 | 4 | 0 to 3 (3 runs) |
  | lanes 1 and 3 | the other six | 0 (1 run each) |
  | plain X | 0 | 0 (3 runs) |

  Another loop failed on lane 1 at 6 and, rarely, on lane 3 at 2, and not on lanes 0 and 2. So no
  alignment is safe for every loop. Most of the logged errors are one wrong bit. The values computed from the loads were right, so the store is
  the likely fault, not proven. Keep read-write X data off P's lanes.
- **Code in X and Y's SRAM.** q0x4000..0x7FFF lie at 0x22030000 + lane n at +0x4000n, row
  2(q/8) + q%2, as q0..0x3FFF do at 0x22020000. Under the stock table an arm at q0x4040 runs code
  the host wrote at 0x22030040.., mode 0's X:0x10 on. Data stores there rewrite code (§1191).

### Bytes and cells

A store writes min(cell, 3) bytes of its value, little-endian, and never byte 3 (§1191, §1192).
A Y read is 16 bits, sign-extended; an X read takes its cell's bytes.

| Cell | A store writes | A read gives |
|---|---|---|
| X, 4 bytes | bytes 0..2, the 24-bit value; byte 3 is never written | bytes 0..2 |
| X, 2 bytes (b set on an X entry) | bytes 0..1, the low 16 bits | the 2 bytes, zero-extended (0x8011 reads 0x008011) |
| Y, 4 bytes (a window) | bytes 0..2, byte 3 kept | bytes 0..1, sign-extended; bytes 2 and 3 are ignored |
| Y, 2 bytes | exactly its 2 bytes; the neighbours are untouched | the 2 bytes, sign-extended (0x8011 reads 0xFF8011) |

So where two lines share SRAM, a store through one shows through the other a byte at a time: an
X store of 0x123456 under a 2-byte Y line over the same bytes reads back through Y as 0x3456 and,
at the next address, 0x12 under whatever byte 3 held.

### Stores over code

A store into P's SRAM lands at once: the host reads the new syllable straight after (§1191). Whether
the program runs it depends on distance. The engine has already fetched up to 20 syllables past
the store's last syllable: a rewrite that close runs as the old code, and one 21 or more syllables
on runs new. The window counts syllables, not bundles (seven 3-syllable bundles, 21 syllables, see
the rewrite; six, 18, do not). Nothing measured makes such stores illegal; they are only late.

A taken jump refetches (§1192): a rewrite 10 syllables past the store runs new when a jump lands on
it, and so does one 9 syllables on reached by a jump back. A conditional jump not taken keeps the
fetched syllables, even one whose target lies elsewhere (§1193): the refetch follows the jump being
taken, not the jump bundle.

### What a program sees

- **Outside the map, a store is dropped and a load reads 0**, on X and Y alike (facts 960, 961). In
  mode 3, Y:0x2280, 0x23FF, 0x2680, 0x2D00, 0x2E00 and 0x2E80 read 0 after a store, while 0x227F,
  0x2400 and 0x267F read back; X:0x20FF reads back and 0x2100 reads 0. In mode 1, X:0x11FF reads
  back and 0x1200 reads 0.
- **A few Y addresses hang the engine when read (§2217)**: 0xFFC4, 0xFFC7, 0xFFCB, 0xFFCF and 0xFFD0. Their
  neighbours are harmless. Nothing completes until the host resets it. A pointer that runs down past Y:0 gets there, so check a loop's
  first address and its step when a program stops for no other reason.
- **Gaps are real.** Mode 3 has no Y between 0x2280 and 0x23FF. A program built for one mode and
  run in another fails silently: its state reads back as 0, not as a fault. Fact 959's branch was
  this: a loop bound kept at Y:0x2DA3 read 0 under mode 3.
- **The window is 32-bit cells.** A store into it keeps s[23:0], and a read into an s gives all 24 bits back, so a negative
  value keeps its sign there where the 16-bit cells lose it (§2062, inferred from a program that needs it); the host sees one 32-bit word per
  address (§656, mode 0). Through the DSP, mode 1's window round-trips 16-bit values like mode 0's
  (fact 961). How the host sees modes 1, 3 and 5's windows is unmeasured.
- **The parameter block and mailbox** (Y:0xFD80..0xFDFF) exist in every mode, so the host contract
  of chapter 11 does not depend on the mode.
- **Budget.** Pick the mode by the memory the codec needs: mode 1 is the tightest Y (0x1880 words
  with the window), mode 3 the largest X (0x2100 words), mode 5 almost no X (0x380 words).

### In x17

- x17 models the table, not the modes: X and Y go through the descriptor words with this
  chapter's rules (an address no live entry covers, or two entries cover, stores nowhere and
  reads 0). The four modes are presets of that table, and `x17 map --mode N` prints their lines.
- Under a table whose lines share SRAM, with each other or with P, x17 keeps the 128 KB SRAM byte
  by byte. A store writes its cell's bytes as above, and every other X / Y address and P syllable
  over those bytes sees them; a P rewrite runs once 21 syllables lie between it and the store, or
  a taken jump has refetched. A table with no shared bytes keeps each address's word on its own, which
  gives the same results faster.
- `.mode N` (N = 0, 1, 3 or 5) in an image source picks a preset; the image carries it as a
  kind-5 section. `.map` lines give a table of the source's own, in byuu's board format:

      .map x address=0000-1fff base=0x10000
      .map x address=2000-247f base=0x1d000
      .map y address=0000-25ff

  Keys: `address=LO-HI` (hex, whole 0x80-address blocks), `base=` (the SRAM offset of LO, a multiple
  of 0x100), `cells=2|4` (X defaults to 4, Y to 2), `entry=N` (X 2..9, Y 10..17). x17 numbers the
  entries it is not given, lowest free first, and places a line without a base: a Y line from
  address 0 at 0x18000, where the host keeps its ring; the rest first fit in free SRAM from 0x10000
  up, then from 0, past every lane's program rows. It adds the parameter block (entry 12, Y:0xFD80..
  0xFDFF at 0x1FF00) unless a line covers it. It refuses what no table can say (two lines over the
  same addresses, ranges off block edges, a line past the SRAM's end, more lines than entries) with
  E0032. Lines that share SRAM bytes, or land on the program's rows, are legal: x17 warns and keeps
  them. The image carries the 18 words as a kind-6 section; `x17 map` prints any x17i's, source's
  or mode's table as `.map` lines with their words and host ranges.
- `.xdata` and `.ydata` must sit in the map. `x17 play` runs under the x17i's table, or
  `--mode N` (default 0) for an image without one.
- Under a table, P is q0..0x7FFF through entries 0 and 1 as above. Past the x17i's program a run
  fetches what X and Y stores or the host left in those bytes, at once (the 21-syllable window is
  modelled for the program's own rows only). Where nothing was ever written it runs away past
  q0x3FFF (§1184) and ends below it (a test's short program). Outside every
  window the run fails with NoFetch, under two it runs away, and a = 1 with c = 1 ends it at the
  arm with no store and no completion. `.map p address=LO-HI [base=B] [entry=0|1]` writes a window: LO..HI
  in syllables, B the P byte offset (4 a syllable) LO is fetched from, 4*LO unless given. A pass
  whose entry no window covers, or two do, gets a warning.
- A pass may run to row 0x1FFF: rows 0x1000 on load into the SRAM's second half, over X and Y, and
  a map line there warns as it does over the first half's rows. Loading rows over X or Y replaces
  their words with the code's bytes; `.org ROW, skip` leaves the rows between unloaded, so far code
  can sit past the data without wiping it. Under a table, a never-written
  syllable past q0x3FFF runs away, as zeros do on silicon (§1184).

### Open

- How the host sees modes 1, 3 and 5's windows; mode 5's map is table-only.
- Mode numbers other than 0, 1, 3 and 5: the host leaves the table as its template, with no X
  entry and no parameter block. Undefined.

## 13. Instruction reference

`reference.md` is generated by `x17 doc` from `src/isa.toml`, `src/subforms.txt`,
`src/operands.txt` and the emulator handlers' notes. Each form lists its encoding, operand fields,
evidence and notes. CI fails when the file is stale (`x17 doc --check docs/sm1/reference.md`).
The notes are the lab's own and still carry some superseded wording; fixing a note fixes the
reference.

## 14. x17 as a device

x17 can stand in for the sm1 inside a machine emulator such as QEMU. The guest's driver keeps doing what it does on an
iPod: it writes registers, copies programs into the SRAM and takes the interrupt. x17 answers for the engine. This is
the same emulator as `x17 play`, without its model of the host: here the guest is the host.

`zig build lib -Doptimize=ReleaseFast` puts `libx17.a` and `x17.h` in `zig-out`. Without the option the library is a
debug build, many times slower. A Zig project can use the module "device" (`src/device.zig`) instead.

`examples/device.c` is a complete program: it loads `examples/device.sm`, sends it one packet and handles the
interrupt. Run it with `zig build example-device`. `x17.h` documents each call.

### Who owns what

| Part | Owner |
|---|---|
| The 128 KB SRAM at 0x22020000 | your emulator. x17 reads and writes your buffer directly and keeps no copy, so guest accesses need no hook. Don't change it while a call runs. |
| Registers | x17, for those listed in `x17.h`. Forward the guest's 32-bit accesses to `x17_read` and `x17_write`. |
| Other registers | your emulator. `x17_write` returns 0 for them and `x17_read` gives 0. |
| The descriptor chain at +0x100 | your emulator. Follow it through guest memory and pass the bytes it names to `x17_queue`. |
| The interrupt line | your emulator raises VIC line 18 from `x17_status.irq`, a level. |
| Time | your emulator decides how many bundles to run, and when. |

### One packet

1. **Set up.** The guest writes the descriptor table at +0x938 (chapter 12), copies its program into the SRAM and
   writes the entry to +0x988. None of it needs more than the forwarding above. With no live table entries, X and Y
   stores go nowhere.
2. **Queue.** When the guest writes the chain at +0x100, call `x17_queue` with its bytes, before the arm or after it.
3. **Arm.** A write to +0x98C starts the engine at the entry, and one to +0x984 at q 0 for an init pass. The write only
   starts it: the program runs in `x17_run`. An arm while the engine is busy does nothing.
4. **Run.** Call `x17_run` with a number of bundles, and again while the state is `X17_RUNNING`.
5. **Finish.** The state is `X17_IDLE` and `irq` is 1. The guest reads its results from the SRAM and writes 4 to
   +0xC48, which lowers the line.

A register write can change the line. After each one, `x17_run(d, 0, &st)` gives the new level without running anything.

### Slices and time

Run the engine from a timer in slices, so the guest's CPU gets its turn. A slice may end anywhere, even in a jump's
delay slots; the next goes on from there. A slice's bundles are its time over the time of one bundle:

- `X17_PS_PER_BUNDLE` is for the engine's fastest clock. The slower dividers take 37 ns a bundle and more
  (chapter 6), so use the rate of the clock your guest set.
- x17 counts bundles, not stalls. A variable-length decode or a unary read counts as one bundle and takes several times that on
  the chip (chapter 11), so a guest that measures the engine's speed sees it too fast.

To finish as early as possible instead, run large slices until the state changes. Keep a limit: a program that loops
for ever stays `X17_RUNNING`.

### States

| State | Means | Do |
|---|---|---|
| `X17_IDLE` | stopped, or never started | wait for an arm |
| `X17_RUNNING` | the slice ran out | call `x17_run` again |
| `X17_WAITING` | a read went past the packet's end | wait for the guest's next chain; `x17_queue` lets it go on |
| `X17_WEDGED` | x17 expects the chip to hang here too | show `reason` and `q`. Look at the program first |
| `X17_UNKNOWN` | x17 doesn't know what the chip does at `q` | show `reason` and `q`. The gap is in x17: please report the syllables there |

In the last three the guest sees a busy engine and no interrupt, as with a hung chip. `x17_reset` ends them; call it
where the guest resets the engine. It drops the queued bytes and keeps the registers, the table and the SRAM.

### What it leaves out

- **The debugger.** Its registers read 0.
- **Saving and restoring.** There is no call for it. The engine's registers outlive a run, so the SRAM alone isn't
  enough, even when idle.
- **The packet list's progress.** x17 takes all queued bytes at once and +0x114 always reads 0. On the chip it reads 4
  while a long list is taken in, and the input buffer has a size (chapter 11).
- **The ownership lock +0x100C** and the feed answer at +0x804 and +0x858 (chapter 11). They are your emulator's.
- **Stalls**, as above.

`zig build regress-device -Doptimize=ReleaseFast` plays the decoder regression set through the device, by registers and
SRAM bytes in slices of 997 bundles, and expects the same samples as `x17 play`.

## 15. Using the emulator

x17 runs programs without an iPod. This chapter says what a clean run proves, and which options find which mistakes.
Every flag is in `docs/cli.md`.

### What it does with a program

- `x17 run FILE.sm` runs one program from q0 to its halt and prints what it changed. It has no host: no packets, and
  memory starts empty.
- `x17 play` runs an image with a model of the host: init passes, then one run per packet (chapter 11).

Where nothing was measured it stops with `UnknownForm` and the pc; the few behaviours it infers are marked in the
reference. A bundle known to repeat for ever stops with `NeverEnds`. A refusal isn't proof that the word is bad, only that nobody has seen what it does. Use another form, or measure it.

### What a clean run doesn't prove

- **Timing.** x17 counts bundles. Rank hot spots on the chip (chapter 10, Measuring).
- **Leftovers.** On the chip nothing clears the registers, X, Y or P between programs. In x17 they start at 0 or
  unset, unless you ask otherwise.
- **The host.** `x17 play` models the packets and the output ring. Your firmware's own steps are not in it.

A program that passes here still needs a run on the iPod.

### Which option finds which mistake

| Symptom on the iPod | Try |
|---|---|
| Works after a reset, fails after another decoder | `x17 play --after OTHER.x17i=PACKETS`: starts on the memory, registers and P that image left |
| Wrong on the first packet only, or changes from boot to boot | `--poison 1`, then other seeds: the output must not change |
| The same, and you want the place | `--unset-list`: every read of a word nothing stored, with its q |
| Never completes | `x17 run` says when a halt never completes; for an image, `x17 play` stops with `NoStop`. Look at the two bundles after each halt (chapter 9, Halt after halt) |
| A loud click where a sum overflows | `--trace-sat`: some ALU codes saturate and others wrap (chapter 7) |
| Wrong samples from some point on | `--stop-at Q --dump FILE`, and `x17 patch --halt-at Q` for the same stop on the chip |

`--after` needs the other image to use the same `--len-y` as yours.

## 16. Testing a program

Test a program the way it runs: assemble it, give it its inputs, run it to its halt and compare every bit of the
result. `examples/unit-test` is a complete Zig project that does so, small enough to copy. Run it with `zig build test`
from its folder. In your own project, `zig fetch --save git+https://github.com/manz/x17#v0.1.0b2` adds x17, and its
modules "asm" and "emu" do the work:

```zig
const program = switch (try assembler.assembleFile(gpa, @embedFile("mix.sm"))) {
    .ok => |syllables| syllables,
    .err => return error.Assemble,
};
defer gpa.free(program);
try state.y_mem.put(gpa, 0x40, a);
try state.y_mem.put(gpa, 0x41, b);
_ = try emu.runFrom(gpa, state, program, 0, 1000);
try testing.expect(state.halted);
return state.getX(0x100) orelse error.NothingStored;
```

### What to check

- **That it halted.** `runFrom` also returns when the engine stops without completion, which hangs a host.
  `state.halted` tells them apart.
- **Exact results.** Compare with a reference written from the same integer steps, bit for bit. A tolerance hides a
  wrong rounding until it grows.
- **The edges of 24 bits.** Feed the largest and smallest values. An `alu` with code 0x10 (a - b) saturates on overflow, and
  a plain add (code 14) wraps (§1209, §1241).
- **Dirty starts.** `state.poisonWith(seed)` fills every register with junk and makes unset memory read as junk. The
  result must not change.
- **Unset reads.** Point `state.unset_reads` at an `emu.UnsetReads` and expect both counts to be 0.
- **Bit readers.** Compare the position after the read as well as the value: a wrong count shows only at the next read.
  Try a code that straddles a word, and the end of the packet.

### From a routine to an image

1. Test each routine alone, with inputs poked into memory.
2. Test the built image too, init passes included, with `x17 play` or the module "play". A table loaded at the wrong
   address doesn't show in a routine's test.
3. Play it after every other image your host loads, with `--after`.
4. Run it on the iPod, on the same packets, and compare the PCM.

The emulator is far slower than the chip, so whole-decoder tests take a while. Build with `-Doptimize=ReleaseFast`, and
split them into shards that run side by side. [sosumi](https://github.com/manz/sosumi) does all of this: see
`dsp/harness.zig`, `dsp/test_runner.zig` and `dsp/test`.

## Appendix A. Undefined behaviour

Programs must avoid all of these. The emulator refuses each one (`UnknownForm`, or `NeverEnds` for a bundle that
repeats for ever) rather than guessing.

- Head low5 0x1A-0x1F: the engine stops before the head issues, whatever bits 29-31 hold, so
  no length is observable (§1224).
- Ops 0-3 of the x16 ALU (they wedge).
- A jump issued while two others are in flight (§1591).
- A return beyond the calls of its run, calls more than six deep, and a call in another call's delay slots.
- How pass 2 is entered; mirrors and wrap at the top of each space.
- Whether the halt deadline counts words or cycles.
- A pass-1 (+0x984) arm after a yield (§1196): it wedges or completes by layout.
- Modulo modes outside agu_xr's wrap-once, and bit reversal outside x02's second A write (§1892).
- An x + r step whose 16-bit sum carries out of bit 15, such as A = 0x1B8B plus R = 0xFFFB:
  §962 measured only a sum that does not carry. x17 drops the carry.
- x16alu post-op cells outside the six measured (op, S1[15]) rows.
- Every bit a form's reference entry marks OPEN, and every bit it marks as a wedge gate.
- Power-on register values.
- X or Y outside the mode's map (chapter 12): stores drop and loads read 0, which a program must
  not use as a feature. Codec modes other than 0, 1, 3 and 5.

## Appendix B. Evidence

- `§N` / `fact N`: a numbered silicon measurement, kept in a private lab notebook; each entry
  holds the hypothesis, the probe, and the verdict.
- `own-*`: an x17 silicon gate. The program and its expected end state are in
  `src/silicon_gates.zig`, and `zig build test` replays them against the emulator.
- x99: the dirty side's harness that runs one bundle under canary presets.
