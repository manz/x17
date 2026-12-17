#!/bin/zsh
# One arm a file, the sweep dump plus X read-backs: 320 bytes.
cd ${0:a:h}
python3 -I mk.py out && zsh ../kitrun.sh out 320
