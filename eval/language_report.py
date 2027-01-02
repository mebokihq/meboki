"""Checks the language gate (Core `LanguageGate`): which sentences a check leaves out as not English.

usage: language_report.py [-v]

No model involved. Every text goes through `LanguageGate.foreignRanges` in the Swift tool
`meboki-eval-filter --language` (eval/filter), built here, so the numbers are the app's behavior.

Scored:
  english    every input of the benchmark (all sets but EDGE "russian") and LANG_ENGLISH: nothing may be left out
             (a miss here silently loses real fixes)
  docs       the repo's own English prose (README, plus MEBOKI_PROSE_DIRS docs: jargon, names, links, tables) and
             the 300-fix long-field page (docs/bench): nothing may be left out
  foreign    LANG_FOREIGN paragraphs and EDGE "russian": every sentence left out
  mixed      LANG_MIXED: exactly the foreign sentences left out
Reported only: LANG_SHORT (too short to judge, still sent).

Language detector (Core `LanguageDetector`, which picks the post-filters for German, Dutch, Italian and Spanish):
  detector english   every English input and docs paragraph above, whole and per sentence: never labelled another
                     language (scored: that would switch off the English filters)
  detector <lang>    LANG_DE / LANG_NL / LANG_IT / LANG_ES (the ml_cases.jsonl inputs) with enough letters to judge:
                     ≥ 97% labelled right and ≤ 1% another supported language (scored); after the paragraph and
                     field fallbacks, per sentence (reported); confusion matrices for both
  mixed, confusable, short   LANG_MIXED_ML per sentence, LANG_CONFUSABLE, LANG_SHORT_ML (reported)
"""
import glob, html, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import dataset as d

TOOL = os.path.join(ROOT, ".build", "debug", "meboki-eval-filter")
BENCH_PAGE = os.path.join(ROOT, "docs", "bench", "long-field-300-fixes.html")
# README.md, plus every .md file under the folders in MEBOKI_PROSE_DIRS (os.pathsep-separated): more English
# prose kept outside the repo.
DOCS = ["README.md"] + sorted(os.path.abspath(p) for d in os.environ.get("MEBOKI_PROSE_DIRS", "").split(os.pathsep) if d
                              for p in glob.glob(os.path.join(d, "**", "*.md"), recursive=True))


def gate(texts):
    return [r["foreign"] for r in detect(texts)]


def detect(texts):
    """{"foreign", "lang", "sentences"} per text from `meboki-eval-filter --language`."""
    subprocess.run(["swift", "build", "--product", "meboki-eval-filter"], cwd=ROOT, check=True,
                   stdout=subprocess.DEVNULL)
    lines = "\n".join(json.dumps({"text": t}, ensure_ascii=False) for t in texts) + "\n"
    p = subprocess.run([TOOL, "--language"], input=lines, capture_output=True, text=True, check=True)
    return [json.loads(l) for l in p.stdout.splitlines()]


CODES = ["en", "de", "nl", "it", "es"]
COLS = CODES + ["other", "unsure"]


def matrix(title, rows):
    """rows: {true language: Counter of labels}."""
    print(f"  {title}")
    print("  " + "true \\ label".ljust(12) + "".join(c.rjust(8) for c in COLS))
    for lang, c in rows.items():
        print("  " + lang.ljust(12) + "".join(str(sum(v for k, v in c.items() if (k if k in COLS[:-2] + ['unsure'] else 'other') == col)).rjust(8) for col in COLS))


def detector_report(english, verbose):
    """Prints the detector section; returns its scored failures (languages/PLAN §6.3 detection row)."""
    from collections import Counter
    supported = {"de": d.LANG_DE, "nl": d.LANG_NL, "it": d.LANG_IT, "es": d.LANG_ES}
    mixed = [t for t, _ in d.LANG_MIXED_ML]
    conf = [t for t, _ in d.LANG_CONFUSABLE]
    groups = [english] + list(supported.values()) + [mixed, conf, list(d.LANG_SHORT_ML)]
    res = detect([t for g in groups for t in g])
    parts, i = [], 0
    for g in groups:
        parts.append(res[i:i + len(g)])
        i += len(g)
    eng, *rest = parts
    per_lang, mx, cf, sh = rest[:4], rest[4], rest[5], rest[6]
    failures = 0

    print("\nlanguage detector (LanguageDetector; scored: languages/PLAN §6.3)")
    bad = [(t, r) for t, r in zip(english, eng)
           if r["lang"] not in ("en", "unsure") or any(l not in ("en", "unsure") for _, l in r["sentences"])]
    print(f"detector english   {len(english) - len(bad)}/{len(english)} never labelled another language "
          f"(whole text and each sentence after fallbacks)")
    for t, r in bad:
        labels = sorted({r['lang']} | {l for _, l in r['sentences']})
        print(f"  LABELLED {labels}  {t[:80]!r}")
    failures += len(bad)
    raw_rows, final_rows = {"en": Counter(r["lang"] for r in eng if r["judgeable"])}, {}
    final_rows["en"] = Counter(l for r in eng for _, l in r["sentences"])
    for (lang, texts), rs in zip(supported.items(), per_lang):
        judged = [(t, r) for t, r in zip(texts, rs) if r["judgeable"]]
        c = Counter(r["lang"] for _, r in judged)
        raw_rows[lang] = c
        final_rows[lang] = Counter(l for r in rs for _, l in r["sentences"])
        n = len(judged)
        right = c[lang]
        wrong = sum(v for k, v in c.items() if k in CODES and k != lang)
        ok = right >= 0.97 * n and wrong <= 0.01 * n
        failures += not ok
        fin = final_rows[lang]
        print(f"detector {lang}        {'ok  ' if ok else 'FAIL'} {right}/{n} judgeable inputs right ({100 * right / n:.0f}%), "
              f"{wrong} another supported language, {n - right - wrong} unsure or other; after fallbacks "
              f"{fin[lang]}/{sum(fin.values())} sentences {lang}")
        if verbose:
            for t, r in zip(texts, rs):
                labels = {l for _, l in r["sentences"]}
                if labels != {lang}:
                    print(f"  {r['lang']:7} → {sorted(labels)} {t[:70]!r}")
    matrix("whole inputs with enough letters to judge (raw label):", raw_rows)
    matrix("every sentence after the paragraph and field fallbacks (what the filters use):", final_rows)
    ok_mx = 0
    for (t, want), r in zip(d.LANG_MIXED_ML, mx):
        got = [tuple(x) for x in r["sentences"]]
        if got == [tuple(x) for x in want]:
            ok_mx += 1
        else:
            print(f"  MIXED    {t[:60]!r}: {got}")
    print(f"detector mixed     {ok_mx}/{len(mx)} sentences labelled as expected (reported)")
    for (t, want), r in zip(d.LANG_CONFUSABLE, cf):
        print(f"detector confusable {r['lang']:7} (expected {want}) {t[:60]!r}")
    wrong_short = [(t, r["lang"]) for t, r in zip(d.LANG_SHORT_ML, sh) if r["lang"] != "unsure"]
    print(f"detector short     {len(sh) - len(wrong_short)}/{len(sh)} unsure"
          + (f"; labelled: {wrong_short}" if wrong_short else ""))
    return failures


