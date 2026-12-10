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
// Table construction of the two-phase solver port (S1-05, D-003).
//
// Translated (statement by statement, Rust line numbers in brackets): Cubie reset/cmp and the
// products [183-237], the permutation and combination coordinates [250-432], esym2csym [434],
// StaticContext::init [467-569], init_sym2raw [572-620], init_move_tables [650-736],
// set_pruning / init_raw_sym_prun [738-838], StaticTables::init [873-882].
//
// Project code: build_tables (heap allocation and the consistency checks that throw), integer
// types chosen so the code is free of narrowing warnings, and unsigned arithmetic where the
// Rust code relies on wrapping shifts (get_nperm / set_nperm).
// Debug printing (#[cfg(debug_assertions)] println!) is not ported.
#include <algorithm>
#include <stdexcept>

#include "solver_min2phase.h"

namespace rubik::min2phase {

// ---- Cubie [183-237] ------------------------------------------------------------------------

Cubie Cubie::identity() {
    Cubie c{};
    c.reset();
    return c;
}

void Cubie::reset() {
    for (size_t i = 0; i < 8; ++i) ca[i] = static_cast<uint8_t>(i);
    for (size_t i = 0; i < 12; ++i) ea[i] = static_cast<uint8_t>(i * 2);
}

int Cubie::cmp(const Cubie &other) const {
    for (size_t i = 0; i < 8; ++i) {
        if (ca[i] != other.ca[i]) return ca[i] - other.ca[i];
    }
    for (size_t i = 0; i < 12; ++i) {
        if (ea[i] != other.ea[i]) return ea[i] - other.ea[i];
    }
    return 0;
}

void corn_mult(const Cubie &a, const Cubie &b, Cubie &prod) {
    for (size_t cn = 0; cn < 8; ++cn) {
        const int av = a.ca[b.ca[cn] & 0x7];
        const int ori_a = av >> 3;
        const int ori_b = b.ca[cn] >> 3;
        int ori = ori_a + (ori_a < 3 ? ori_b : 6 - ori_b);
        ori = ori % 3 + ((ori_a < 3) == (ori_b < 3) ? 0 : 3);
        prod.ca[cn] = static_cast<uint8_t>((av & 0x7) | (ori << 3));
    }
}

void edge_mult(const Cubie &a, const Cubie &b, Cubie &prod) {
    for (size_t ed = 0; ed < 12; ++ed) {
        prod.ea[ed] = static_cast<uint8_t>(a.ea[b.ea[ed] >> 1] ^ (b.ea[ed] & 1));
    }
}

void inv(const Cubie &src, Cubie &result) {
    for (size_t ed = 0; ed < 12; ++ed) {
        result.ea[src.ea[ed] >> 1] = static_cast<uint8_t>((ed * 2) | (src.ea[ed] & 0x1u));
    }
    for (size_t cn = 0; cn < 8; ++cn) {
        result.ca[src.ca[cn] & 0x7] = static_cast<uint8_t>(cn | ((0x20u >> (src.ca[cn] >> 3)) & 0x18u));
    }
}

// ---- Coordinates [250-432] ------------------------------------------------------------------

namespace {

int get_nperm(const uint8_t *arr, int n) {
    int idx = 0;
    uint32_t val = 0x76543210u;
    for (int i = 0; i < n - 1; ++i) {
        const uint32_t v = static_cast<uint32_t>(arr[i]) << 2;
        idx = (n - i) * idx + static_cast<int>((val >> v) & 0xf);
        val -= 0x11111110u << v;
    }
    return idx;
}

void set_nperm(uint8_t *arr, int idx_in, int n) {
    uint32_t idx = static_cast<uint32_t>(idx_in);
    uint32_t extract = 0;
    uint32_t val = 0x76543210u;
    for (uint32_t i = 2; i <= static_cast<uint32_t>(n); ++i) {
        extract = (extract << 4) | (idx % i);
        idx /= i;
    }
    for (int i = 0; i < n - 1; ++i) {
        const uint32_t v = (extract & 0xf) << 2;
        extract >>= 4;
        arr[i] = static_cast<uint8_t>((val >> v) & 0xf);
        const uint32_t m = (1u << v) - 1;
        val = (val & m) | ((val >> 4) & ~m);
    }
    arr[n - 1] = static_cast<uint8_t>(val & 0xf);
}

int get_comb(const uint8_t *arr, int n, int mask) {
    int idx_c = 0;
    int r = 4;
    int cnk = n == 12 ? 330 : 35;
    for (int i = n - 1; i >= 0; --i) {
        if ((arr[i] & 0xc) == mask) {
            idx_c += cnk;
            cnk = cnk * r / std::max(1, i - r + 1);
            r -= 1;
        }
        cnk = cnk * (i - r) / std::max(1, i);
    }
    return idx_c;
}

void set_comb(uint8_t *arr, int idx_c, int n, int mask) {
    int r = 4;
    int fill = n - 1;
    int cnk = n == 12 ? 330 : 35;
    for (int i = n - 1; i >= 0; --i) {
        if (idx_c >= cnk) {
            idx_c -= cnk;
            cnk = cnk * r / std::max(1, i - r + 1);
            r -= 1;
            arr[i] = static_cast<uint8_t>(r | mask);
        } else {
            if ((fill & 0xc) == mask) fill -= 4;
            arr[i] = static_cast<uint8_t>(fill);
            fill -= 1;
        }
        cnk = cnk * (i - r) / std::max(1, i);
    }
}

}  // namespace

int Cubie::get_flip() const {
    int idx = 0;
    for (size_t i = 0; i < 11; ++i) idx = (idx << 1) | (ea[i] & 1);
    return idx;
}

void Cubie::set_flip(int idx) {
    int parity = 0;
    for (int i = 10; i >= 0; --i) {
        const int val = idx & 1;
        idx >>= 1;
        parity ^= val;
        ea[static_cast<size_t>(i)] = static_cast<uint8_t>((ea[static_cast<size_t>(i)] & ~1) | val);
    }
    ea[11] = static_cast<uint8_t>((ea[11] & ~1) | parity);
}

int Cubie::get_twst() const {
    int idx = 0;
    for (size_t i = 0; i < 7; ++i) idx += (idx << 1) + (ca[i] >> 3);
    return idx;
}

void Cubie::set_twst(int idx) {
    int twst = 15;
    for (int i = 6; i >= 0; --i) {
        const int val = idx % 3;
        idx /= 3;
        twst -= val;
        ca[static_cast<size_t>(i)] = static_cast<uint8_t>((ca[static_cast<size_t>(i)] & 0x7) | (val << 3));
    }
    ca[7] = static_cast<uint8_t>((ca[7] & 0x7) | ((twst % 3) << 3));
}

int Cubie::get_slice() const {
    std::array<uint8_t, 12> arr{};
    for (size_t i = 0; i < 12; ++i) arr[i] = static_cast<uint8_t>(ea[i] >> 1);
    return 494 - get_comb(arr.data(), 12, 8);
}

void Cubie::set_slice(int idx) {
    std::array<uint8_t, 12> arr{};
    set_comb(arr.data(), 494 - idx, 12, 8);
    for (size_t i = 0; i < 12; ++i) ea[i] = static_cast<uint8_t>((ea[i] & 1) | (arr[i] << 1));
}

int Cubie::get_cperm() const {
    std::array<uint8_t, 8> arr{};
    for (size_t i = 0; i < 8; ++i) arr[i] = static_cast<uint8_t>(ca[i] & 0x7);
    return get_nperm(arr.data(), 8);
}

void Cubie::set_cperm(int idx) {
    std::array<uint8_t, 8> arr{};
    set_nperm(arr.data(), idx, 8);
    for (size_t i = 0; i < 8; ++i) ca[i] = static_cast<uint8_t>((ca[i] & ~0x7) | arr[i]);
}

int Cubie::get_eperm() const {
    std::array<uint8_t, 8> arr{};
    for (size_t i = 0; i < 8; ++i) arr[i] = static_cast<uint8_t>(ea[i] >> 1);
    return get_nperm(arr.data(), 8);
}

void Cubie::set_eperm(int idx) {
    std::array<uint8_t, 8> arr{};
    set_nperm(arr.data(), idx, 8);
    for (size_t i = 0; i < 8; ++i) ea[i] = static_cast<uint8_t>((ea[i] & 1) | (arr[i] << 1));
}

int Cubie::get_mperm() const {
    std::array<uint8_t, 4> arr{};
    for (size_t i = 8; i < 12; ++i) arr[i - 8] = static_cast<uint8_t>((ea[i] >> 1) & 0x3);
    return get_nperm(arr.data(), 4);
}

void Cubie::set_mperm(int idx) {
    std::array<uint8_t, 4> arr{};
    set_nperm(arr.data(), idx, 4);
    for (size_t i = 8; i < 12; ++i) ea[i] = static_cast<uint8_t>((ea[i] & 1) | ((arr[i - 8] + 8) << 1));
}

int Cubie::get_ccomb() const {
    std::array<uint8_t, 8> arr{};
    for (size_t i = 0; i < 8; ++i) arr[i] = static_cast<uint8_t>(ca[i] & 0x7);
    return get_comb(arr.data(), 8, 0);
}

void Cubie::set_ccomb(int idx) {
    std::array<uint8_t, 8> arr{};
    set_comb(arr.data(), idx, 8, 0);
    for (size_t i = 0; i < 8; ++i) ca[i] = static_cast<uint8_t>((ca[i] & ~0x7) | arr[i]);
}

int esym2csym(int esym) {
    return esym ^ static_cast<int>((0x00dddd00u >> ((static_cast<uint32_t>(esym) & 0xf) << 1)) & 3);
}

// ---- StaticContext::init [467-569] ----------------------------------------------------------

namespace {

constexpr std::array<uint8_t, 18> P2MOVES = {0, 1, 2, 4, 7, 9, 10, 11, 13, 16, 3, 5, 6, 8, 12, 14, 15, 17};

void mult(const Cubie &a, const Cubie &b, Cubie &prod) {
    corn_mult(a, b, prod);
    edge_mult(a, b, prod);
}

void init_context(Tables &t) {
    const std::array<Cubie, 6> movebase = {{
        {{3, 0, 1, 2, 4, 5, 6, 7}, {6, 0, 2, 4, 8, 10, 12, 14, 16, 18, 20, 22}},
        {{20, 1, 2, 8, 15, 5, 6, 19}, {16, 2, 4, 6, 22, 10, 12, 14, 8, 18, 20, 0}},
        {{9, 21, 2, 3, 16, 12, 6, 7}, {0, 19, 4, 6, 8, 17, 12, 14, 3, 11, 20, 22}},
        {{0, 1, 2, 3, 5, 6, 7, 4}, {0, 2, 4, 6, 10, 12, 14, 8, 16, 18, 20, 22}},
        {{0, 10, 22, 3, 4, 17, 13, 7}, {0, 2, 20, 6, 8, 10, 18, 14, 16, 4, 12, 22}},
        {{0, 1, 11, 23, 4, 5, 18, 14}, {0, 2, 4, 23, 8, 10, 12, 21, 16, 18, 7, 15}},
    }};
    for (size_t i = 0; i < 18; ++i) {
        if (i % 3 == 0) {
            t.movecube[i] = movebase[i / 3];
        } else {
            Cubie cc = Cubie::identity();
            mult(t.movecube[i - 1], movebase[i / 3], cc);
            t.movecube[i] = cc;
        }
    }

    const Cubie u4 = {{3, 0, 1, 2, 7, 4, 5, 6}, {6, 0, 2, 4, 14, 8, 10, 12, 23, 17, 19, 21}};
    const Cubie lr2 = {{25, 24, 27, 26, 29, 28, 31, 30}, {4, 2, 0, 6, 12, 10, 8, 14, 18, 16, 22, 20}};
    const Cubie f2 = {{5, 4, 7, 6, 1, 0, 3, 2}, {12, 10, 8, 14, 4, 2, 0, 6, 18, 16, 22, 20}};

    Cubie cc = Cubie::identity();
    Cubie cd = Cubie::identity();
    for (size_t i = 0; i < 16; ++i) {
        t.symcube[i] = cc;
        mult(cc, u4, cd);
        cc = cd;
        if (i % 4 == 3) {
            mult(cc, lr2, cd);
            cc = cd;
        }
        if (i % 8 == 7) {
            mult(cc, f2, cd);
            cc = cd;
        }
    }

    t.symurf = {{8, 20, 13, 17, 19, 15, 22, 10}, {3, 16, 11, 18, 7, 22, 15, 20, 1, 9, 13, 5}};
    t.symurfi = Cubie::identity();
    mult(t.symurf, t.symurf, t.symurfi);

    for (auto &row : t.symmult) row.fill(0);
    for (auto &row : t.symmuli) row.fill(0);
    for (size_t i = 0; i < 16; ++i) {
        for (size_t j = 0; j < 16; ++j) {
            mult(t.symcube[i], t.symcube[j], cc);
            for (size_t k = 0; k < 16; ++k) {
                if (cc.cmp(t.symcube[k]) == 0) {
                    t.symmult[i][j] = static_cast<uint8_t>(k);
                    t.symmuli[k][j] = static_cast<uint8_t>(i);
                }
            }
        }
    }

    std::array<size_t, 18> p2moves_imap{};
    for (size_t i = 0; i < 18; ++i) p2moves_imap[P2MOVES[i]] = i;

    for (auto &row : t.symmove) row.fill(0);
    for (auto &row : t.symmove2) row.fill(0);
    for (size_t i = 0; i < 18; ++i) {
        for (size_t j = 0; j < 16; ++j) {
            mult(t.symcube[j], t.movecube[i], cc);
            mult(cc, t.symcube[t.symmuli[0][j]], cd);
            bool found = false;
            for (size_t k = 0; k < 18; ++k) {
                if (t.movecube[k].cmp(cd) == 0) {
                    t.symmove2[p2moves_imap[i]][j] = static_cast<uint8_t>(p2moves_imap[k]);
                    if (j % 2 == 0) t.symmove[i][j / 2] = static_cast<uint8_t>(k);
                    found = true;
                    break;
                }
            }
            if (!found) throw std::logic_error("min2phase: conjugated move not found");
        }
    }

    for (size_t i = 0; i < 10; ++i) {
        const size_t ix = P2MOVES[i] / 3u;
        t.canon_masks2[i] = 0;
        for (size_t j = 0; j < 10; ++j) {
            const size_t jx = P2MOVES[j] / 3u;
            const unsigned bit = (ix == jx) || ((ix % 3 == jx % 3) && (ix >= jx)) ? 1u : 0u;
            t.canon_masks2[i] = static_cast<uint16_t>(t.canon_masks2[i] | (bit << j));
        }
    }
    t.canon_masks2[10] = 0;
}

// ---- init_sym2raw [572-620] -----------------------------------------------------------------

template <size_t NSym, size_t NRaw>
size_t init_sym2raw(const Tables &t, int coord, std::array<uint16_t, NSym> &sym2raw,
                    std::array<uint16_t, NRaw> &raw2sym, std::array<uint16_t, NSym> &selfsym) {
    Cubie c = Cubie::identity();
    Cubie e = Cubie::identity();
    Cubie d = Cubie::identity();
    const size_t sym_inc = coord >= 2 ? 1 : 2;
    const size_t sym_shift = coord >= 2 ? 0 : 1;
    raw2sym.fill(0);
    selfsym.fill(0);
    sym2raw.fill(0);
    size_t count = 0;
    for (size_t i = 0; i < NRaw; ++i) {
        if (raw2sym[i] != 0) continue;
        if (count >= NSym) throw std::logic_error("min2phase: too many symmetry classes");
        const int raw = static_cast<int>(i);
        switch (coord) {
            case 0: c.set_flip(raw); break;
            case 1: c.set_twst(raw); break;
            default: c.set_eperm(raw); break;
        }
        for (size_t s = 0; s < 16; s += sym_inc) {
            if (coord == 1) {
                corn_mult(t.symcube[t.symmuli[0][s]], c, e);
                corn_mult(e, t.symcube[s], d);
            } else {
                edge_mult(t.symcube[t.symmuli[0][s]], c, e);
                edge_mult(e, t.symcube[s], d);
            }
            int idx = 0;
            switch (coord) {
                case 0: idx = d.get_flip(); break;
                case 1: idx = d.get_twst(); break;
                default: idx = d.get_eperm(); break;
            }
            if (idx == raw) selfsym[count] = static_cast<uint16_t>(selfsym[count] | (1u << (s >> sym_shift)));
            raw2sym[static_cast<size_t>(idx)] = static_cast<uint16_t>(((count << 4) | s) >> sym_shift);
        }
        sym2raw[count] = static_cast<uint16_t>(i);
        count += 1;
    }
    return count;
}

// ---- init_move_tables [650-736] -------------------------------------------------------------

void init_move_tables(Tables &t) {
    Cubie c = Cubie::identity();
    c.reset();

    for (size_t i = 0; i < N_FLIP_SYM; ++i) {
        c.set_flip(t.flip_sym2raw[i]);
        for (size_t j = 0; j < N_MOVES_P1; ++j) {
            Cubie d = Cubie::identity();
            edge_mult(c, t.movecube[j], d);
            t.flip_move[i * N_MOVES_P1 + j] = t.flip_raw2sym[static_cast<size_t>(d.get_flip())];
        }
    }

    for (size_t i = 0; i < N_TWST_SYM; ++i) {
        c.set_twst(t.twst_sym2raw[i]);
        for (size_t j = 0; j < N_MOVES_P1; ++j) {
            Cubie d = Cubie::identity();
            corn_mult(c, t.movecube[j], d);
            t.twst_move[i * N_MOVES_P1 + j] = t.twst_raw2sym[static_cast<size_t>(d.get_twst())];
        }
    }

    for (size_t i = 0; i < N_SLICE; ++i) {
        c.set_slice(static_cast<int>(i));
        for (size_t j = 0; j < N_MOVES_P1; ++j) {
            Cubie d = Cubie::identity();
            edge_mult(c, t.movecube[j], d);
            t.slice_move[i * N_MOVES_P1 + j] = static_cast<uint16_t>(d.get_slice());
        }
        for (size_t j = 0; j < 8; ++j) {
            Cubie e = Cubie::identity();
            Cubie d = Cubie::identity();
            edge_mult(t.symcube[j << 1], c, e);
            edge_mult(e, t.symcube[j << 1], d);
            t.slice_conj[i * 8 + j] = static_cast<uint16_t>(d.get_slice());
        }
    }

    c.reset();
    for (size_t i = 0; i < N_PERM_SYM; ++i) {
        c.set_cperm(t.eperm_sym2raw[i]);
        c.set_eperm(t.eperm_sym2raw[i]);
        for (size_t j = 0; j < N_MOVES_P2; ++j) {
            Cubie d = Cubie::identity();
            mult(c, t.movecube[P2MOVES[j]], d);
            t.cperm_move[i * N_MOVES_P2 + j] =
                static_cast<uint16_t>(esym2csym(t.eperm_raw2sym[static_cast<size_t>(d.get_cperm())]));
            t.eperm_move[i * N_MOVES_P2 + j] = t.eperm_raw2sym[static_cast<size_t>(d.get_eperm())];
        }
        Cubie d = Cubie::identity();
        inv(c, d);
        t.perm_sym_inv[i] = t.eperm_raw2sym[static_cast<size_t>(d.get_eperm())];
        t.cperm2comb[i] = static_cast<uint8_t>(c.get_ccomb());
    }

    for (size_t i = 0; i < N_MPERM; ++i) {
        c.set_mperm(static_cast<int>(i));
        for (size_t j = 0; j < N_MOVES_P2; ++j) {
            Cubie d = Cubie::identity();
            edge_mult(c, t.movecube[P2MOVES[j]], d);
            t.mperm_move[i * N_MOVES_P2 + j] = static_cast<uint16_t>(d.get_mperm());
        }
        for (size_t j = 0; j < 16; ++j) {
            Cubie e = Cubie::identity();
            Cubie d = Cubie::identity();
            edge_mult(t.symcube[j], c, e);
            edge_mult(e, t.symcube[t.symmuli[0][j]], d);
            t.mperm_conj[i * 16 + j] = static_cast<uint16_t>(d.get_mperm());
        }
    }

    for (size_t i = 0; i < N_CCOMB; ++i) {
        c.set_ccomb(static_cast<int>(i));
        for (size_t j = 0; j < N_MOVES_P2; ++j) {
            Cubie d = Cubie::identity();
            corn_mult(c, t.movecube[P2MOVES[j]], d);
            t.ccomb_move[i * N_MOVES_P2 + j] = static_cast<uint16_t>(d.get_ccomb());
        }
        for (size_t j = 0; j < 16; ++j) {
            Cubie e = Cubie::identity();
            Cubie d = Cubie::identity();
            corn_mult(t.symcube[j], c, e);
            corn_mult(e, t.symcube[t.symmuli[0][j]], d);
            t.ccomb_conj[i * 16 + j] = static_cast<uint16_t>(d.get_ccomb());
        }
    }
}

// ---- set_pruning / init_raw_sym_prun [738-838] ----------------------------------------------

void set_pruning(uint32_t *table, size_t index, uint32_t value) {
    table[index >> 3] ^= value << ((index & 7) << 2);
}

void init_raw_sym_prun(uint32_t *prun_table, const uint16_t *raw_move, const uint16_t *raw_conj,
                       const uint16_t *sym_move, const uint16_t *sym_selfsym, size_t n_raw, size_t n_sym,
                       size_t prun_flag) {
    const size_t sym_shift = prun_flag & 0xf;
    const size_t sym_e2c_magic = ((prun_flag >> 4) & 1) == 1 ? 0x00DDDD00 : 0;
    const bool is_phase2 = ((prun_flag >> 5) & 1) == 1;
    const size_t inv_depth = (prun_flag >> 8) & 0xf;
    const size_t max_depth = (prun_flag >> 12) & 0xf;

    const size_t sym_mask = (size_t{1} << sym_shift) - 1;
    const size_t n_entries = n_raw * n_sym;
    const size_t n_moves = is_phase2 ? N_MOVES_P2 : N_MOVES_P1;

    size_t depth = 0;

    for (size_t i = 0; i < n_entries / 8 + 1; ++i) prun_table[i] = 0xffffffffu;
    set_pruning(prun_table, 0, 0xf);

    while (depth < max_depth) {
        const bool inverse = depth > inv_depth;
        const uint32_t select = static_cast<uint32_t>(inverse ? 0xf : depth);
        const uint32_t check = static_cast<uint32_t>(inverse ? depth : 0xf);
        depth += 1;
        const uint32_t xor_val = static_cast<uint32_t>(depth ^ 0xf);
        uint32_t val = 0;
        size_t i = 0;
        while (i < n_entries) {
            if ((i & 7) == 0) {
                val = prun_table[i >> 3];
                if (!inverse && val == 0xffffffffu) {
                    i += 8;
                    continue;
                }
            }

            if ((val & 0xf) != select) {
                i += 1;
                val >>= 4;
                continue;
            }

            const size_t raw = i % n_raw;
            const size_t sym = i / n_raw;

            for (size_t m = 0; m < n_moves; ++m) {
                const size_t symx_full = sym_move[sym * n_moves + m];
                const size_t rawx =
                    raw_conj[(static_cast<size_t>(raw_move[raw * n_moves + m]) << sym_shift) | (symx_full & sym_mask)];
                const size_t symx = symx_full >> sym_shift;
                const size_t idx = symx * n_raw + rawx;
                const uint32_t prun = get_pruning(prun_table, idx);

                if (prun != check) continue;

                if (inverse) {
                    set_pruning(prun_table, i, xor_val);
                    break;
                }

                set_pruning(prun_table, idx, xor_val);
                const size_t base = idx - rawx;

                for (size_t j = 1; j <= 15; ++j) {
                    const size_t ssmask = sym_selfsym[symx];
                    if (((ssmask >> j) & 1) == 0) continue;
                    const size_t idxx =
                        base + raw_conj[(rawx << sym_shift) | (j ^ ((sym_e2c_magic >> (j << 1)) & 3))];
                    if (get_pruning(prun_table, idxx) == check) set_pruning(prun_table, idxx, xor_val);
                }
            }
            i += 1;
            val >>= 4;
        }
    }
}

}  // namespace

// ---- StaticTables::init [873-882], with project checks ---------------------------------------

std::unique_ptr<Tables> build_tables() {
    auto t = std::make_unique<Tables>();
    init_context(*t);
    const size_t flip_count = init_sym2raw(*t, 0, t->flip_sym2raw, t->flip_raw2sym, t->flip_selfsym);
    const size_t twst_count = init_sym2raw(*t, 1, t->twst_sym2raw, t->twst_raw2sym, t->twst_selfsym);
    const size_t perm_count = init_sym2raw(*t, 2, t->eperm_sym2raw, t->eperm_raw2sym, t->eperm_selfsym);
    // Project check: the class counts are fixed by the cube's symmetry; anything else means
    // the tables are wrong and must not be used.
    if (flip_count != N_FLIP_SYM || twst_count != N_TWST_SYM || perm_count != N_PERM_SYM) {
        throw std::logic_error("min2phase: unexpected symmetry class count");
    }
    init_move_tables(*t);
    init_raw_sym_prun(t->slice_twst_prun.data(), t->slice_move.data(), t->slice_conj.data(), t->twst_move.data(),
                      t->twst_selfsym.data(), N_SLICE, N_TWST_SYM, 0x69603);
    init_raw_sym_prun(t->slice_flip_prun.data(), t->slice_move.data(), t->slice_conj.data(), t->flip_move.data(),
                      t->flip_selfsym.data(), N_SLICE, N_FLIP_SYM, 0x69603);
    init_raw_sym_prun(t->ccomb_eperm_prun.data(), t->ccomb_move.data(), t->ccomb_conj.data(), t->eperm_move.data(),
                      t->eperm_selfsym.data(), N_CCOMB, N_PERM_SYM, 0x7c824);
    init_raw_sym_prun(t->mperm_cperm_prun.data(), t->mperm_move.data(), t->mperm_conj.data(), t->cperm_move.data(),
                      t->eperm_selfsym.data(), N_MPERM, N_PERM_SYM, 0x8ea34);
    return t;
}

}  // namespace rubik::min2phase
