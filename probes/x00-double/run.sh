#!/bin/zsh
# P3 on silicon: X:0x280..0x282 per file, two repeats.  Expect wedges: one value a file.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 12
