#!/bin/zsh
# P7 on silicon: each file twice at the divider sm1run pins (playback's); report TECNT per file.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 4
