#!/usr/bin/env python3
"""Batch-generate study blocks for new fables (moral explained, origin,
did-you-know, discussion questions) using an OpenAI-compatible API
(DeepSeek by default). Writes Resources/fables.new.json — REVIEW IT, then
merge into fables.json by hand.

The output file is marked UNVERIFIED in its meta block: generated factual
claims (origin / didYouKnow) must be checked by a human before shipping —
this audit has caught invented quotes, wrong dates and wrong authors before.

Usage:
    export DEEPSEEK_API_KEY=sk-...
    python3 Scripts/generate_study.py                 # fills missing study blocks
    python3 Scripts/generate_study.py --all           # regenerate every block
"""
import json
import os
import pathlib
import sys
import time
import urllib.error
import urllib.request

BASE_URL = os.environ.get("OPENAI_BASE_URL", "https://api.deepseek.com")
API_KEY = os.environ.get("DEEPSEEK_API_KEY", "")
MODEL = os.environ.get("STUDY_MODEL", "deepseek-chat")
ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "Resources" / "fables.json"
TEMPERATURE = 0.3  # factual content — keep sampling conservative
MAX_ATTEMPTS = 3

# NOTE: DeepSeek's json_object mode requires the word "json" in the prompt —
# keep "STRICT JSON" in SYSTEM.
SYSTEM = (
    "You are a careful children's content editor. You receive a public-domain "
    "Aesop fable. Return STRICT JSON with keys: moralExplained (2-3 sentences, "
    "plain English a parent reads aloud), origin (1-2 sentences, historically "
    "true), didYouKnow (1 sentence, verifiable and specific — if you are not "
    "certain a claim is true, write 'unverified' instead of guessing), "
    "discussionQuestions (exactly 3, open questions for a parent and child "
    "aged 5-9). British English throughout. No markdown, no commentary, JSON only."
)

REQUIRED_STRINGS = ("moralExplained", "origin", "didYouKnow")


def validate(study: dict) -> None:
    if set(study) != set(REQUIRED_STRINGS) | {"discussionQuestions"}:
        raise ValueError(f"bad keys: {sorted(study)}")
    for key in REQUIRED_STRINGS:
        if not isinstance(study[key], str) or not study[key].strip():
            raise ValueError(f"{key} must be a non-empty string")
    qs = study["discussionQuestions"]
    if (
        not isinstance(qs, list)
        or len(qs) != 3
        or not all(isinstance(q, str) and q.strip() for q in qs)
    ):
        raise ValueError("discussionQuestions must be 3 non-empty strings")


def generate(fable: dict) -> dict:
    prompt = json.dumps(
        {"title": fable["title"], "moral": fable["moral"], "text": fable["body"]},
        ensure_ascii=False,
    )
    payload = json.dumps(
        {
            "model": MODEL,
            "messages": [
                {"role": "system", "content": SYSTEM},
                {"role": "user", "content": prompt},
            ],
            "temperature": TEMPERATURE,
            "response_format": {"type": "json_object"},
        }
    ).encode()
    last_error: Exception | None = None
    for attempt in range(1, MAX_ATTEMPTS + 1):
        try:
            req = urllib.request.Request(
                f"{BASE_URL}/chat/completions",
                data=payload,
                headers={
                    "Content-Type": "application/json",
                    "Authorization": f"Bearer {API_KEY}",
                    "User-Agent": "scroll-fables-content/1.0",
                },
            )
            with urllib.request.urlopen(req, timeout=90) as res:
                body = json.loads(res.read())
            choice = body["choices"][0]
            if choice.get("finish_reason") != "stop":
                raise ValueError(
                    f"truncated response (finish_reason={choice.get('finish_reason')})"
                )
            study = json.loads(choice["message"]["content"])
            validate(study)
            return study
        except (urllib.error.URLError, urllib.error.HTTPError, KeyError, ValueError) as err:
            last_error = err
            status = getattr(err, "code", None)
            if isinstance(status, int) and status not in (429, 500, 502, 503, 504):
                break  # non-retryable API error
            if attempt < MAX_ATTEMPTS:
                time.sleep(2 ** attempt)
    raise RuntimeError(f"generation failed after {MAX_ATTEMPTS} attempts: {last_error}")


def main() -> None:
    if not API_KEY:
        sys.exit("Set DEEPSEEK_API_KEY (or OPENAI_BASE_URL + STUDY_MODEL).")
    regenerate_all = "--all" in sys.argv
    data = json.loads(SRC.read_text(encoding="utf-8"))
    generated: list[str] = []
    failed: list[str] = []
    out = []
    for fable in data["fables"]:
        study = fable.get("study")
        has_study = isinstance(study, dict) and set(study) == set(
            REQUIRED_STRINGS
        ) | {"discussionQuestions"}
        if has_study and not regenerate_all:
            out.append(fable)
            print(f"  keep  {fable['id']}")
            continue
        print(f"  gen   {fable['id']} …", flush=True)
        try:
            fable["study"] = generate(fable)
            generated.append(fable["id"])
            out.append(fable)
        except RuntimeError as err:
            if study is not None:
                print(f"        kept existing study block: {err}")
                out.append(fable)
            else:
                failed.append(fable["id"])
                print(f"        FAILED: {err}")
    meta = dict(data.get("meta", {}))
    meta["_review"] = "UNVERIFIED — human review required before shipping"
    dest = ROOT / "Resources" / "fables.new.json"
    dest.write_text(
        json.dumps({"meta": meta, "fables": out}, indent=2, ensure_ascii=False),
        encoding="utf-8",
    )
    if generated:
        print("\n⚠  UNVERIFIED CONTENT — human review required. Check every")
        print("   origin / didYouKnow claim in these fables before shipping:")
        for fid in generated:
            print(f"   - {fid}")
    if failed:
        print(f"\n✗ {len(failed)} fable(s) could not be generated: {', '.join(failed)}")
    print(f"\nWrote {dest} — review, then replace fables.json.")


if __name__ == "__main__":
    main()
