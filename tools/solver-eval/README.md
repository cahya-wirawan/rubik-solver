# Solver evaluation (S0-03, decision D-003)

Desktop benchmark of the candidate two-phase solver
[`cs0x7f/min2phase_rust`](https://github.com/cs0x7f/min2phase_rust), pinned in `Cargo.toml` to
the commit whose MIT licence was read. Not part of the app and not built by CI.

```sh
cd tools/solver-eval
python3 gen_states.py > states.tsv                 # seeded corpus from the oracle
cargo run --release -- states.tsv > results.tsv    # init time and memory on stderr
python3 verify_results.py states.tsv results.tsv   # oracle replay of every solution + summary
```

The harness times the first `solve` call (which builds the tables), then solves every state
with a 21-move and then a 20-move limit. `verify_results.py` replays each solution with the
independent oracle and fails if any does not reach the solved state.

On an iPhone (needs `rustup target add aarch64-apple-ios`, XcodeGen, and signing as in
`docs/apple-setup.md` §0):

```sh
tools/solver-eval/ios/run.sh <device-udid>   # udid from `xcrun devicectl list devices`
```

It builds the same benchmark as a static library inside a throwaway app (`ios/`), runs it once
on the device, copies `results.tsv` and `summary.txt` back to `ios-results/`, and runs
`verify_results.py`. A free Personal Team allows three sideloaded apps per device; remove one
if the install is refused. Results are recorded in
[D-003](../../docs/DECISIONS.md#d-003-solver-adapt-or-write).
