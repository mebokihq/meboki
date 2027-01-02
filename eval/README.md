# eval — grammar-correction benchmark

Gate for any prompt, model, or post-filter change. Python 3, stdlib only.

## Files

| File | Purpose |
|---|---|
| `dataset.py` | 80 test cases: `ERR` (45 with errors), `OK` (22 correct, must stay unchanged), `CASUAL` (6 chat lines), `EDGE` (7 tricky: non-English, injection, questions), `PARAGRAPH` (5 sentences, 7 errors). Settings sets (58 more, scored separately): `UK_OK` (8), `UK_ERR` (6), `CA_OK` (8) and `CA_ERR` (8) (Canadian, added 2027-01-01), `CHAT` (8), `CHAT_ERR` (6), `LEVEL` (7, expected output per check level), `PROTECT` (7). Language gate sets (no model, `language_report.py`): `LANG_FOREIGN` (14), `LANG_SHORT` (6), `LANG_MIXED` (4), `LANG_ENGLISH` (12). Language detector sets (`language_report.py`): `LANG_DE`, `LANG_NL`, `LANG_IT`, `LANG_ES` (the `ml_cases.jsonl` inputs), `LANG_MIXED_ML` (4, per sentence), `LANG_CONFUSABLE` (8: Afrikaans, Catalan, Portuguese, Swiss, Belgian, Austrian, voseo), `LANG_SHORT_ML` (10 chat lines) |
| `bench.py` | Core runner + prompts (`basic`, `fewshot`, `fewshot-uk` = `Prompt.systemUK`, `fewshot-ca` = `Prompt.systemCA`, `multi` / `multi-uk` / `multi-ca` (Canada) / `multi-ch` = `Prompt.system(for: PromptChoice(shared: true, …))`). Default backend: Ollama (`localhost:11434`). `BENCH_SETTINGS=0` skips the stage 9 sets |
| `bench_ls.py` | Same benchmark against a text-only GGUF via `llama-server` (OpenAI-compatible API); records peak RSS |
| `bench_or.py` | Same benchmark against cloud models via OpenRouter; records billed cost |
| `bench_parallel.py` | Parallel requests (Optimization A3): starts `llama-server` with `-np N --kv-unified` the way the app does, times the long-field page's paragraphs (`docs/bench/long-field-300-fixes.html`) one at a time and N at a time, then runs every benchmark case N at a time (same JSON as `bench_ls.py`) and lists replies that differ from the sequential run (label without `-npN`). `BENCH_KVU=0 BENCH_CTX=16384` tries separate per-slot KV |
| `guard.py` | Applies the post-filters (similarity < 0.75 → drop, style-only change → drop) and reports raw → guarded scores |
| `code_report.py` | Code detector (no automatic check in a field that looks like code): every benchmark input, `LANG_ENGLISH`, the repo's Markdown docs (whole and per section, fenced code removed) and the long-field page must stay prose; the 67 adversarial prose cases in `code_cases.json` must stay prose too; the repo's source files (Swift, Python, shell, JSON, plist, HTML) must count as code. Via `filter/ --code` (`CodeDetector.scan`). No model needed. Also scored: no code block outside fenced code in any prose input, no residual prose in a source file taken for code, and the `mixed` cases (prose and code in one field, truth per line: no prose line inside a block; exposed code and lost prose chars reported). Reports 20-line snippets too (not scored) |
| `language_report.py` | Language gate (Settings › Writing › "Skip text that isn't English"): runs every benchmark input, `LANG_ENGLISH`, the repo's docs and the long-field page (must stay fully English), `LANG_FOREIGN` (fully left out) and `LANG_MIXED` (exactly the foreign sentences) through `LanguageGate` via `filter/ --language`. No model needed. `-v` lists `LANG_SHORT`. Also the language detector (`LanguageDetector`, which picks the post-filters for German, Dutch, Italian and Spanish and splits requests where the language changes): no English input or docs paragraph may be labelled another language, whole or per sentence after the paragraph and field fallbacks (scored); `LANG_DE`…`LANG_ES` inputs with enough letters to judge: ≥ 97% right, ≤ 1% another supported language (scored); confusion matrices raw and after fallbacks; mixed, confusable and short sets (reported; `-v` lists the misses) |
| `language_tune.py` | Replays the detector's rule over a grid of thresholds on recorded recognizer guesses (`filter/ --hypotheses`, with and without hints): per language right / unsure / wrong on judgeable inputs of the dev split, English texts labelled, confusables mislabelled. How `LanguageDetector`'s thresholds were picked (2026-12-08) |
| `ml_cases.jsonl` | 445 German, Dutch, Italian and Spanish cases (`lang`, `kind` err/ok, `cat`, `input`, `refs`, `note`), the same shape and gold rules as the English cases: minimal refs, every reasonable minimal correction listed, style never an error; clean cases test what must not be "fixed" (correct but suspicious grammar, regional standards, chat, code, mixed languages, instructions in the text). Copied from the author's multilingual benchmark (2026-12-08); not yet checked by native speakers, so no public accuracy claim rests on it. Each case has a fixed `split` (dev / test) |
| `ml_split.py` | Assigns that split in place: 60% dev, 40% test, stratified by language and category, seeded by group name. Tune filters and prompt lines on dev only; the gate reads test |
| `bench_ml.py` | Runs `ml_cases.jsonl` through a GGUF with the app's exact request (bundled `llama-server`, `fewshot` prompt, `<text>` tags, temperature 0, seed 1, thinking off, max_tokens = UTF-16 length + 64) → `results_ml/<label>__<prompt>.jsonl` |
| `ml_report.py` | Scores those replies raw and after the app's filters (`ProofreadEngine.process` via `filter/`, default settings, language detected by Core or `--lang-label`), per language: F0.5, precision, recall, errors fully fixed, clean kept, `correct_ok` kept, damaging edits, hijacks shown, replies rejected. `--split dev|test`, `--tool PATH` (an older build for before/after), `--lost LABEL [LANG]` (fixes the filters dropped, wrong edits shown). Also counts language leaks shown (a wrong edit whose new words read as another supported language) and notes replies that failed (Apple's model refusing a language) |
| `results_ml/` | `bench_ml.py` runs, 2026-12-08: Gemma 4 E4B / E2B Q4_0, Qwen3.5 4B Q4_K_M, `fewshot` and `multi`; E4B `multi-ch` on the German cases |
| `results_multi/` | `bench_ls.py` runs of the English cases with `fewshot`, `fewshot-uk`, `multi`, `multi-uk` on the same server build, 2026-12-08 (the English eval gate for the shared prompt) |
| `results_ca/` | `bench_ls.py` runs for the Canadian variant, 2027-01-01: Gemma 4 E4B / E2B Q4_0, all six English and shared prompts. Two models ran side by side (`BENCH_PORT`), so the recorded times are not comparable |
| `rewrite_cases.py`, `rewrite_run.py`, `rewrite_report.py` | Rewrite detection (`RewriteDetector`): 62 extra inputs (local fixes, awkward, harsh), replies recorded from the running llama-server into `results_rewrite_e4b.json`, then scored through Core (`filter/ --rewrite`) together with the benchmark's replies. `-v` lists rewrites, `-t` the ratio table |
| `settings_report.py` | Scores the settings (US/UK/CA, check level, casual, protect) on a `fewshot` + `fewshot-uk` run, through the app's Core code: each reply goes through `ProofreadEngine.process` in the Swift tool `filter/` (`meboki-eval-filter`, built by the script). Also checks that `bench.py`'s prompts are byte-identical to `Prompt.swift`. `--multi` scores the shared prompt's runs (`__multi.json`, `__multi-uk.json`) with the same configs |
| `false_fixes.jsonl`, `false_fixes_report.py` | Regression file of wrong suggestions: each line is one bad fix seen once (a user report or a found pattern), the model reply that caused it and the text the check must give instead. Replayed through `CheckPipeline` with the recorded reply in place of the model (`filter/ --false-fixes`), so the sentence cache, post-filters and settings are the app's; a case with `steps` runs several checks in order (typing, cache reuse). Must stay all ok: run it with every post-filter, cache or prompt change, and add a line for every new wrong suggestion. No model needed |
| `filter/` | That Swift tool (an executable target in `Package.swift`, not part of the app) |
| `runner/` | `meboki-eval-run` (executable target, not part of the app): runs cases through Apple's on-device model (`--apple`, `AppleModelClient`) or llama-server (`--server URL`, the app's `LLMClient`) and times each reply (wall, time to first token with `--stream`, cold and warm first call, `--lanes N` in flight); writes JSON lines with the Mac's chip, RAM and macOS build. `--probe` prints the Mac's facts and whether Apple's model is available (exit 3 if not). Needs no Xcode or Python on the Mac it runs on |
| `export_cases.py` | Writes `cases.jsonl` (every `bench.py` case with a stable id, settings sets and the paragraph) and `page.jsonl` (the long-field page's paragraphs) for the runner |
| `bench_remote.py` | Turns a bench kit's returned `results/` into standard result JSONs in `results_apple/` (runs of `ml_cases.jsonl`, the kit's German/Dutch/Italian/Spanish steps, go to `results_ml/` for `ml_report.py`) (`<label>-<macOS build>__fewshot[-uk].json`), prints the speed table (sentence p50/p90, paragraph, first token, cold/warm, 1/2/4 lanes and how many replies differ, long-field page), then runs `report.py`, `guard.py` and `settings_report.py` |
| `results_apple/` | Apple Intelligence runs (2026-11-20, M1 Pro, build 26B131: 39/45 fixed, 21/22 kept) and the same-Mac Gemma comparison (not run yet) |
| `report.py` | Prints summary per results file; optional model substrings dump mismatches |
| `cloud_report.py` | Cost table for cloud results (prices from `or_models.json`, an OpenRouter `/models` snapshot from 2026-11-14) |
| `results/` | Ollama runs, 2026-11-13 (`<model>__<prompt>.json`) |
| `results_text/` | Text-only `llama-server` runs |
| `results_settings/` | Stage 9 runs, 2026-11-16: shipped Gemma 4 E4B / E2B Q4_0 with `fewshot` and `fewshot-uk`, all 122 cases; catalog Qwen3.5 4B / Llama 3.1 8B Q4_K_M, same prompts |
| `results_parallel/` | Parallel-slot runs, 2026-11-16: shipped Gemma 4 E4B Q4_0, `fewshot`, 1 / 2 / 4 / 8 slots |
| `results_cloud/` | OpenRouter runs, 2026-11-14 |