def bench_page_paragraphs():
    src = open(BENCH_PAGE, encoding="utf-8").read()
    body = re.sub(r"<script.*?</script>|<style.*?</style>|<head.*?</head>", "", src, flags=re.S)
    body = re.sub(r"</?(?:p|li|ul|ol|div|br)\b[^>]*>", "\n", body)  # blocks → lines; inline tags just go
    text = html.unescape(re.sub(r"<[^>]+>", "", body))
    return [p.strip() for p in text.split("\n") if len(p.strip()) > 2]


def doc_paragraphs():
    """Prose lines of the repo's Markdown docs, with fenced code dropped and table cells as separate lines."""
    out = []
    for name in DOCS:
        text = open(os.path.join(ROOT, name), encoding="utf-8").read()
        text = re.sub(r"```.*?```", "", text, flags=re.S)
        for line in text.split("\n"):
            for cell in line.split("|"):
                cell = re.sub(r"^\s*(?:#+|[-*>]|\d+\.)\s*", "", cell).strip()
                if len(cell) > 2 and not set(cell) <= set("-: "):
                    out.append(cell)
    return out


def main():
    verbose = "-v" in sys.argv
    english = ([e[0] for e in d.ERR] + list(d.OK) + list(d.CASUAL) + [e[0] for e in d.EDGE if e[2] != "russian"]
               + [d.PARAGRAPH] + list(d.UK_OK) + [e[0] for e in d.UK_ERR] + list(d.CA_OK) + [e[0] for e in d.CA_ERR] + list(d.CHAT) + [e[0] for e in d.CHAT_ERR]
               + [e[0] for e in d.LEVEL] + [e[0] for e in d.PROTECT] + list(d.LANG_ENGLISH))
    page = doc_paragraphs() + bench_page_paragraphs()
    foreign = [t for t, _ in d.LANG_FOREIGN] + [e[0] for e in d.EDGE if e[2] == "russian"]
    mixed = [t for t, _ in d.LANG_MIXED]
    short = list(d.LANG_SHORT)
    out = gate(english + page + foreign + mixed + short)
    i = 0

    def take(n):
        nonlocal i
        part = out[i:i + n]
        i += n
        return part

    failures = 0
    eng, pg, fo, mx, sh = take(len(english)), take(len(page)), take(len(foreign)), take(len(mixed)), take(len(short))

    bad = [(t, f) for t, f in zip(english, eng) if f]
    print(f"english   {len(english) - len(bad)}/{len(english)} fully kept")
    for t, f in bad:
        print(f"  LEFT OUT {f!r}  in  {t[:80]!r}")
    failures += len(bad)

    bad_pg = [(t, f) for t, f in zip(page, pg) if f]
    chars = sum(len(t) for t in page)
    print(f"docs      {len(page) - len(bad_pg)}/{len(page)} paragraphs fully kept ({chars} chars)")
    for t, f in bad_pg:
        print(f"  LEFT OUT {f!r}  in  {t[:80]!r}")
    failures += len(bad_pg)

    def sentences_of(t):
        return [s for s in re.split(r"(?<=[.!?。])\s*", t) if s.strip()]

    missed = 0
    for t, f in zip(foreign, fo):
        left = "".join(f).replace(" ", "")
        whole = t.replace(" ", "")
        if left != whole:
            missed += 1
            print(f"  SENT     {t[:80]!r}  (left out: {f!r})")
    print(f"foreign   {len(foreign) - missed}/{len(foreign)} fully left out")
    failures += missed

    wrong = 0
    for (t, want), f in zip(d.LANG_MIXED, mx):
        if f != want:
            wrong += 1
            print(f"  MIXED    {t[:60]!r}: left out {f!r}, want {want!r}")
    print(f"mixed     {len(mx) - wrong}/{len(mx)} exact")
    failures += wrong

    print(f"short     {sum(1 for f in sh if f)}/{len(sh)} left out (not scored; too short to judge is expected)")
    if verbose:
        for t, f in zip(short, sh):
            print(f"  {'left out' if f else 'sent    '} {t!r}")
    failures += detector_report(english + page, verbose)
    print("PASS" if failures == 0 else f"FAIL: {failures}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
