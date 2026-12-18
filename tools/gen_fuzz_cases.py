#!/usr/bin/env python3
"""Generates randomised conformance cases (spec/conformance/cases/fuzz_*): inputs only.

The expected traces are NOT written here. They are produced by the reference core (GDScript, `run_conformance.gd --case <n> --update`)
and then every other core must reproduce them byte for byte; a case is kept only when all cores agree. Deterministic: same seed, same cases.
    python tools/gen_fuzz_cases.py [--count 24] [--steps 70] [--seed 1] [--deep 10]
"""
import argparse, glob, json, os, random

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def load_project(rel):
    base = os.path.join(ROOT, rel)
    rd = lambda p: json.load(open(os.path.join(base, p), encoding="utf-8"))
    game = rd("game.json")
    rooms = {}
    for f in sorted(glob.glob(os.path.join(base, "rooms", "*.room.json"))):
        r = json.load(open(f, encoding="utf-8")); rooms[r["id"]] = r
    items = [json.load(open(f, encoding="utf-8"))["id"] for f in sorted(glob.glob(os.path.join(base, "items", "*.item.json")))]
    chars = [json.load(open(f, encoding="utf-8"))["id"] for f in sorted(glob.glob(os.path.join(base, "characters", "*.character.json")))]
    return game, rooms, items, chars

def centroid(poly):
    return (sum(p[0] for p in poly) // len(poly), sum(p[1] for p in poly) // len(poly))

def make_case(rng, project, steps):
    game, rooms, items, chars = load_project(project)
    verbs = [v["id"] for v in game["verbs"]]
    targets, points = [], []
    for rid, r in rooms.items():
        for h in r.get("hotspots", []):
            targets.append(f"hotspot:{rid}/{h['id']}"); points.append(centroid(h["polygon"]))
        for e in r.get("exits", []):
            targets.append(f"exit:{rid}/{e['id']}"); points.append(centroid(e["polygon"]))
        targets.append(f"room:{rid}")
    targets += [f"char:{c}" for c in chars] + [f"item:{i}" for i in items]
    words = ["look", "take", "use", "talk to", "take the", "inventory", "dance", "look at", "give", "open"]
    nouns = ["duster", "portrait", "key", "note", "brandy", "sausages", "stove", "cook", "dog", "door", "bookshelf", "trousers", "the room"]
    out = [{"untilIdle": 1500}]
    for _ in range(steps):
        k = rng.random()
        if k < 0.30:
            x, y = rng.choice(points) if rng.random() < 0.8 else (rng.randrange(0, 320), rng.randrange(0, 200))
            out.append({"pointer": {"x": x + rng.randint(-3, 3), "y": y + rng.randint(-3, 3), "button": "left" if rng.random() < 0.9 else "right"}})
        elif k < 0.42: out.append({"selectVerb": rng.choice(verbs)})
        elif k < 0.50: out.append({"selectItem": rng.choice(items + [None])})
        elif k < 0.64:
            step = {"interact": {"verb": rng.choice(verbs[:-1]), "target": rng.choice(targets)}}
            if rng.random() < 0.3: step["interact"]["with"] = "item:" + rng.choice(items)
            out.append(step)
        elif k < 0.72: out.append({"type": rng.choice(words) + " " + rng.choice(nouns) + (" on " + rng.choice(nouns) if rng.random() < 0.3 else "")})
        elif k < 0.78: out.append({"chooseOption": rng.randint(0, 3)})
        elif k < 0.82: out.append({"skip": True})
        elif k < 0.85: out.append({"save": rng.choice([1, 2, 99])})
        elif k < 0.88: out.append({"restore": rng.choice([1, 2, 3])})
        elif k < 0.90: out.append({"retry": True})
        elif k < 0.95: out.append({"advance": rng.choice([1, 2, 7, 30, 120])})
        else: out.append({"untilIdle": 1500})
        if rng.random() < 0.55: out.append({"untilIdle": 1500})
    return out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--count", type=int, default=24); ap.add_argument("--steps", type=int, default=70); ap.add_argument("--seed", type=int, default=1); ap.add_argument("--deep", type=int, default=10)
    a = ap.parse_args()
    rng = random.Random(a.seed)
    win = json.load(open(os.path.join(ROOT, "spec", "conformance", "cases", "sample_win", "inputs.json")))["steps"]
    for n in range(a.count):
        project = "samples/mini" if n % 7 == 6 else "samples/thistlewick"
        name = f"fuzz_{n + 1:02d}"
        d = os.path.join(ROOT, "spec", "conformance", "cases", name)
        os.makedirs(d, exist_ok=True)
        json.dump({"project": project, "note": f"Randomised inputs (seed {a.seed}, case {n + 1}); expected trace from the reference core, reproduced by every other core."},
                  open(os.path.join(d, "case.json"), "w", newline="\n"), indent=2)
        steps = make_case(rng, project, a.steps)
        if n >= a.count - a.deep and project.endswith("thistlewick"):
            # deep cases: a random-length prefix of the winning playthrough, then random play from that state
            steps = win[:rng.randint(len(win) // 6, len(win) - 2)] + steps[1:]
        json.dump({"formatVersion": "1.0.0", "note": "see case.json", "steps": steps},
                  open(os.path.join(d, "inputs.json"), "w", newline="\n"), indent=1)
        print(name, project)

main()
