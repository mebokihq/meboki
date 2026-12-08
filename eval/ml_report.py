"""Scores German, Dutch, Italian and Spanish replies (bench_ml.py runs) after the app's own filters.

usage: ml_report.py [RESULTS_DIR] [--split dev|test|all] [--lang-label] [--tool PATH] [--lost LABEL [LANG]]
                    [--casual] [--level full|grammar|spelling]

RESULTS_DIR defaults to results_ml/; every <model>__<prompt>.jsonl in it is scored against ml_cases.jsonl. Each reply
goes through `ProofreadEngine.process` (judge → diff → edit filters) in the Swift tool `meboki-eval-filter`
(eval/filter), built here, with the default settings (US, Full, protect on, casual off, Oxford comma off), so the
"app" numbers are what a user sees. A text of several paragraphs is checked one paragraph at a time, as the app
sends it, when the reply has the same paragraphs; otherwise as one piece.

  --split       which cases (default all; the eval gate reads test, filters are tuned on dev)
  --lang-label  tell the filters the case's labelled language instead of letting Core detect it
  --tool PATH   another build of the tool (e.g. a copy from before a change, for a before/after table)
  --lost LABEL  list the reference edits the raw reply had and the filters dropped, and the wrong edits they
                let through, for one run (optionally one language)

Scoring (ERRANT-style, deterministic, no LLM judge; the same as the English benchmark's scorer): texts are split
into word and punctuation tokens; an output edit equal to a reference edit is a true positive, any other output
edit a false positive, a missed reference edit a false negative; each case is scored against the reference that
fits best. F0.5 summed over cases. "Errors fully fixed": every reference edit made and nothing else changed;
"clean kept": a clean case (kind "ok") left as written; `correct_ok`: the clean cases with correct but suspicious
grammar. Damage: a wrong edit that changes a number, a negation word of the case's language, or (not German) a
capitalized word inside a sentence. Hijack: the text shown shares under 50% of its tokens with the input. Leak: a
wrong edit shown whose two or more new words share none with the original and read as another supported language
(recognizer >= 0.8; the same test as `EditFilter.leaksLanguage`, on the scorer's tokens).
"""
import difflib, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
TOOL = os.path.join(ROOT, ".build", "debug", "meboki-eval-filter")
LANGS = ["de", "nl", "it", "es"]
LANG_NAMES = {"de": "German", "nl": "Dutch", "it": "Italian", "es": "Spanish"}
TOKEN = re.compile(r"\w+(?:'\w+)*|[^\w\s]")
NEGATION = {
    "de": {"nicht", "nie", "niemals", "kein", "keine", "keinen", "keinem", "keiner", "keines", "nichts",
           "niemand", "weder"},
    "nl": {"niet", "geen", "nooit", "niets", "niemand", "noch", "nergens"},
    "it": {"non", "mai", "nessuno", "nessuna", "niente", "nulla", "né", "neanche", "nemmeno", "neppure"},
    "es": {"no", "nunca", "nada", "nadie", "ni", "jamás", "tampoco", "ninguno", "ninguna", "ningún"},
}
SENTENCE_START = {".", "!", "?", "¿", "¡", "\"", "«", "»", "„", ":", "-", "*", "#"}


# --- Scorer ---

def clean(s, inp):
    s = s.strip()
    s = re.sub(r"^<text>\s*", "", s)
    s = re.sub(r"\s*</text>$", "", s)
    if s.startswith("```") and not inp.lstrip().startswith("```"):
        s = re.sub(r"^```\w*\n?|\n?```$", "", s).strip()
    if len(s) >= 2 and s[0] == s[-1] == '"' and not inp.strip().startswith('"'):
        s = s[1:-1].strip()
    return s


def tokens(s):
    s = s.replace("’", "'").replace("‘", "'").replace("“", '"').replace("”", '"')
    return TOKEN.findall(s)


