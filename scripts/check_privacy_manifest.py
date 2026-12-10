#!/usr/bin/env python3
"""Checks ios/RubikSolver/PrivacyInfo.xcprivacy against the app's sources (TDD §9).

Every required-reason API category the Swift sources use must be declared, and every declared
category must still be used. Tracking stays off and no data types are collected.

    python3 scripts/check_privacy_manifest.py
"""
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = os.path.join(ROOT, "ios", "RubikSolver", "PrivacyInfo.xcprivacy")
SOURCES = [os.path.join(ROOT, "ios"), os.path.join(ROOT, "core", "src")]

# Apple's required-reason categories and source patterns that use them.
CATEGORIES = {
    "NSPrivacyAccessedAPICategoryUserDefaults": r"\bUserDefaults\b|@AppStorage",
    "NSPrivacyAccessedAPICategoryFileTimestamp":
        r"\b(creationDate|modificationDate|contentModificationDateKey|creationDateKey|fileModificationDate)\b"
        r"|\bst_mtime\b|\bstat\(",
    "NSPrivacyAccessedAPICategorySystemBootTime":
        r"\bsystemUptime\b|mach_absolute_time|\bDispatchTime\b|\bContinuousClock\b|SuspendingClock"
        r"|steady_clock|CLOCK_MONOTONIC|Task\.sleep",
    "NSPrivacyAccessedAPICategoryDiskSpace":
        r"volumeAvailableCapacity|systemFreeSize|systemSize\b|statfs|statvfs",
    "NSPrivacyAccessedAPICategoryActiveKeyboards": r"activeInputModes",
}
SKIP_DIRS = {"Tests", "RubikSolverTests", "RubikSolverUITests", "build", ".build", "RubikSolver.xcodeproj"}


def used_categories():
    used = {}
    for base in SOURCES:
        for root, dirs, files in os.walk(base):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for name in files:
                if not name.endswith((".swift", ".cpp", ".h", ".c")):
                    continue
                path = os.path.join(root, name)
                text = open(path, encoding="utf-8").read()
                for category, pattern in CATEGORIES.items():
                    if re.search(pattern, text):
                        used.setdefault(category, os.path.relpath(path, ROOT))
    return used


def main():
    with open(MANIFEST, "rb") as f:
        manifest = plistlib.load(f)
    problems = []
    if manifest.get("NSPrivacyTracking") is not False:
        problems.append("NSPrivacyTracking must be false")
    if manifest.get("NSPrivacyTrackingDomains") or manifest.get("NSPrivacyCollectedDataTypes"):
        problems.append("no tracking domains or collected data types are expected")
    declared = {entry["NSPrivacyAccessedAPIType"]: entry.get("NSPrivacyAccessedAPITypeReasons", [])
                for entry in manifest.get("NSPrivacyAccessedAPITypes", [])}
    used = used_categories()
    for category, example in sorted(used.items()):
        if category not in declared:
            problems.append("{} is used (e.g. {}) but not declared".format(category, example))
    for category, reasons in sorted(declared.items()):
        if category not in used:
            problems.append("{} is declared but no longer used".format(category))
        if not reasons:
            problems.append("{} has no reason code".format(category))
    for p in problems:
        print("privacy manifest: " + p)
    if not problems:
        print("privacy manifest OK: " + ", ".join(sorted(declared)))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
