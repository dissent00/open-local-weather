"""The Discussion backtest — ROADMAP item 200 step 2.

    GROQ_API_KEY=... python tools/probe_discussion.py --link groq [--days 30] [--out discussion.md]
    GEMINI_API_KEY=... python tools/probe_discussion.py --kind gemini --env-prefix GEMINI \\
        --model gemini-3.8-flash --days 8

For each archived day with a served call, newest first: the drivers code
would have built that morning, the Discussion asked of one route, one try,
and the answer audited. Prints per day what came back and why it was
refused; writes each day's drivers beside its discussion to `--out`, which
is what the operator reads. Code checks figures, not insight.

AS OF THAT MORNING. Yesterday's line reads the actuals cache as committed
by that day's forecast run (`forecast: <day>`), not today's: the
reanalysis is revised after the fact, and the backtest must not see what
the run could not. Needs the repository's history (a full checkout); a day
with no such commit falls back to today's cache and says so.

Counted on the ledger under `probe`, like every caller that reaches a
model. The key comes from the environment, never an argument.
"""

import argparse
import json
import subprocess
import sys
import time
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

from openlocalweather.brief import recent_calls, render_drivers  # noqa: E402
from openlocalweather.cli import _build_llm_provider  # noqa: E402
from openlocalweather.config import load_location_config  # noqa: E402
from openlocalweather.llm.schema import DiscussionResponse  # noqa: E402
from openlocalweather.pipeline import attach_spend_cap  # noqa: E402
from openlocalweather.writer import audit_discussion, brief_inputs, build_discussion_prompt  # noqa: E402

ACTUALS_PATH = "data/actuals_cache/actuals.json"


def actuals_as_of(day: str) -> tuple[dict, bool]:
    """The primary point's actuals as that day's forecast run committed
    them, and whether that commit was found."""
    found = subprocess.run(
        ["git", "-C", str(ROOT), "log", "--format=%H", "-1", "--fixed-strings", f"--grep=forecast: {day}"],
        capture_output=True, text=True,
    ).stdout.strip()
    if found:
        shown = subprocess.run(
            ["git", "-C", str(ROOT), "show", f"{found}:{ACTUALS_PATH}"], capture_output=True, text=True,
        )
        if shown.returncode == 0:
            return json.loads(shown.stdout).get("primary") or {}, True
    return json.loads((ROOT / ACTUALS_PATH).read_text()).get("primary") or {}, False


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--link", default=None, help="A link named in location.yaml.")
    parser.add_argument("--kind", default="openai")
    parser.add_argument("--env-prefix", default="LLM")
    parser.add_argument("--base-url", default=None)
    parser.add_argument("--model", default=None)
    parser.add_argument("--days", type=int, default=30)
    parser.add_argument("--pause-s", type=float, default=0, help="Seconds to wait between days.")
    parser.add_argument("--data-dir", default=str(ROOT / "data"))
    parser.add_argument("--config", default=str(ROOT / "config/location.yaml"))
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    location = load_location_config(args.config)
    data_dir = Path(args.data_dir)
    if args.link:
        [link] = [e for e in location.llm_providers if not isinstance(e, str) and e.name == args.link]
        entry = {**link.model_dump(exclude_none=True), "max_attempts": 1, "calls": None}
        entry.pop("max_calls_per_24h", None)
        entry.pop("max_calls_per_run", None)
        args.model = link.model
    else:
        entry = {"kind": args.kind, "name": "probe", "env_prefix": args.env_prefix, "model": args.model,
                 "max_attempts": 1}
        if args.base_url:
            entry["base_url"] = args.base_url
    provider = _build_llm_provider(providers=[entry])
    verify_spend, _ = attach_spend_cap(provider, data_dir, max_calls=location.max_llm_calls_per_24h, purpose="probe")

    entries = {p.stem: json.loads(p.read_text()) for p in sorted(data_dir.glob("log/*.json"))}
    days = [
        p.stem for p in sorted(data_dir.glob("prompts/*.json"), reverse=True)
        if (entries.get(p.stem) or {}).get("served_call")
    ][:args.days]
    system_prompt = build_discussion_prompt(location.primary_place_name)
    print(f"{args.model}: {len(days)} archived days, one request each\n")

    passed = refused = 0
    out = [f"# Discussion backtest — {args.model}\n\nThe system prompt:\n\n```\n{system_prompt}\n```\n"]
    for n, day in enumerate(days):
        if n and args.pause_s:
            time.sleep(args.pause_s)
        archive = json.loads((data_dir / "prompts" / f"{day}.json").read_text())
        inputs = brief_inputs(location, entries[day], archive["issuances"][-1]["user_prompt"])
        actuals, as_of = actuals_as_of(day)
        drivers = render_drivers(inputs, recent_calls(entries, actuals, day))
        if not drivers:
            print(f"  {day}: no drivers")
            continue

        started = time.monotonic()
        try:
            answer = provider.generate(system_prompt, drivers, DiscussionResponse)
        except Exception as e:  # noqa: BLE001 — every failure is a result here
            refused += 1
            print(f"  {day}: REFUSED after {time.monotonic() - started:.0f} s  {type(e).__name__}: {str(e)[:300]}")
            continue
        text = (answer.discussion or "").strip()
        defects = audit_discussion(text, drivers)
        verdict = "passed" if not defects else f"refused: {defects[0]}"
        passed += not defects
        stale = "" if as_of else " (yesterday from today's cache)"
        print(f"  {day}: {verdict}  ({len(text.split())} words, {time.monotonic() - started:.0f} s){stale}")
        out.append(f"## {day} — {verdict}{stale}\n\n```\n{drivers}```\n\n{text}\n")
    verify_spend()

    answered = len(days) - refused
    print(f"\n  {passed}/{answered} answers passed the audit; {refused} of {len(days)} requests refused")
    if args.out:
        Path(args.out).write_text("\n".join(out))
        print(f"  written to {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
