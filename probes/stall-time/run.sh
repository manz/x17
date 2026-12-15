#!/bin/zsh
# P7 on silicon: every file at the fast divider (0x38501000 = 1), then once more slow (= 3,
# level 0's d8 - 1).  Report sm1run's TECNT time and event per file.
cd ${0:a:h}
python3 -I mk.py out || exit 1
zsh ../kitrun.sh out 4 1
zsh ../kitrun.sh out 4 3
