#!/bin/zsh
# P3 on silicon: 3 results (Y:0x700..0x705) per file, two repeats.  Expect wedges: one value a file.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 12
