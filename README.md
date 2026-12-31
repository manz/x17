# x17

Part of [chikuma](https://chikuma.ringum.net/).

Assembler, emulator and test rig for **sm1**, the audio decode engine in the
iPod Classic 6G's Samsung S5L8702 SoC.

## Used by

- [sosumi](https://github.com/manz/sosumi): clean-room AAC, MP3, ALAC and Opus decoders
  written in x17 assembly, from the public specs and permissively licensed decoders, built and checked with `x17 image` and `x17 play`.
- [RepriseOS extensions](https://github.com/RepriseOS/extensions): FLAC and 24-bit WAV/AIFF playback on the iPod classic.
  The FLAC decoder, the rate halving and the dither that run on sm1 are written in x17 assembly and built with `x17 image`.

## Quick start

Needs Zig 0.17. Or take a binary from the [releases](https://github.com/manz/x17/releases).

```sh
zig build -Doptimize=ReleaseFast
zig-out/bin/x17 run examples/labels.sm      # assemble it, run it, print the registers
zig-out/bin/x17 asm examples/labels.sm      # its words, in hex
cd examples/unit-test && zig build test     # a program with its own tests, to copy from
```

To write your own, start with [ASSEMBLY.md](ASSEMBLY.md) for the syntax and the
[handbook](docs/sm1/handbook.md) for the machine. Its chapters 15 and 16 cover the emulator and writing tests.

## Commands

| Command | What it does |
|---|---|
| `x17 asm` | assembles a `.sm` file and prints its words |
| `x17 image` | assembles init passes, a decoder and their data into one image file |
| `x17 run` | assembles a `.sm` file, runs it and prints the registers and memory it wrote |
| `x17 play` | runs an image over a file of packets, as the iPod would, and writes the PCM |
| `x17 disasm` | turns words back into source |
| `x17 fmt` | formats `.sm` files; `--check` for CI |
| `x17 export` | packs images, one per mode, for a host to load |
| `x17 patch` | puts a halt at a chosen place in an image, to compare the emulator with the chip |
| `x17 doc` | prints the instruction reference |

[docs/cli.md](docs/cli.md) has the details and every flag of `play`.

x17 is also a C library that stands in for the engine inside a machine emulator such as QEMU: see
`include/x17.h`, `examples/device.c` and the handbook's chapter 14.

## Using in CI

Downstream codec repos put `x17` on PATH with one composite action step:

```yaml
runs-on: ubuntu-26.04-arm
steps:
  - uses: manz/x17@v0.1.0b2
```

On a Linux (ARM64 or x64) or macOS (ARM64) runner pinned to a release tag, the
action downloads that release's binary. On any other runner, or at a branch
ref, it builds x17 from source with Zig (`zig-version`, default 0.17.0) and caches the
binary per OS, arch, ref and Zig version.

To release, set the version in `build.zig.zon` (`0.1.0-b2` for tag `v0.1.0b2`), write its notes in
`docs/releases/<tag>.md` and push the tag. `.github/workflows/release.yml`
builds each binary, smoke-tests it on its own system and publishes them.

## How far to trust it

The emulator is checked against values read back from probe programs of our own on the chip
(`src/silicon_gates.zig`). Where nothing was measured it stops rather than guess; the few behaviours
that are inferred are marked so in the reference.
A program that passes in x17 can still fail on an iPod: x17 doesn't model bus stalls, and its timing is a count of
bundles.

## About sm1

sm1 is an ARM-licensed block, not a Samsung DSP core: its PrimeCell ID reads designer ARM, part 0x902, which
OpenOCD's part table names OptimoDE DESS, ARM's configurable VLIW data engine.

The closest public document I found is ARM's patent on AudioDE, an audio engine derived from
OptimoDE ([US 7,920,584](https://patents.google.com/patent/US7920584B2/en)).  It's more a map of
the blocks and what they can do: I found no instruction encodings in it or anywhere else.  The
encodings here were worked out from the programs in the iPod's firmware and from probe programs
run on the real chip ([handbook](docs/sm1/handbook.md)).

Rockbox calls the block sm1; the iPhone's drivers call it AMC, a name first found in
[munnerz's iPod touch 2G hardware listing](https://gist.github.com/munnerz/379924).

### Origin

The ISA was worked out from the programs in the firmware, then checked with probe programs
of our own on the real chip; the numbered facts are kept in a private lab notebook.  The emulator
started as a port of a Python model of the same facts.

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
    examples/               small programs, a C host and a unit-test project
    docs/cli.md             every command and flag
    docs/sm1/
      handbook.md           programmer's handbook
      reference.md          instruction reference (x17 doc)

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
