"""Tunes LanguageDetector's thresholds on recorded recognizer guesses (no model).

usage: language_tune.py [--split dev|test|all]

Gets the recognizer's guesses for every input once (`meboki-eval-filter --hypotheses`, with and without hints for the
supported languages), then replays the detector's rule for a grid of thresholds:
  label L (en, de, nl, it, es) when L is the top guess at >= MIN, every other supported language <= RUNNER, and (for
  L != en) English <= MAX_ENGLISH and not one English function word; another language by the gate's rule (>= 0.95, English <= 0.01); else unsure.
Per setting: German, Dutch, Italian and Spanish inputs of ml_cases.jsonl (the chosen split) with at least 20 letters
labelled right / unsure / wrong supported language; English texts (benchmark sets, LANG_ENGLISH, README, long-field
page) labelled anything but en or unsure; LANG_CONFUSABLE and LANG_FOREIGN labelled a supported language they aren't.
Tune on dev; the gate (languages/PLAN §6.3) is >= 97% right, <= 1% wrong, English never labelled.
"""
import json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import dataset as d
import language_report as lr

SUPPORTED = ["en", "de", "nl", "it", "es"]
MAX_ENGLISH = 0.005  # LanguageDetector.maxEnglish


def probe(texts, hints):
    subprocess.run(["swift", "build", "--product", "meboki-eval-filter"], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    lines = "\n".join(json.dumps({"text": t, "hints": hints}, ensure_ascii=False) for t in texts) + "\n"
    p = subprocess.run([lr.TOOL, "--hypotheses"], input=lines, capture_output=True, text=True, check=True)
    return [json.loads(l) for l in p.stdout.splitlines()]


def label(h, lo, runner):
    if h["letters"] < 20:
        return "unsure"
    if h["markers"] >= 2:
        return "en"
    hyp = h["hyp"]
    if not hyp:
        return "unsure"
    top, p = max(hyp.items(), key=lambda kv: kv[1])
    if top == "en":
        return "en" if p >= lo else "unsure"
    if h["markers"] > 0:
        return "unsure"
    if top in SUPPORTED:
        rest = max([v for k, v in hyp.items() if k != top and k in SUPPORTED] or [0])
        return top if p >= lo and rest <= runner and hyp.get("en", 0) <= MAX_ENGLISH else "unsure"
    if p >= 0.95 and hyp.get("en", 0) <= 0.01:
        return "other"
    return "unsure"


def main():
    split = sys.argv[sys.argv.index("--split") + 1] if "--split" in sys.argv else "dev"
    cases = [json.loads(l) for l in open(os.path.join(HERE, "ml_cases.jsonl"), encoding="utf-8")]
    cases = [c for c in cases if split == "all" or c["split"] == split]
    english = ([e[0] for e in d.ERR] + list(d.OK) + list(d.CASUAL) + [e[0] for e in d.EDGE if e[2] != "russian"]
               + [d.PARAGRAPH] + list(d.UK_OK) + [e[0] for e in d.UK_ERR] + list(d.CA_OK) + [e[0] for e in d.CA_ERR] + list(d.CHAT) + [e[0] for e in d.CHAT_ERR]
               + [e[0] for e in d.LEVEL] + [e[0] for e in d.PROTECT] + list(d.LANG_ENGLISH)
               + lr.doc_paragraphs() + lr.bench_page_paragraphs())
    others = [(t, w) for t, w in d.LANG_CONFUSABLE] + [(t, w) for t, w in d.LANG_FOREIGN]
    texts = [c["input"] for c in cases] + english + [t for t, _ in others]
    for hints in (False, True):
        hs = probe(texts, hints)
        hc, he, ho = hs[:len(cases)], hs[len(cases):len(cases) + len(english)], hs[len(cases) + len(english):]
        print(f"\nhints {'on' if hints else 'off'} ({split}; judgeable inputs only)")
        print("min  runner | " + " | ".join(f"{l}: right/unsure/wrong" for l in ["de", "nl", "it", "es"])
              + " | English labelled | confusable/foreign mislabelled")
        for lo in (0.6, 0.7, 0.8, 0.85, 0.9):
            for runner in (0.05, 0.1, 0.2):
                cells = []
                for lang in ["de", "nl", "it", "es"]:
                    got = [label(h, lo, runner) for c, h in zip(cases, hc) if c["lang"] == lang and h["letters"] >= 20]
                    n = len(got)
                    right = sum(g == lang for g in got)
                    wrong = sum(g in SUPPORTED and g != lang for g in got)
                    cells.append(f"{100 * right / n:.0f}%/{n - right - wrong}/{wrong}")
                eng_bad = sum(label(h, lo, runner) not in ("en", "unsure") for h in he)
                oth_bad = sum(1 for (t, w), h in zip(others, ho)
                              if label(h, lo, runner) in SUPPORTED and label(h, lo, runner) != w)
                print(f"{lo:.2f} {runner:.2f}  | " + " | ".join(cells) + f" | {eng_bad} | {oth_bad}")


if __name__ == "__main__":
    main()
