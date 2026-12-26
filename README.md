# x17

Part of [chikuma](https://chikuma.ringum.net/).

Assembler, emulator and test rig for **sm1**, the audio decode engine in the
iPod Classic 6G's Samsung S5L8702 SoC.  sm1 is an ARM-licensed block, not a Samsung
DSP core: its PrimeCell ID reads designer ARM, part 0x902, which OpenOCD's part
table names OptimoDE DESS, ARM's configurable VLIW data engine.

The closest public document I found is ARM's patent on AudioDE, an audio engine derived from
OptimoDE ([US 7,920,584](https://patents.google.com/patent/US7920584B2/en)).  It's more a map of
the blocks and what they can do: I found no instruction encodings in it or anywhere else.  The
encodings here were worked out from the programs in the iPod's firmware and from probe programs
run on the real chip (docs/sm1/handbook.md).
Rockbox calls the block sm1; the iPhone's drivers call it AMC.

`src/isa.toml` is the one source of truth:

- **Assembler** (`x17 asm`, `x17 image`): reads x17 source (`.sm`) and emits
  an image of init passes, the decoder and its host data.  isa.toml is
  embedded at compile time; a malformed table fails the build.
- **Emulator** (`x17 run`, `x17 play`): checked against the values
  read back from silicon probe runs, and run over a packet stream through a model of the host.
- **Test rig**: codec repos run their images through `x17 play` in CI and diff
  the PCM against a reference decode.

Codec authors write `.sm` files, commit them, and CI runs them.

## Using in CI

Downstream codec repos put `x17` on PATH with one composite action step:

```yaml
runs-on: ubuntu-26.04-arm
steps:
  - uses: manz/x17@v0.1.0b1
```

On a Linux (ARM64 or x64) or macOS (ARM64) runner pinned to a release tag, the
action downloads that release's binary. On any other runner, or at a branch
ref, it builds x17 from source with Zig (`zig-version`, default 0.17.0) and caches the
binary per OS, arch, ref and Zig version.

To release, set the version in `build.zig.zon` (`0.1.0-b1` for tag `v0.1.0b1`), write its notes in
`docs/releases/<tag>.md` and push the tag. `.github/workflows/release.yml`
builds each binary, smoke-tests it on its own system and publishes them.

## Layout

    build.zig / build.zig.zon
    src/
      isa.toml              the forms, their fields and their fact notes
      operands.txt          operand bit positions per form
      subforms.txt          multi-syllable bundle bases
      asm.zig, image.zig    assembler and image writer
      emu.zig, emu/         emulator
      host.zig              host model
      device.zig, capi.zig  the engine behind its registers, and its C interface (include/x17.h)
      play.zig              x17 play
    docs/sm1/
      handbook.md           programmer's handbook
      reference.md          instruction reference (x17 doc)

## Status

- `x17 asm`: two-pass assembler, labels, `.const`, constant expressions,
  branch targets, `.assert`, `.include`, macros, `.if` (ASSEMBLY.md).
  `examples/labels.sm`, `examples/macros.sm`.
- `x17 image`: init passes, the decoder at row 0x40, per-pass X/Y data and
  the parameter block, written as one image file plus a JSON debug sidecar
  (ASSEMBLY.md, Placement and layout).
- `x17 run`: the emulator; `src/silicon_gates.zig` checks it against 383 probe
  programs of our own, by the values read back from the chip.
- `x17 play IMAGE.x17i -p PACKETS -o OUT.pcm`: runs an image as the host does,
  init passes at q0 then each packet through `src/host.zig` from q256, and
  writes the drained s16 PCM. Packets are a u32 LE length plus bytes, repeated.
  An unmodelled form stops the run with its packet, pc and syllables;
  `--trap-list` skips them as nops instead and ranks them by hits.
  `--trace-sat` lists every q where an alu sub saturated on signed overflow,
  with its hits: the places code that counts on a wrap goes wrong.
  `--trace N` prints the first N bundles run, each with the registers and
  predicates it changed and its X / Y reads and writes.
  `--stop-at Q` (first decoder arrival at q; `--stop-skip K` runs through K
  arrivals first) or `--stop-after N` (bundles) stops the run before that bundle; `--dump FILE` writes the state there, or
  at any trap, as JSON: registers, predicates and every X / Y word written.
  `--dump-after-packet N` stops once packet N's run has ended and its output
  was drained, before packet N + 1 goes in, and dumps there.
  `--len-y ADDR` (`--len-y-bits ADDR`) writes each packet's length in bytes
  (bits) to Y:ADDR before that packet, for a program whose host passes it.
  A run where packets went in, nothing came out and every run ended waiting
  on the stream fails with exit 2: the program likely wants a host word.
  `--p-entry BITS` sets p1..p15 before the first init pass (bit k = p<k>).
  `--leftover-y BASE=FILE` / `--leftover-x BASE=FILE` put words a previous
  image left in the SRAM before the first pass loads (the x17i's data and P
  rows replace them where they overlap); `--poison-mem SEED` makes every word
  nothing stored read as seeded junk, with the registers clean (`--poison`
  dirties both).
  `--after IMAGE=PACKETS` plays another image first and starts on the P, X
  and Y words, registers and latches it left, as a host that loads the next
  image does; `--clear-p` zeroes P's first 64 KB in between. `--unset-reads`
  counts X / Y reads of words nothing stored, `--unset-list` lists each address
  with the q that read it, and `--unset-stop` stops at the first.
- `x17 export -o OUT.bin MODE=IMAGE.x17i...`: a host's run-list blob, one
  image per configure mode: per pass, the runs a host's CPU uploads into the
  engine's SRAM (P lane by lane, X / Y / param through the x17i's map or the
  mode's view), with the decoder's entry q when it sits below row 0x40. The
  format and the rules it refuses are in `src/export.zig`.
- `x17 patch --halt-at Q -o OUT.x17i IN.x17i`: copies an image with
  `x17.halt` and two nops over decoder q..q+4, for silicon halts that match a
  `play --stop-at Q` dump. Q should start a bundle.
- `x17 disasm`: decodes syllables back to source.
- `x17 fmt`: canonical layout for .sm sources; `--check` in CI.
- `include/x17.h`: x17 as a device for a machine emulator: registers, the caller's own SRAM, packets, the
  interrupt line and runs in slices. `zig build lib -Doptimize=ReleaseFast` puts `libx17.a` and the header in
  `zig-out`. The handbook's chapter 14 is the guide, and
  `examples/device.c` a complete program.
- `src/host.zig`: the host around a codec program, one packet per run:
  parameter block, packet staging, the output ring drain and its owned-buffer
  rule.  Interface facts are measured; packet reads and
  clobbered regions are still named stubs.
- `x17 run --profile N`: the hottest bundles with their source lines, from the
  emulator's per-syllable profile (`State.profile`). Rate: one bundle of any form takes about 37.4 ns on silicon (26.7 M/s;
  the sm1 clock itself is unread, so "one bundle per cycle" is inferred).

## Mnemonics

Every opcode and sub-form name in this repo is **reverse-engineered**,
not vendored.  I couldn't find a datasheet for sm1, so the names are ours.

Two patterns:

- **Behavior-derived**: `ldi` (load immediate), `rli` (register-load
  imm: writes both R and s), `st.y` (store to Y memory), `alu` (ALU op),
  `rop` (R-file op), `yagu` (Y address-gen unit), `plog`/`ptst`
  (predicate log / test), and for sub-forms: `.imm`, `.ld`, `.alu05`,
  `.mve`, `.rsub`, `.mul`, `.aagu`, `.xpm`, `.xld_a10`, `.halt`,
  `.cont`.
- **Opcode-derived**: `x17` and `x19` from their low5 values (0x17,
  0x19), because each one is a family of VLIWs rather than one op.

Every form row in `src/isa.toml` cites the number (`fact N`) of the lab-notebook
fact behind it.  If a Samsung datasheet ever surfaces, mnemonics are
fair game to rename.

## Used by

- [sosumi](https://github.com/manz/sosumi): clean-room AAC, MP3, ALAC and mono Opus decoders
  written in x17 assembly, from the public specs and permissively licensed decoders, built and checked with `x17 image` and `x17 play`.
- [RepriseOS extensions](https://github.com/RepriseOS/extensions): FLAC and 24-bit WAV/AIFF playback on the iPod classic.
  The FLAC decoder, the rate halving and the dither that run on sm1 are written in x17 assembly and built with `x17 image`.

## Origin

The ISA was worked out from the programs in the firmware, then checked with probe programs
of our own on the real chip; the numbered facts are kept in a private lab notebook.  The emulator
started as a port of a Python model of the same facts.
