# Decoder regression set

`zig build regress` plays every case listed in `MD5` through `x17 play` on a ReleaseFast x17 and
checks each output's MD5. It fails on any difference. Run it before calling an emulator change done.

- `images/`: sosumi's AAC (mode 0), MP3 (mode 1) and ALAC (mode 3) decoders, bit-exact on
  silicon. `-Dregress-images=DIR` plays other builds of them.
- `*.x17pkts`: the input packets, from generated test signals (clicks, tones, pink noise, sweeps).
- `*.args`: the configure words each ALAC case needs.
- `MD5`: the expected PCM for each case. ALAC and MP3 are sosumi's references. AAC is x17's own
  output from when it matched silicon on a full track.

`zig build regress-device -Doptimize=ReleaseFast` plays the same cases through `src/device.zig`, as a
machine emulator would: by registers, SRAM bytes and packets, in slices of 997 bundles.

`zsh regress/run.sh X17_BIN [IMAGE_DIR]` runs the same check by hand.
