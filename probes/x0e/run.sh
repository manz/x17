#!/bin/zsh
# One arm a file: 17 results, read 68 bytes.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 68
