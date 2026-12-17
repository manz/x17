#!/bin/zsh
# One arm a file: 11 results, read 44 bytes.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 44
