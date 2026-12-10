# Third-party licences

Code from other projects that ships in the app, with its licence. Every `*.txt` here is bundled
into the app and shown in full on Settings › Data › Open-source licences (`LicencesView`); add the
licence text in the same change that adds the code.

| Dependency | Pinned commit | Licence | Licence text | Files derived from it |
| --- | --- | --- | --- | --- |
| [min2phase_rust](https://github.com/cs0x7f/min2phase_rust), Copyright (c) 2024 Chen Shuang | `56ce7d4f65b0d2cc49496c43a7ddfff094b227c1` | MIT | [min2phase_rust.txt](min2phase_rust.txt) | `core/src/solver_min2phase.h`, `core/src/solver_tables.cpp`, `core/src/solver_search.cpp` (C++17 translation of `src/lib.rs`; decision D-003) |

Each derived file starts with the copyright notice and the full licence text and says which
parts are translated and which are project code.
