#!/bin/zsh
# P1 on silicon: X:0x280..0x292 (19 words) per variant, two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 76