## Usage

```sh
# Local via Ollama
python3 bench.py results fewshot gemma4:e4b qwen3.5:4b

# Local text-only GGUF via llama-server (default binary: the one bundled in Ollama.app)
LLAMA_SERVER=/path/to/llama-server python3 bench_ls.py results_text gemma4-e4b-text ~/models/gemma-4-E4B-it-Q4_K_M.gguf

# Cloud via OpenRouter (key read from macOS Keychain, service name OPENROUTER_API_KEY)
python3 bench_or.py results_cloud anthropic/claude-haiku-5.5

# Reports
python3 report.py results_text            # raw scores
python3 report.py results_text gemma4     # + mismatches for matching models
python3 guard.py results_text             # scores after post-filters
python3 false_fixes_report.py             # known wrong suggestions stay fixed (-v lists every case)
# Settings (stage 9): record both prompts, then score every setting through Core
LLAMA_SERVER=../Vendor/bin/llama-server python3 bench_ls.py results_settings gemma4-e4b-q4_0-text \
    ~/Library/Application\ Support/Meboki/Models/gemma-4-E4B-it-Q4_0.gguf fewshot,fewshot-uk
python3 settings_report.py results_settings          # add a model substring to list the misses
python3 cloud_report.py results_cloud     # cost per check / per user
# Parallel slots: sequential baseline first, then N slots (compared reply by reply)
python3 bench_parallel.py results_parallel e4b ~/Library/Application\ Support/Meboki/Models/gemma-4-E4B-it-Q4_0.gguf 1
python3 bench_parallel.py results_parallel e4b-np4 ~/Library/Application\ Support/Meboki/Models/gemma-4-E4B-it-Q4_0.gguf 4
```

