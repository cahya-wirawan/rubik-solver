#!/usr/bin/env python3
"""App size check (TDD §10: <= 75 MB compressed download per device).

Measures a Release device build of the app: the bundle on disk and a zip of it, which stands
in for the store's compressed download (App Store thinning and encryption change the real
figure slightly; App Store Connect's size report is the final check, release checklist §6).

    python3 scripts/size_check.py build/ios-release/Build/Products/Release-iphoneos/RubikSolver.app
"""
import os
import subprocess
import sys
import tempfile

BUDGET_MB = 75.0


def bundle_bytes(path):
    total = 0
    for root, _, files in os.walk(path):
        for name in files:
            full = os.path.join(root, name)
            if not os.path.islink(full):
                total += os.path.getsize(full)
    return total


def compressed_bytes(path):
    with tempfile.TemporaryDirectory() as tmp:
        archive = os.path.join(tmp, "app.zip")
        subprocess.run(["ditto", "-c", "-k", "--keepParent", path, archive], check=True)
        return os.path.getsize(archive)


def main(argv):
    if len(argv) != 2 or not os.path.isdir(argv[1]):
        print(__doc__.strip())
        return 2
    app = argv[1]
    mb = 1024 * 1024
    raw, packed = bundle_bytes(app) / mb, compressed_bytes(app) / mb
    print("{}: {:.1f} MB on disk, {:.1f} MB compressed (budget {:.0f} MB)".format(
        os.path.basename(app), raw, packed, BUDGET_MB))
    if packed > BUDGET_MB:
        print("FAIL: over the TDD §10 size budget")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
