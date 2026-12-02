"""The Discussion's ask and audit — ROADMAP item 200 step 2. The drivers
are 2026-10-07's, as pinned in spec/vectors/drivers.json."""

import json
from pathlib import Path

import pytest

from openlocalweather.writer import DISCUSSION_WORD_CAP, audit_discussion, build_discussion_prompt

DRIVERS = json.loads((Path(__file__).parents[1] / "spec" / "vectors" / "drivers.json").read_text())["cases"][0]["expected"]


def test_a_discussion_from_the_drivers_passes():
    text = (
        "Storms build toward 17:00 as 4 of 5 models cross the threshold. Highs ease from 31°C to 29°C "
        "by the weekend.\n\nECMWF runs cool here, so the forecast leans on UKMO."
    )

    assert audit_discussion(text, DRIVERS) == []


@pytest.mark.parametrize("text, reason", [
    ("A high near 35°C.", "figures not in the drivers"),
    ("The gfs_seamless model is warm.", "names a model id"),
    ("The DRIVERS show storms.", "brief labels"),
    ("The multi-model blend keeps it dry.", "pipeline words"),
    ("## Today\nStorms.", "carries a heading"),
    ("", "empty"),
    ("Storms, with , and thunder.", "shape"),
])
def test_the_audit_names_each_defect(text, reason):
    assert any(d.startswith(reason) for d in audit_discussion(text, DRIVERS))


def test_the_word_cap_is_enforced():
    assert any("words, cap" in d for d in audit_discussion(" ".join(["storms"] * (DISCUSSION_WORD_CAP + 1)), DRIVERS))


def test_the_prompt_names_the_place_and_the_cap():
    prompt = build_discussion_prompt("Kisumu")

    assert "Kisumu" in prompt and f"At most {DISCUSSION_WORD_CAP} words" in prompt
    assert "gfs_seamless" in prompt, "the id the rule forbids, named as the example"
