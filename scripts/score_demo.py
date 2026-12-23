"""Compares `pulso find` output (stdin) with the moments planted in the demo podcast."""
import json, re, sys
planted = json.load(open(sys.argv[1])); sec = lambda t: sum(int(x) * k for x, k in zip(t.split(":"), (3600, 60, 1)))
clips = [(sec(a), sec(b)) for a, b in re.findall(r"(\d+:\d\d:\d\d) to (\d+:\d\d:\d\d), \d+ s", sys.stdin.read())]
for p in planted:
    a, b = p["start"], p["end"]; o, c = max(((min(b, y) - max(a, x), (x, y)) for x, y in clips), default=(0, (0, 0)))
    print(f"{p['name']}: {max(0, o) / (b - a):.0%} kept, {max(0, a - c[0]):.0f} s early, ends {c[1] - b:+.0f} s from the real ending")
