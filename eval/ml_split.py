"""Assigns the fixed dev / test split of ml_cases.jsonl (German, Dutch, Italian and Spanish cases), in place.

usage: ml_split.py [FILE]   (default: ml_cases.jsonl next to this script)

Stratified by language and category: inside each (lang, cat) group, cases sorted by id are shuffled with a seed
made from the group's name, and the first 60% (rounded, at least one case when the group has two or more) are
"dev", the rest "test". Filters and prompt lines are tuned on dev only; the eval gate reads test. Running it again
gives the same split; a new case only moves cases inside its own group.
"""
import json, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEV_SHARE = 0.6


def split(cases):
    groups = {}
    for c in cases:
        groups.setdefault((c["lang"], c["cat"]), []).append(c)
    for (lang, cat), group in groups.items():
        ids = sorted(c["id"] for c in group)
        random.Random(f"{lang}/{cat}").shuffle(ids)
        n_dev = round(len(ids) * DEV_SHARE)
        if len(ids) >= 2:
            n_dev = min(max(n_dev, 1), len(ids) - 1)
        dev = set(ids[:n_dev])
        for c in group:
            c["split"] = "dev" if c["id"] in dev else "test"
    return cases


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "ml_cases.jsonl")
    cases = [json.loads(l) for l in open(path, encoding="utf-8") if l.strip()]
    split(cases)
    with open(path, "w", encoding="utf-8") as f:
        for c in cases:
            f.write(json.dumps(c, ensure_ascii=False) + "\n")
    for lang in sorted({c["lang"] for c in cases}):
        sub = [c for c in cases if c["lang"] == lang]
        print(f"{lang}: {sum(c['split'] == 'dev' for c in sub)} dev, {sum(c['split'] == 'test' for c in sub)} test")


if __name__ == "__main__":
    main()
