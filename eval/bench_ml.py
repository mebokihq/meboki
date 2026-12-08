"""Runs the German, Dutch, Italian and Spanish cases (ml_cases.jsonl) through a GGUF model with the app's request.

usage: bench_ml.py OUTDIR LABEL GGUF_PATH [--prompt fewshot] [--split dev|test] [--langs de,nl]

Starts the bundled llama-server (LLAMA_SERVER, default Vendor/bin/llama-server) and sends every case exactly as the
app's `LLMClient` does: the system prompt (`fewshot` = `Prompt.system` for US English, checked byte-identical by
settings_report.py), the text in <text> tags, temperature 0, seed 1, thinking off, max_tokens = UTF-16 length + 64.
Writes OUTDIR/<LABEL>__<prompt>.jsonl: a meta line, then one row per case {"id", "lang", "kind", "input",
"output", "wall", "truncated"}. ml_report.py scores the replies after the app's filters.
"""
import json, os, platform, subprocess, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from bench import PROMPTS, WRAPPED

LS = os.environ.get("LLAMA_SERVER", os.path.join(ROOT, "Vendor", "bin", "llama-server"))
PORT = 18081
URL = f"http://127.0.0.1:{PORT}/v1/chat/completions"


def utf16_len(s):
    return len(s.encode("utf-16-le")) // 2


def call(prompt_key, text):
    user = f"<text>{text}</text>" if prompt_key in WRAPPED else text
    body = {
        "messages": [{"role": "system", "content": PROMPTS[prompt_key]}, {"role": "user", "content": user}],
        "temperature": 0, "seed": 1, "max_tokens": utf16_len(text) + 64,
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(URL, data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    t = time.time()
    with urllib.request.urlopen(req, timeout=600) as r:
        d = json.load(r)
    choice = d["choices"][0]
    return choice["message"]["content"] or "", time.time() - t, choice.get("finish_reason") == "length"


def arg(name, default=None):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


def main():
    pos = [a for i, a in enumerate(sys.argv[1:], 1) if not a.startswith("--") and not sys.argv[i - 1].startswith("--")]
    if len(pos) != 3:
        sys.exit(__doc__)
    outdir, label, gguf = pos
    prompt = arg("--prompt", "fewshot")
    split = arg("--split")
    langs = set(filter(None, (arg("--langs") or "").split(",")))
    cases = [json.loads(l) for l in open(os.path.join(HERE, "ml_cases.jsonl"), encoding="utf-8") if l.strip()]
    cases = [c for c in cases if (not split or c["split"] == split) and (not langs or c["lang"] in langs)]
    os.makedirs(outdir, exist_ok=True)
    out_path = os.path.join(outdir, f"{label}__{prompt}.jsonl")
    server = subprocess.Popen([LS, "--model", gguf, "--port", str(PORT), "--host", "127.0.0.1", "-c", "8192", "-np", "1",
                               "--jinja", "--no-webui", "-ngl", "999"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(240):
            try:
                if b"ok" in urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=2).read():
                    break
            except Exception:
                pass
            time.sleep(0.5)
        with open(out_path, "w", encoding="utf-8") as f:
            meta = {"type": "meta", "label": f"{label}__{prompt}", "backend": "gguf", "model": os.path.basename(gguf),
                    "machine": platform.machine(), "date": time.strftime("%Y-%m-%d")}
            f.write(json.dumps(meta, ensure_ascii=False) + "\n")
            for i, c in enumerate(cases, 1):
                row = {"type": "row", "id": c["id"], "lang": c["lang"], "kind": c["kind"], "input": c["input"]}
                try:
                    out, wall, truncated = call(prompt, c["input"])
                    row.update(output=out, wall=wall, truncated=truncated)
                except Exception as e:  # recorded, scored as unchanged (what the app does)
                    row.update(output="", error=str(e))
                f.write(json.dumps(row, ensure_ascii=False) + "\n")
                f.flush()
                if i % 50 == 0:
                    print(f"  {label}: {i}/{len(cases)}", flush=True)
    finally:
        server.terminate()
        server.wait()
    print(f"wrote {out_path}")


if __name__ == "__main__":
    main()
