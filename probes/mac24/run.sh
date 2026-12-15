#!/bin/zsh
# P5 on silicon: X:0x280..0x2A7 (40 words) per file, two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 160
