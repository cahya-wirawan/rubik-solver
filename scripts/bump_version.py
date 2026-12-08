#!/usr/bin/env python3
"""Bump the product version and roll the changelog.

Usage:
    scripts/bump_version.py (major | minor | patch | X.Y.Z) [--date YYYY-MM-DD] [--dry-run] [--allow-dirty]

Updates VERSION, turns the "## [Unreleased]" section of CHANGELOG.md into a dated
release section, opens a fresh empty Unreleased section, and rewrites the
comparison links at the bottom. Does not commit or tag. See docs/VERSIONING.md.
"""

import argparse
import datetime
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_FILE = ROOT / "VERSION"
CHANGELOG = ROOT / "CHANGELOG.md"
SEMVER = re.compile(r"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
UNRELEASED_HEADING = "## [Unreleased]"


def fail(message):
    print("error: " + message, file=sys.stderr)
    sys.exit(1)


def parse(version):
    match = SEMVER.match(version)
    if not match:
        fail("'{}' is not a plain MAJOR.MINOR.PATCH version".format(version))
    return tuple(int(part) for part in match.groups())


def next_version(current, spec):
    major, minor, patch = current
    if spec == "major":
        return (major + 1, 0, 0)
    if spec == "minor":
        return (major, minor + 1, 0)
    if spec == "patch":
        return (major, minor, patch + 1)
    new = parse(spec)
    if new <= current:
        fail("new version {} must be greater than current {}".format(
            fmt(new), fmt(current)))
    return new


def fmt(version):
    return "{}.{}.{}".format(*version)


def repo_url(text):
    match = re.search(r"^\[Unreleased\]:\s*(https://github\.com/[^/\s]+/[^/\s]+)", text, re.MULTILINE)
    if not match:
        fail("could not find the [Unreleased] link to the GitHub repository in CHANGELOG.md")
    return match.group(1)


def roll_changelog(text, old, new, date):
    start = text.find(UNRELEASED_HEADING)
    if start < 0:
        fail("CHANGELOG.md has no '{}' section".format(UNRELEASED_HEADING))
    body_start = start + len(UNRELEASED_HEADING)
    next_heading = text.find("\n## [", body_start)
    link_block = re.search(r"^\[Unreleased\]:", text, re.MULTILINE)
    body_end = next_heading if next_heading >= 0 else link_block.start()
    body = text[body_start:body_end].strip()
    if not body:
        fail("the Unreleased section is empty; add entries before releasing")

    release = "{}\n\n## [{}] - {}\n\n{}\n".format(UNRELEASED_HEADING, new, date, body)
    text = text[:start] + release + "\n" + text[body_end:].lstrip("\n")

    url = repo_url(text)
    if old == "0.0.0":  # first release: nothing to compare against
        new_link = "[{new}]: {url}/releases/tag/v{new}"
    else:
        new_link = "[{new}]: {url}/compare/v{old}...v{new}"
    text = re.sub(
        r"^\[Unreleased\]:.*$",
        ("[Unreleased]: {url}/compare/v{new}...HEAD\n" + new_link).format(url=url, new=new, old=old),
        text,
        count=1,
        flags=re.MULTILINE,
    )
    return text


def working_tree_clean():
    result = subprocess.run(
        ["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True)
    return result.returncode == 0 and not result.stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version", help="major, minor, patch, or an explicit X.Y.Z")
    parser.add_argument("--date", default=datetime.date.today().isoformat(),
                        help="release date (default: today)")
    parser.add_argument("--dry-run", action="store_true", help="print the result, write nothing")
    parser.add_argument("--allow-dirty", action="store_true",
                        help="skip the clean-working-tree check")
    args = parser.parse_args()

    if not re.match(r"^\d{4}-\d{2}-\d{2}$", args.date):
        fail("--date must be YYYY-MM-DD")

    current = parse(VERSION_FILE.read_text().strip())
    new = next_version(current, args.version)
    old_s, new_s = fmt(current), fmt(new)

    changelog = CHANGELOG.read_text()
    if "## [{}]".format(new_s) in changelog:
        fail("CHANGELOG.md already has a section for {}".format(new_s))
    rolled = roll_changelog(changelog, old_s, new_s, args.date)

    if args.dry_run:
        print("{} -> {}\n".format(old_s, new_s))
        print(rolled)
        return

    if not args.allow_dirty and not working_tree_clean():
        fail("working tree is not clean; commit or stash first (or pass --allow-dirty)")

    VERSION_FILE.write_text(new_s + "\n")
    CHANGELOG.write_text(rolled)
    print("Bumped {} -> {}. Next:".format(old_s, new_s))
    print('  git commit -am "Release v{0}" && git tag -a v{0} -m "v{0}"'.format(new_s))


if __name__ == "__main__":
    main()