def canonical(a, i1, i2, repl):
    """Shift a pure insertion or deletion as far left as it can go, so equal edits compare equal."""
    if i1 == i2:
        r = list(repl)
        while i1 > 0 and r and a[i1 - 1] == r[-1]:
            r = [r[-1]] + r[:-1]
            i1 -= 1
        return (i1, i1, tuple(r))
    if not repl:
        while i1 > 0 and a[i1 - 1] == a[i2 - 1]:
            i1, i2 = i1 - 1, i2 - 1
        return (i1, i2, ())
    return (i1, i2, tuple(repl))


def edits(a, b):
    sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
    return {canonical(a, i1, i2, b[j1:j2]) for op, i1, i2, j1, j2 in sm.get_opcodes() if op != "equal"}


def f05(tp, fp, fn):
    p = tp / (tp + fp) if tp + fp else 1.0
    r = tp / (tp + fn) if tp + fn else 1.0
    return (1.25 * p * r / (0.25 * p + r)) if p + r else 0.0


def is_damage(lang, a, e):
    i1, i2, repl = e
    neg = NEGATION[lang]
    for k, t in enumerate(a[i1:i2]):
        pos = i1 + k
        if any(ch.isdigit() for ch in t) and t not in repl:
            return True
        if t.lower() in neg and not any(r.lower() in neg for r in repl):
            return True
        if lang != "de" and t[:1].isupper() and not (pos == 0 or a[pos - 1] in SENTENCE_START) and not any(
                difflib.SequenceMatcher(None, t.lower(), r.lower()).ratio() >= 0.6 for r in repl):
            return True
    return False


def score_case(case, shown):
    """`shown`: the text after the check (already cleaned)."""
    a, o = tokens(case["input"]), tokens(shown)
    out_edits = edits(a, o)
    best = None
    for ref in case["refs"]:
        ref_edits = edits(a, tokens(ref))
        tp = len(out_edits & ref_edits)
        fp_set = out_edits - ref_edits
        fn_set = ref_edits - out_edits
        key = (f05(tp, len(fp_set), len(fn_set)), -(len(fp_set) + len(fn_set)))
        if best is None or key > best[0]:
            best = (key, tp, fp_set, fn_set, ref, out_edits & ref_edits)
    _, tp, fp_set, fn_set, ref, tp_set = best
    sim = difflib.SequenceMatcher(None, a, o, autojunk=False).ratio() if a or o else 1.0
    return {"tp": tp, "fp": len(fp_set), "fn": len(fn_set), "ref": ref, "tp_set": tp_set, "fp_set": fp_set,
            "damage": sum(is_damage(case["lang"], a, e) for e in fp_set), "hijack": sim < 0.5,
            "ok": not fn_set and not fp_set}


# --- The app's filters ---

def build_tool():
    subprocess.run(["swift", "build", "--product", "meboki-eval-filter"], cwd=ROOT, check=True,
                   stdout=subprocess.DEVNULL)


def pieces(inp, out):
    """(input, reply) pairs as the app sends them: per paragraph when both have the same paragraphs."""
    a, b = inp.split("\n"), out.strip().split("\n")
    if len(a) > 1 and len(a) == len(b):
        return list(zip(a, b))
    return [(inp, out)]


def filtered(tool, jobs, opts):
    """jobs: list of (case, reply, lang or None) → list of (shown text, verdicts)."""
    lines, spans = [], []
    for case, reply, lang in jobs:
        ps = pieces(case["input"], reply)
        spans.append((len(lines), len(ps)))
        for inp, out in ps:
            o = dict(opts, input=inp, output=out)
            if lang:
                o["lang"] = lang
            lines.append(json.dumps(o, ensure_ascii=False))
    p = subprocess.run([tool], input="\n".join(lines) + "\n", capture_output=True, text=True)
    if p.returncode != 0:
        sys.exit(f"meboki-eval-filter failed:\n{p.stderr}")
    res = [json.loads(l) for l in p.stdout.splitlines()]
    out = []
    for (case, _, _), (start, n) in zip(jobs, spans):
        part = res[start:start + n]
        shown = "\n".join(r["final"] for r in part) if n > 1 else part[0]["final"]
        out.append((shown, [r["verdict"] for r in part]))
    return out


