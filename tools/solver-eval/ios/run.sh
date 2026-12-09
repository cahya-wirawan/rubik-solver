#!/bin/sh
# Builds the solver benchmark for iOS, runs it once on a connected device, copies the
# results back, and verifies every solution with the oracle.
# Usage: tools/solver-eval/ios/run.sh <device-udid>   (udid from `xcrun devicectl list devices`)
set -eu
DEVICE=${1:?device udid}
HERE=$(cd "$(dirname "$0")" && pwd)
EVAL=$(dirname "$HERE")
OUT="$EVAL/ios-results"
mkdir -p "$OUT"

python3 "$EVAL/gen_states.py" > "$HERE/SolverEval/states.tsv"
cp "$HERE/SolverEval/states.tsv" "$OUT/states.tsv"
(cd "$EVAL" && cargo build --release --lib --target aarch64-apple-ios)
(cd "$HERE" && xcodegen generate --quiet)
xcodebuild -project "$HERE/SolverEval.xcodeproj" -scheme SolverEval -configuration Release \
  -destination "id=$DEVICE" -derivedDataPath "$HERE/build" -allowProvisioningUpdates -quiet build
APP="$HERE/build/Build/Products/Release-iphoneos/SolverEval.app"
BUNDLE=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null

# Cold launch; the app prints SOLVER_EVAL_DONE when finished.
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing --console \
  "$BUNDLE" > "$OUT/console.log" 2>&1 &
PID=$!
while ! grep -q SOLVER_EVAL_DONE "$OUT/console.log"; do
  kill -0 $PID 2>/dev/null || { cat "$OUT/console.log"; exit 1; }
  sleep 2
done
kill $PID 2>/dev/null || true
grep SOLVER_EVAL_DONE "$OUT/console.log"

for f in results.tsv summary.txt; do
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
    --domain-identifier "$BUNDLE" --source "Documents/$f" --destination "$OUT/$f" >/dev/null
done
cat "$OUT/summary.txt"
python3 "$EVAL/verify_results.py" "$OUT/states.tsv" "$OUT/results.tsv"
