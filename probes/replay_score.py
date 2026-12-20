"""Score x17 against every recorded silicon kit result: how many it reproduces.

Input: JSON lines, one silicon run each: {kit, file, run, bin, timeout, halfwords: [hex...]}.
Only files whose runs all agree count (a disagreeing pair is wedge noise).  Each is replayed
with `x17 replay` (fed NAME.stream when the kit has one) and compared: a timeout must match a timeout (an x17 refusal or error counts
as neither), halfwords must match where x17 knows the word ("----": never written, skipped).

    python3 -I replay_score.py RESULTS.jsonl [MISSES.txt]
"""
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

X17 = os.environ.get("X17", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../zig-out/bin/x17"))


def load(path):
    files = {}
    with open(path) as f:
        for line in f:
            r = json.loads(line)
            files.setdefault((r["kit"], r["file"]), []).append(r)
    stable = {}
    for key, runs in files.items():
        outs = {(r["timeout"], tuple(r.get("halfwords") or ())) for r in runs}
        if len(outs) == 1:
            stable[key] = runs[0]
    return files, stable


def replay(rec):
    n = len(rec.get("halfwords") or ()) or 1
    stream = rec["bin"][:-len(".bin")] + ".stream"
    extra = ["--stream", stream] if os.path.exists(stream) else []
    out = subprocess.run([X17, "replay", "--read", str(n)] + extra + [rec["bin"]], capture_output=True, text=True)
    return out.stdout.strip() or out.stderr.strip()


def verdict(rec, got):
    if got.startswith("error"):
        return "refused"
    if rec["timeout"] or got == "timeout":
        return "ok" if rec["timeout"] and got == "timeout" else "miss"
    want = rec["halfwords"]
    have = got.split()
    if len(have) != len(want):
        return "miss"
    for w, h in zip(want, have):
        if h != "----" and int(h, 16) != int(w, 16):
            return "miss"
    return "ok"


def main(path, misses=None):
    files, stable = load(path)
    keys = sorted(stable)
    with ThreadPoolExecutor(os.cpu_count() or 4) as ex:
        got = list(ex.map(lambda k: replay(stable[k]), keys))
    tally = {"ok": 0, "miss": 0, "refused": 0}
    lines = []
    for k, g in zip(keys, got):
        v = verdict(stable[k], g)
        tally[v] += 1
        if v != "ok":
            want = "timeout" if stable[k]["timeout"] else " ".join(stable[k]["halfwords"])
            lines.append("%s kit %d %s\n  silicon %s\n  x17     %s" % (v, k[0], k[1], want, g))
    print("%d of %d stable kit files reproduced (%d miss, %d refused; %d files unstable)" % (
        tally["ok"], len(keys), tally["miss"], tally["refused"], len(files) - len(keys)))
    if misses:
        with open(misses, "w") as f:
            f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main(*sys.argv[1:3])