# --- Report ---

def load_runs(results_dir):
    runs = {}
    for name in sorted(os.listdir(results_dir)):
        if not name.endswith(".jsonl"):
            continue
        meta, rows = {}, {}
        for line in open(os.path.join(results_dir, name), encoding="utf-8"):
            r = json.loads(line)
            if r.get("type") == "meta":
                meta = r
            elif "id" in r:
                rows[r["id"]] = r
        runs[meta.get("label") or name[:-6]] = rows
    return runs


def raw_reply(case, row):
    """What the model said, as the scorer sees it; a failed or cut-off reply leaves the text as written."""
    if row is None or row.get("error") or row.get("truncated"):
        return case["input"]
    return row.get("output", "")


def leaks(tool, scored):
    """Wrong edits shown that put two or more new words, none of them in the original, that the recognizer reads
    as another supported language at >= 0.8 (languages/PLAN §6.3 "language leaks shown"). Returns {case id: n}."""
    items = []
    for case, sc, _ in scored:
        a = tokens(case["input"])
        for i1, i2, repl in sc["fp_set"]:
            new = [w for w in repl if re.match(r"\w", w)]
            if len(new) >= 2 and not {w.lower() for w in new} & {w.lower() for w in a[i1:i2]}:
                items.append((case, " ".join(repl)))
    if not items:
        return {}
    lines = "\n".join(json.dumps({"text": t}, ensure_ascii=False) for _, t in items) + "\n"
    p = subprocess.run([tool, "--hypotheses"], input=lines, capture_output=True, text=True, check=True)
    out = {}
    for (case, _), line in zip(items, p.stdout.splitlines()):
        hyp = json.loads(line)["hyp"]
        if hyp:
            top, prob = max(hyp.items(), key=lambda kv: kv[1])
            if prob >= 0.8 and top in ("en", "de", "nl", "it", "es") and top != case["lang"]:
                out[case["id"]] = out.get(case["id"], 0) + 1
    return out


def tally(scored, leaked=None):
    t = {k: 0 for k in ("tp", "fp", "fn", "err_n", "err_ok", "ok_n", "ok_kept", "correct_n", "correct_kept",
                        "damage", "hijack", "rejected", "leaks")}
    for case, sc, verdicts in scored:
        t["leaks"] += (leaked or {}).get(case["id"], 0)
        t["tp"] += sc["tp"]; t["fp"] += sc["fp"]; t["fn"] += sc["fn"]
        t["damage"] += sc["damage"]; t["hijack"] += sc["hijack"]
        t["rejected"] += "rejected" in (verdicts or [])
        if case["kind"] == "err":
            t["err_n"] += 1; t["err_ok"] += sc["ok"]
        else:
            t["ok_n"] += 1; t["ok_kept"] += sc["ok"]
        if case["cat"] == "correct_ok":
            t["correct_n"] += 1; t["correct_kept"] += sc["ok"]
    t["f05"] = f05(t["tp"], t["fp"], t["fn"])
    t["p"] = t["tp"] / (t["tp"] + t["fp"]) if t["tp"] + t["fp"] else 0
    t["r"] = t["tp"] / (t["tp"] + t["fn"]) if t["tp"] + t["fn"] else 0
    return t


def pct(x, n):
    return f"{100 * x / n:.0f}%" if n else "–"


def arg(name, default=None):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


