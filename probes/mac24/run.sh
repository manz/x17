#!/bin/zsh
# P5 on silicon: 40 results (Y:0x700..0x74F) per file, two repeats.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 160
