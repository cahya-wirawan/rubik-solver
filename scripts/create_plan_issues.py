#!/usr/bin/env python3
"""Create GitHub milestones, labels, and one issue per task in the implementation plan.

Usage:
    scripts/create_plan_issues.py [--dry-run]

Reads the task tables (S0-01 ... S7-06) from the implementation plan and creates:
the eight milestones M0-M7 with the plan's target dates, the `kind: *` labels, and one
issue per task titled "[Sx-yy] ...", with dependencies linked to earlier issues.

Safe to rerun: existing labels and milestones (matched by name) and existing issues
(matched by the "[Sx-yy]" prefix, open or closed) are skipped. It does not update
existing issues. Requires an authenticated `gh` CLI.
"""
import json
import re
import subprocess
import sys
import time
from pathlib import Path

REPO = "cahya-wirawan/rubik-solver"
ROOT = Path(__file__).resolve().parent.parent
PLAN = "docs/Rubiks_Cube_Solver_Implementation_Plan.md"
PLAN_URL = "https://github.com/{}/blob/main/{}".format(REPO, PLAN)
DRY = "--dry-run" in sys.argv

MILESTONES = {
    "S0": ("M0 Foundations", "2027-02-12", "§5"),
    "S1": ("M1 Release 1.0 “Solve”", "2027-08-20", "§5"),
    "S2": ("M2 Release 1.1 “3D and guided fixes”", "2027-11-05", "§5"),
    "S3": ("M3 Release 2.0 “Scan”", "2028-02-25", "§6"),
    "S4": ("M4 Release 2.5 “Practice”", "2028-04-28", "§6"),
    "S5": ("M5 Release 3.0 “Learn”", "2028-07-21", "§6"),
    "S6": ("M6 Release 3.5 “CFOP”", "2028-10-06", "§6"),
    "S7": ("M7 Release 4.0 “Smart cube”", "2028-12-15", "§6"),
}
LABELS = {
    "Core": ("kind: core", "1d76db", "C++ core library work"),
    "App": ("kind: app", "0e8a16", "iOS application work"),
    "Design": ("kind: design", "d876e3", "Screen design and content"),
    "Test": ("kind: test", "fbca04", "Test suites, studies, and verification"),
    "Release": ("kind: release", "b60205", "Release, store, and infrastructure work"),
}


def gh(args, payload=None):
    if DRY and payload is not None:
        return {}
    result = subprocess.run(["gh", "api"] + args + (["--input", "-"] if payload is not None else []),
                            input=json.dumps(payload) if payload is not None else None,
                            capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit("gh api {} failed: {}".format(args, result.stderr))
    return json.loads(result.stdout) if result.stdout.strip() else {}


def parse_plan():
    text = (ROOT / PLAN).read_text(encoding="utf-8")
    goals = {}
    for match in re.finditer(r"^### (M\d) .*?\n\n\*\*Goal\.\*\* (.+)$", text, re.MULTILINE):
        goals["S" + match.group(1)[1]] = match.group(2).strip()
    m7 = re.search(r"^### M7 .*?\n\n(Support one exact model.+)$", text, re.MULTILINE)
    if m7:
        goals["S7"] = m7.group(1).strip()
    tasks = []
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) == 6 and re.match(r"^S\d-\d{2}$", cells[0]) and cells[2] in LABELS:
            tid, task, kind, days, deps, done = cells[0], cells[1], cells[2], cells[3], cells[4], cells[5]
            tasks.append(dict(id=tid, task=task, kind=kind, days=days, done=done,
                              deps=[d.strip() for d in deps.split(",") if re.match(r"^S\d-\d{2}$", d.strip())]))
    return goals, tasks


def short_title(task):
    first = task.split(". ", 1)[0].rstrip(".")
    if len(first) <= 110:
        return first
    return first[:107].rsplit(" ", 1)[0].rstrip(",:;") + "…"


def body(t, numbers, titles):
    ms_name, _, section = MILESTONES[t["id"][:2]]
    deps = "\n".join("- #{} {}".format(numbers[d], d) if d in numbers else "- {}".format(d)
                     for d in t["deps"]) or "None."
    dod = ["- [ ] Merged to `main` with automated tests, and CI is green"]
    if t["kind"] in ("App", "Design"):
        dod.append("- [ ] Checked in both themes, at the largest text size, with VoiceOver, and with "
                   "Reduce Motion. Strings come from the string file")
    if t["kind"] in ("Core", "Test"):
        dod.append("- [ ] Fixtures exist and the oracle agrees where it applies")
    dod.append("- [ ] The “done when” condition is demonstrated on a real device")
    return "\n".join([
        "**Milestone:** {}  ".format(ms_name),
        "**Kind:** {}  ".format(t["kind"]),
        "**Estimate:** {} focused day{}".format(t["days"], "" if t["days"] == "1" else "s"),
        "",
        "### Task",
        "",
        t["task"],
        "",
        "### Done when",
        "",
        "- [ ] " + t["done"],
        "",
        "### Depends on",
        "",
        deps,
        "",
        "### Definition of done (Plan §4.5)",
        "",
        "\n".join(dod),
        "",
        "---",
        "Source: task {} in the [implementation plan]({}) {}. Record actual days against the "
        "estimate when closing.".format(t["id"], PLAN_URL, section),
    ])


def main():
    goals, tasks = parse_plan()
    assert len(tasks) == 86, len(tasks)

    existing_labels = {l["name"] for l in gh(["repos/{}/labels?per_page=100".format(REPO)])}
    for name, color, desc in LABELS.values():
        if name not in existing_labels:
            print("label:", name)
            gh(["repos/{}/labels".format(REPO)], {"name": name, "color": color, "description": desc})

    ms_numbers = {m["title"]: m["number"]
                  for m in gh(["repos/{}/milestones?state=all&per_page=100".format(REPO)])}
    for prefix, (title, due, _) in MILESTONES.items():
        if title not in ms_numbers:
            print("milestone:", title, due, "|", goals.get(prefix, "")[:70])
            created = gh(["repos/{}/milestones".format(REPO)],
                         {"title": title, "due_on": due + "T23:59:59Z", "description": goals.get(prefix, "")})
            ms_numbers[title] = created.get("number", 0)

    issues, page = [], 1
    while True:
        batch = gh(["repos/{}/issues?state=all&per_page=100&page={}".format(REPO, page)])
        issues += batch
        if len(batch) < 100:
            break
        page += 1
    numbers = {}
    for issue in issues:
        m = re.match(r"^\[(S\d-\d{2})\]", issue["title"])
        if m:
            numbers[m.group(1)] = issue["number"]

    for t in tasks:
        title = "[{}] {}".format(t["id"], short_title(t["task"]))
        if t["id"] in numbers:
            continue
        payload = {"title": title, "body": body(t, numbers, None),
                   "milestone": ms_numbers[MILESTONES[t["id"][:2]][0]],
                   "labels": [LABELS[t["kind"]][0]]}
        if DRY:
            print(title, "|", t["kind"], t["days"], "| deps:", t["deps"])
            numbers[t["id"]] = 0
            continue
        created = gh(["repos/{}/issues".format(REPO)], payload)
        numbers[t["id"]] = created["number"]
        print("#{} {}".format(created["number"], title), flush=True)
        time.sleep(2)


if __name__ == "__main__":
    main()