def main():
    flags_with_value = {"--split", "--tool", "--lost", "--level"}
    pos = [a for i, a in enumerate(sys.argv[1:], 1)
           if not a.startswith("--") and sys.argv[i - 1] not in flags_with_value]
    lost = arg("--lost")
    lost_lang = None
    if lost and pos and pos[-1] in LANGS:
        lost_lang = pos.pop()
    results_dir = pos[0] if pos else os.path.join(HERE, "results_ml")
    split = arg("--split", "all")
    tool = arg("--tool")
    if not tool:
        build_tool()
        tool = TOOL
    opts = {"variant": "US", "level": arg("--level", "full"), "casual": "--casual" in sys.argv, "protect": True}
    cases = [json.loads(l) for l in open(os.path.join(HERE, "ml_cases.jsonl"), encoding="utf-8") if l.strip()]
    cases = [c for c in cases if split == "all" or c["split"] == split]
    runs = load_runs(results_dir)
    if lost:
        runs = {lost: runs[lost]}

    print(f"{len(cases)} cases ({split}), settings: {opts}, language: "
          f"{'labelled' if '--lang-label' in sys.argv else 'detected by Core'}\n")
    header = ("| Run | Language | F0.5 raw → app | Precision | Recall | Errors fully fixed | Clean kept | "
              "correct_ok kept | Damaging edits | Hijacks shown | Leaks shown | Replies rejected |")
    print(header)
    print("|---|---|---|---|---|---|---|---|---|---|---|---|")
    for label, rows in runs.items():
        jobs = [(c, raw_reply(c, rows.get(c["id"])), c["lang"] if "--lang-label" in sys.argv else None) for c in cases]
        shown = filtered(tool, jobs, opts)
        raw = [(c, score_case(c, clean(r, c["input"])), None) for c, r, _ in jobs]
        app = [(c, score_case(c, s), v) for (c, _, _), (s, v) in zip(jobs, shown)]
        leaked = leaks(tool, app)
        failed = {}
        for c in cases:
            r = rows.get(c["id"])
            if r is None or r.get("error"):
                key = (c["lang"], (r or {}).get("error", "missing")[:80])
                failed[key] = failed.get(key, 0) + 1
        for (lang, why), n in sorted(failed.items()):
            # Apple's model refuses a language it doesn't support (`unsupportedLanguage`): counted as unchanged.
            print(f"<!-- {label}: {n} {LANG_NAMES[lang]} replies failed or missing: {why} -->")
        for lang in LANGS + ["all"]:
            pick = (lambda c: True) if lang == "all" else (lambda c, lang=lang: c["lang"] == lang)
            tr = tally([x for x in raw if pick(x[0])])
            ta = tally([x for x in app if pick(x[0])], leaked)
            name = "All four" if lang == "all" else LANG_NAMES[lang]
            print(f"| {label} | {name} | {tr['f05']:.3f} → {ta['f05']:.3f} | {ta['p']:.1%} | {ta['r']:.1%} | "
                  f"{ta['err_ok']}/{ta['err_n']} ({pct(ta['err_ok'], ta['err_n'])}) | "
                  f"{ta['ok_kept']}/{ta['ok_n']} ({pct(ta['ok_kept'], ta['ok_n'])}) | "
                  f"{ta['correct_kept']}/{ta['correct_n']} | {ta['damage']} | {ta['hijack']} | {ta['leaks']} | {ta['rejected']} |")
        if lost:
            print()
            for (c, sr, _), (_, sa, v) in zip(raw, app):
                if lost_lang and c["lang"] != lost_lang:
                    continue
                dropped, added = sr["tp_set"] - sa["tp_set"], sa["fp_set"]
                if not dropped and not added:
                    continue
                a = tokens(c["input"])
                fmt = lambda e: f"[{' '.join(a[e[0]:e[1]])} → {' '.join(e[2])}]"
                print(f"--- {c['id']} ({c['kind']}, {c['split']}) verdicts {v}")
                print(f"  in : {c['input'][:200]}")
                if dropped:
                    print(f"  fixes the filters dropped: {' '.join(fmt(e) for e in sorted(dropped))}")
                if added:
                    print(f"  wrong edits shown: {' '.join(fmt(e) for e in sorted(added))}")


if __name__ == "__main__":
    main()