Store the OpenRouter key once with:

```sh
security add-generic-password -s OPENROUTER_API_KEY -a "$USER" -w
```

## Apple Intelligence on another Mac

Apple's on-device model needs macOS 26 with Apple Intelligence on, so it is measured on a second Mac with no Xcode and no Python. Results depend on the macOS build (Apple updates the model with macOS), so every result carries it.

Here (any Mac with Xcode):

```sh
Scripts/make-bench-kit.sh          # → build/meboki-bench-kit.zip (runner signed ad hoc; MEBOKI_BENCH_IDENTITY=<identity> to sign with one)
```

On the macOS 26 Mac: unzip, then in Terminal

```sh
./run-apple.sh                     # no arguments: quality (US, UK), first token, default guardrails, 2 and 4 lanes, long-field page at 1/2/4
./run-gemma.sh [/Applications/Meboki.app]   # optional: the same cases through that app's llama-server with the downloaded Gemma 4 E2B/E4B
```

Both wrap the run in `caffeinate`, write into `results/` and zip it to `meboki-bench-results.zip`. If macOS blocks the runner after AirDrop or a download: `xattr -dr com.apple.quarantine .` in the kit folder. `run-gemma.sh` starts llama-server with the app's arguments (`-c 8192 -np 4 --kv-unified`) on a free port and stops it on exit.

Back here, one command scores everything:

```sh
python3 eval/bench_remote.py ~/Downloads/meboki-bench-results/results
```

A reply the model refused (guardrails), cut at the output cap, or failed on counts as the input unchanged, as in the app; the speed table lists the error names and counts.

## Before relying on a model file

Re-run `bench_ls.py` on the exact Hugging Face file the catalog points to. Quantizations from different publishers differ slightly.
