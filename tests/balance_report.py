"""Runs many bot matches in parallel and prints win rates.
   python3 tests/balance_report.py [matches] [first seed] [ticks per second]"""
import collections, concurrent.futures, json, os, shutil, subprocess, sys

total = int(sys.argv[1]) if len(sys.argv) > 1 else 30
first = int(sys.argv[2]) if len(sys.argv) > 2 else 1
tps = sys.argv[3] if len(sys.argv) > 3 else "30"
jobs = max(1, (os.cpu_count() or 4) - 2)
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
godot = shutil.which("godot") or "/Applications/Godot.app/Contents/MacOS/Godot"

def play(seed):
    cmd = ["nice", "-n", "15", godot, "--headless", "--path", root, "--script", "tests/balance.gd", "--", str(seed), "1", tps]  # nice: other apps on this computer go first
    return subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True).stdout

matches, noise = [], collections.Counter()
with concurrent.futures.ThreadPoolExecutor(jobs) as pool:  # one match per process keeps all cores busy
    for text in pool.map(play, range(first, first + total)):
        for line in text.splitlines():
            if line.startswith("{"):
                matches.append(json.loads(line))
            elif line.strip() and not line.startswith("Godot Engine"):
                noise[line.strip()] += 1

ended = [m for m in matches if m["winner"] >= 0]
secs = sorted(m["secs"] for m in matches)
print(f"{len(matches)} matches, {len(matches) - len(ended)} without a winner in 15 min")
print(f"length: middle {secs[len(secs)//2]/60:.1f} min, shortest {secs[0]/60:.1f}, longest {secs[-1]/60:.1f}")
print(f"RED wins {sum(m['winner'] == 0 for m in ended)}, BLU wins {sum(m['winner'] == 1 for m in ended)}")
print(f"boss kills per match {sum(sum(m['boss']) for m in matches)/len(matches):.1f}, hero kills {sum(sum(m['kills']) for m in matches)/len(matches):.0f}, "
      f"{sum(m['ms_per_tick'] for m in matches)/len(matches):.2f} ms per tick")

n = len(matches)
print("per match: " + ", ".join(f"{name} {sum(m['goals'][k] for m in matches)/n:.1f}" for k, name in
      (("point", "points captured"), ("salvage", "camp rewards"), ("home", "briefcases home"))))
print("first hero at level: " + ", ".join(f"{i+2} at {sorted(m['reached'][i] for m in matches if len(m['reached']) > i)[sum(len(m['reached']) > i for m in matches)//2]} min"
      for i in range(9) if any(len(m["reached"]) > i for m in matches)))
print(f"level at the end: {sum(h['level'] for m in matches for h in m['heroes'])/n/6:.1f}, biggest team difference (3 heroes): middle {sorted(m['gap'] for m in matches)[n//2]}")
for i in range(8):
    t = sorted(m["falls"][i] for m in matches if len(m["falls"]) > i)
    if t:
        print(f"  tower {i+1} falls in {len(t):3} matches, middle minute {t[len(t)//2]}")

def table(key, title):
    rows = collections.defaultdict(lambda: collections.Counter())
    for m in ended:
        for h in m["heroes"]:
            for name in key(h):
                r = rows[name]
                r["n"] += 1
                r["win"] += h["team"] == m["winner"]
                for f in ("k", "d", "a", "dmg", "heal", "dry", "home", "stuck"):
                    r[f] += h[f]
                r["min"] += m["secs"] / 60
    print(f"\n{title:14} games  win%    K    D    A  dmg/min heal/min  dry s/min home s/min stuck s")
    for name, r in sorted(rows.items(), key=lambda x: -x[1]["win"] / x[1]["n"]):
        n = r["n"]
        print(f"{name:14} {n:5} {100*r['win']/n:5.0f} {r['k']/n:4.1f} {r['d']/n:4.1f} {r['a']/n:4.1f} {r['dmg']/r['min']:8.0f} {r['heal']/r['min']:8.0f}"
              f" {r['dry']/r['min']:10.1f} {r['home']/r['min']:10.1f} {r['stuck']/n:7.1f}")

table(lambda h: [h["cls"]], "class")
table(lambda h: h["items"], "item")
places = [p for m in matches for p in m["places"]]
if places:
    print("\nbots that stood still for 8 s:", *places[:8], sep="\n  ")
if noise:
    print("\nengine messages:")
    for line, n in noise.most_common(12):
        print(f"{n:5} x {line}")
