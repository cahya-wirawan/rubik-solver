// Translated from min2phase_rust (https://github.com/cs0x7f/min2phase_rust) at commit
// 56ce7d4f65b0d2cc49496c43a7ddfff094b227c1, src/lib.rs.
//
// Copyright (c) 2024 Chen Shuang
//
// MIT License
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.
//
// ---------------------------------------------------------------------------------------------
// Internal interface of the two-phase solver port (S1-05, D-003). Only solver.cpp uses it.
//
// Translated: the packed cubie representation and its products (`Cubie`, `corn_mult`,
// `edge_mult`, `inv`), the constants, the table layout (`Tables`, which merges the Rust
// `StaticContext` and `StaticTables`), and the search entry point (the Rust `IdaContext`).
//
// Project code: `SearchLimits`, `SearchStatus`, `SearchResult` and the `search` signature,
// which replace the Rust string interface (`solve`, "Error N") with a move-index result and
// add the cancellation flag and monotonic deadline the project's solve contract needs
// (TDD §7.3). Facelet parsing and min2phase's own public helpers are not ported: the project's
// cube_model.h / moves.h are the source of truth for states and moves.
//
// Representation (same as the Rust code, and the same numbering and orientation convention as
// cube_model.h, which is Kociemba's): ca[i] = corner piece | orientation << 3 at position i,
// ea[i] = edge piece << 1 | orientation. Products are in the "replaced by" form, a * b = a
// then b, like rubik::multiply.
#pragma once

#include <array>
#include <atomic>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <vector>

namespace rubik::min2phase {

constexpr size_t N_FLIP = 2048;
constexpr size_t N_FLIP_SYM = 336;
constexpr size_t N_TWST = 2187;
constexpr size_t N_TWST_SYM = 324;
constexpr size_t N_SLICE = 495;
constexpr size_t N_PERM = 40320;
constexpr size_t N_PERM_SYM = 2768;
constexpr size_t N_MPERM = 24;
constexpr size_t N_CCOMB = 70;

constexpr size_t N_MOVES_P1 = 18;
constexpr size_t N_MOVES_P2 = 10;
constexpr int MAX_DEPTH2 = 13;
constexpr int MAX_PREMV_LEN = 20;
constexpr int MIN_P1PRE_LEN = 7;
constexpr int MAX_LENGTH = 25;  // the Rust `solve` clamps its length limit to 25

struct Cubie {
    std::array<uint8_t, 8> ca;
    std::array<uint8_t, 12> ea;

    static Cubie identity();
    void reset();
    int cmp(const Cubie &other) const;

    // Coordinates (Rust `impl Cubie` get_* / set_*).
    int get_flip() const;
    void set_flip(int idx);
    int get_twst() const;
    void set_twst(int idx);
    int get_slice() const;
    void set_slice(int idx);
    int get_cperm() const;
    void set_cperm(int idx);
    int get_eperm() const;
    void set_eperm(int idx);
    int get_mperm() const;
    void set_mperm(int idx);
    int get_ccomb() const;
    void set_ccomb(int idx);
};

int esym2csym(int esym);

// prod must not alias a or b.
void corn_mult(const Cubie &a, const Cubie &b, Cubie &prod);
void edge_mult(const Cubie &a, const Cubie &b, Cubie &prod);
void inv(const Cubie &src, Cubie &result);

// Read-only after construction; shared by all searches.
struct Tables {
    // Rust StaticContext.
    std::array<Cubie, 18> movecube;
    std::array<Cubie, 16> symcube;
    std::array<std::array<uint8_t, 16>, 16> symmult;
    std::array<std::array<uint8_t, 16>, 16> symmuli;
    std::array<std::array<uint8_t, 8>, N_MOVES_P1> symmove;
    std::array<std::array<uint8_t, 16>, N_MOVES_P1> symmove2;
    std::array<uint16_t, 11> canon_masks2;
    Cubie symurf;
    Cubie symurfi;

    // Rust StaticTables.
    std::array<uint16_t, N_PERM_SYM> perm_sym_inv;
    std::array<uint8_t, N_PERM_SYM> cperm2comb;
    std::array<uint16_t, N_FLIP_SYM> flip_sym2raw;
    std::array<uint16_t, N_FLIP> flip_raw2sym;
    std::array<uint16_t, N_FLIP_SYM> flip_selfsym;
    std::array<uint16_t, N_TWST_SYM> twst_sym2raw;
    std::array<uint16_t, N_TWST> twst_raw2sym;
    std::array<uint16_t, N_TWST_SYM> twst_selfsym;
    std::array<uint16_t, N_PERM_SYM> eperm_sym2raw;
    std::array<uint16_t, N_PERM> eperm_raw2sym;
    std::array<uint16_t, N_PERM_SYM> eperm_selfsym;
    std::array<uint16_t, N_FLIP_SYM * N_MOVES_P1> flip_move;
    std::array<uint16_t, N_TWST_SYM * N_MOVES_P1> twst_move;
    std::array<uint16_t, N_SLICE * N_MOVES_P1> slice_move;
    std::array<uint16_t, N_SLICE * 8> slice_conj;
    std::array<uint16_t, N_PERM_SYM * N_MOVES_P2> cperm_move;
    std::array<uint16_t, N_PERM_SYM * N_MOVES_P2> eperm_move;
    std::array<uint16_t, N_MPERM * N_MOVES_P2> mperm_move;
    std::array<uint16_t, N_MPERM * 16> mperm_conj;
    std::array<uint16_t, N_CCOMB * N_MOVES_P2> ccomb_move;
    std::array<uint16_t, N_CCOMB * 16> ccomb_conj;
    std::array<uint32_t, N_SLICE * N_FLIP_SYM / 8 + 1> slice_flip_prun;
    std::array<uint32_t, N_SLICE * N_TWST_SYM / 8 + 1> slice_twst_prun;
    std::array<uint32_t, N_CCOMB * N_PERM_SYM / 8 + 1> ccomb_eperm_prun;
    std::array<uint32_t, N_MPERM * N_PERM_SYM / 8 + 1> mperm_cperm_prun;
};

// Builds every table (Rust StaticContext::init + StaticTables::init). Throws on failure
// (allocation, or an internal consistency check). Project code: the heap allocation.
std::unique_ptr<Tables> build_tables();

inline uint32_t get_pruning(const uint32_t *table, size_t index) {
    return (table[index >> 3] >> ((index & 7) << 2)) & 0xf;
}

// Project code from here on: the search interface used by solver.cpp.
struct SearchLimits {
    std::chrono::steady_clock::time_point deadline;
    const std::atomic<bool> *cancel = nullptr;
};

enum class SearchStatus { found, not_found, aborted };

struct SearchResult {
    SearchStatus status = SearchStatus::not_found;
    // Move indices 0..17 in the order U U2 U' R ... B' (rubik::move_from_index), in the
    // caller's frame (URF conjugation and inversion already undone).
    std::vector<int> moves;
};

// Searches for a sequence of at most max_length moves (clamped to 0..25) that solves `cube`,
// i.e. cube * m1 * m2 * ... = identity. `cube` must be a valid, solvable state. Returns
// aborted when the deadline passes or the cancel flag is set before a solution is found.
SearchResult search(const Tables &tables, const Cubie &cube, int max_length, const SearchLimits &limits);

}  // namespace rubik::min2phase
