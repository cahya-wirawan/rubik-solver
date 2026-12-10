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
// Search of the two-phase solver port (S1-05, D-003).
//
// Translated (Rust line numbers in brackets): Solution::append_move [91-128], the move order
// of Solution::to_string [130-161] (as move indices instead of text), get_perm_sym_inv
// [885-894], Coord / Coord2 [896-968], and IdaContext [970-1225]: solve_cubie, the pre-move
// search phase1_pre_moves, phase1, init_phase2 and phase2, including the URF conjugation and
// inverse-state search.
//
// Project code: `Search` holds the IdaContext state per call (so concurrent searches share
// only the read-only tables); `tick` counts nodes and, every 1,024 nodes and at the first,
// checks the cancel flag and the monotonic deadline; the checks marked "project: abort" unwind
// the recursion once that happens. A solution already found by init_phase2 is kept when the
// search is aborted while init_phase2 looks for a shorter phase-2 tail. min_probes is always
// 0 (the Rust default), so the first solution found is returned. Buffers (p1_cubies, mv,
// Solution::moves) are one entry larger than the Rust ones so a 20-move phase 1 cannot
// write past them.
#include <algorithm>

#include "solver_min2phase.h"

namespace rubik::min2phase {

namespace {

constexpr std::array<uint8_t, 18> P2MOVES = {0, 1, 2, 4, 7, 9, 10, 11, 13, 16, 3, 5, 6, 8, 12, 14, 15, 17};

constexpr std::array<std::array<uint8_t, 18>, 6> URF_MOVE = {{
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17},
    {6, 7, 8, 0, 1, 2, 3, 4, 5, 15, 16, 17, 9, 10, 11, 12, 13, 14},
    {3, 4, 5, 6, 7, 8, 0, 1, 2, 12, 13, 14, 15, 16, 17, 9, 10, 11},
    {2, 1, 0, 5, 4, 3, 8, 7, 6, 11, 10, 9, 14, 13, 12, 17, 16, 15},
    {8, 7, 6, 2, 1, 0, 5, 4, 3, 17, 16, 15, 11, 10, 9, 14, 13, 12},
    {5, 4, 3, 8, 7, 6, 2, 1, 0, 14, 13, 12, 17, 16, 15, 11, 10, 9},
}};

void mult(const Cubie &a, const Cubie &b, Cubie &prod) {
    corn_mult(a, b, prod);
    edge_mult(a, b, prod);
}

// ---- Solution [91-161] ----------------------------------------------------------------------

struct Solution {
    int depth1 = 0;
    int urf_idx = 0;
    int premv_len = 0;
    int length = 0;
    std::array<int, 32> moves{};

    void append_move(int cur_move) {
        if (length == 0) {
            moves[static_cast<size_t>(length)] = cur_move;
            length += 1;
            return;
        }

        const int cur_axis = cur_move / 3;
        const int last_axis = moves[static_cast<size_t>(length - 1)] / 3;

        if (cur_axis == last_axis) {
            const int pow = (cur_move % 3 + moves[static_cast<size_t>(length - 1)] % 3 + 1) % 4;
            if (pow == 3) {
                length -= 1;
            } else {
                moves[static_cast<size_t>(length - 1)] = cur_axis * 3 + pow;
            }
            return;
        }

        if (length > 1 && cur_axis % 3 == last_axis % 3 && cur_axis == moves[static_cast<size_t>(length - 2)] / 3) {
            const int pow = (cur_move % 3 + moves[static_cast<size_t>(length - 2)] % 3 + 1) % 4;
            if (pow == 3) {
                moves[static_cast<size_t>(length - 2)] = moves[static_cast<size_t>(length - 1)];
                length -= 1;
            } else {
                moves[static_cast<size_t>(length - 2)] = cur_axis * 3 + pow;
            }
            return;
        }

        moves[static_cast<size_t>(length)] = cur_move;
        length += 1;
    }

    // Rust to_string with verbose = 0: forward for urf < 3, reversed for the inverse states;
    // URF_MOVE maps back to the caller's frame (rows 3-5 also invert each move).
    std::vector<int> to_moves() const {
        std::vector<int> out;
        const auto &map = URF_MOVE[static_cast<size_t>(urf_idx)];
        if (urf_idx < 3) {
            for (int s = 0; s < length; ++s) out.push_back(map[static_cast<size_t>(moves[static_cast<size_t>(s)])]);
        } else {
            for (int s = length - 1; s >= 0; --s) {
                out.push_back(map[static_cast<size_t>(moves[static_cast<size_t>(s)])]);
            }
        }
        return out;
    }
};

// ---- get_perm_sym_inv [885-894] -------------------------------------------------------------

int get_perm_sym_inv(const Tables &t, int idx, int sym, bool is_corner) {
    const int idxi = t.perm_sym_inv[static_cast<size_t>(idx)];
    int result = is_corner ? esym2csym(idxi) : idxi;
    result = (result & 0xfff0) | t.symmult[static_cast<size_t>(result & 0xf)][static_cast<size_t>(sym)];
    return result;
}

size_t at(int v) { return static_cast<size_t>(v); }

// ---- Coord [896-937] ------------------------------------------------------------------------

struct Coord {
    int twst = 0;
    int tsym = 0;
    int flip = 0;
    int fsym = 0;
    int slice = 0;
    int prun = 0;

    int phase1_prun(const Tables &t) const {
        return static_cast<int>(std::max(
            get_pruning(t.slice_twst_prun.data(), at(twst) * N_SLICE + t.slice_conj[at(slice * 8 + tsym)]),
            get_pruning(t.slice_flip_prun.data(), at(flip) * N_SLICE + t.slice_conj[at(slice * 8 + fsym)])));
    }

    int from_cubie(const Tables &t, const Cubie &src) {
        slice = src.get_slice();
        flip = t.flip_raw2sym[at(src.get_flip())];
        fsym = flip & 7;
        flip >>= 3;
        twst = t.twst_raw2sym[at(src.get_twst())];
        tsym = twst & 7;
        twst >>= 3;
        prun = phase1_prun(t);
        return prun;
    }

    int move_prun(const Tables &t, const Coord &src, size_t mv) {
        slice = t.slice_move[at(src.slice) * N_MOVES_P1 + mv];
        flip = t.flip_move[at(src.flip) * N_MOVES_P1 + t.symmove[mv][at(src.fsym)]];
        fsym = (flip & 7) ^ src.fsym;
        flip >>= 3;
        twst = t.twst_move[at(src.twst) * N_MOVES_P1 + t.symmove[mv][at(src.tsym)]];
        tsym = (twst & 7) ^ src.tsym;
        twst >>= 3;
        prun = phase1_prun(t);
        return prun;
    }
};

// ---- Coord2 [939-968] -----------------------------------------------------------------------

struct Coord2 {
    int edge = 0;
    int esym = 0;
    int corn = 0;
    int csym = 0;
    int mid = 0;

    int from_cubie(const Tables &t, const Cubie &src) {
        corn = esym2csym(t.eperm_raw2sym[at(src.get_cperm())]);
        csym = corn & 0xf;
        corn = corn >> 4;
        edge = t.eperm_raw2sym[at(src.get_eperm())];
        esym = edge & 0xf;
        edge = edge >> 4;
        mid = src.get_mperm();
        const int edgei = get_perm_sym_inv(t, edge, esym, false);
        const int corni = get_perm_sym_inv(t, corn, csym, true);
        return static_cast<int>(std::max(
            get_pruning(t.ccomb_eperm_prun.data(),
                        at(edgei >> 4) * N_CCOMB +
                            t.ccomb_conj[at(t.cperm2comb[at(corni >> 4)]) * 16 + t.symmuli[at(edgei & 0xf)][at(corni & 0xf)]]),
            std::max(get_pruning(t.ccomb_eperm_prun.data(),
                                 at(edge) * N_CCOMB +
                                     t.ccomb_conj[at(t.cperm2comb[at(corn)]) * 16 + t.symmuli[at(esym)][at(csym)]]),
                     get_pruning(t.mperm_cperm_prun.data(),
                                 at(corn) * N_MPERM + t.mperm_conj[at(mid) * 16 + at(csym)]))));
    }
};

// ---- IdaContext [970-1225] ------------------------------------------------------------------

class Search {
public:
    Search(const Tables &tables, const SearchLimits &limits) : t_(tables), limits_(limits) {}

    // Rust solve_cubie.
    SearchResult solve_cubie(const Cubie &cc_in, int target_length) {
        Cubie cc1 = cc_in;
        Cubie cc2 = Cubie::identity();
        target_length_ = target_length + 1;
        probes_ = 0;
        for (size_t i = 0; i < 6; ++i) {
            urf_cubies_[i] = cc1;
            corn_mult(t_.symurfi, cc1, cc2);
            edge_mult(t_.symurfi, cc1, cc2);
            corn_mult(cc2, t_.symurf, cc1);
            edge_mult(cc2, t_.symurf, cc1);
            if (i == 2) {
                inv(cc1, cc2);
                cc1 = cc2;
            }
        }
        SearchResult result;
        for (int length1 = 0; length1 < 21; ++length1) {
            length1_ = length1;
            max_depth2_ = std::min(MAX_DEPTH2, target_length_ - length1_ - 1);
            depth1_ = length1_ - premv_len_;
            allow_shorter_ = false;
            for (int urf_idx = 0; urf_idx < 6; ++urf_idx) {
                urf_idx_ = urf_idx;
                const Cubie cc = urf_cubies_[at(urf_idx_)];
                const int ret = phase1_pre_moves(MAX_PREMV_LEN, -30, cc);
                if (ret == 0) {
                    result.status = SearchStatus::found;
                    result.moves = solution_.to_moves();
                    return result;
                }
                if (aborted_) {  // project: abort
                    result.status = SearchStatus::aborted;
                    return result;
                }
            }
        }
        result.status = SearchStatus::not_found;
        return result;
    }

private:
    // Project: node counter with periodic cancel and deadline checks.
    bool tick() {
        if (aborted_) return true;
        if ((nodes_++ & 1023u) == 0) {
            if ((limits_.cancel && limits_.cancel->load(std::memory_order_relaxed)) ||
                std::chrono::steady_clock::now() >= limits_.deadline) {
                aborted_ = true;
            }
        }
        return aborted_;
    }

    int phase1_pre_moves(int maxl, int lm, const Cubie &cc) {
        if (aborted_) return 1;  // project: abort
        premv_len_ = MAX_PREMV_LEN - maxl;
        if (premv_len_ == 0 || ((0667667 >> lm) & 1) == 0) {
            depth1_ = length1_ - premv_len_;
            allow_shorter_ = depth1_ == MIN_P1PRE_LEN && premv_len_ != 0;
            p1_cubies_[0] = cc;
            Coord node;
            if (node.from_cubie(t_, p1_cubies_[0]) <= depth1_) {
                const int ret = phase1(node, depth1_, -1);
                if (ret == 0) return 0;
            }
            if (aborted_) return 1;  // project: abort
        }
        if (maxl == 0 || premv_len_ + MIN_P1PRE_LEN >= length1_) return 1;
        const int skip_moves = maxl == 1 || premv_len_ + 1 + MIN_P1PRE_LEN >= length1_ ? 0227227 : 0;
        Cubie cd = Cubie::identity();
        const int lm_axis = lm / 3;
        for (int m = 0; m < 18; ++m) {
            if (m / 3 == lm_axis || m / 3 == lm_axis - 3 || m / 3 == lm_axis + 3) continue;
            if ((skip_moves & (1 << m)) != 0) continue;
            mult(t_.movecube[at(m)], cc, cd);
            premv_[at(MAX_PREMV_LEN - maxl)] = m;
            const int ret = phase1_pre_moves(maxl - 1, m, cd);
            if (ret == 0) return 0;
            if (aborted_) return 1;  // project: abort
        }
        return 1;
    }

    int phase1(const Coord &node, int maxl, int lm) {
        if (tick()) return 1;  // project: abort
        Coord next_node;
        if (node.prun == 0 && maxl < 5) {
            if (allow_shorter_ || maxl == 0) {
                depth1_ -= maxl;
                const int ret = init_phase2();
                depth1_ += maxl;
                return ret;
            }
            return 1;
        }
        for (int axis = 0; axis < static_cast<int>(N_MOVES_P1); axis += 3) {
            if (axis == lm || axis == lm - 9) continue;
            for (int power = 0; power < 3; ++power) {
                const int m = axis + power;
                const int prun = next_node.move_prun(t_, node, at(m));
                if (prun > maxl) {
                    break;
                } else if (prun == maxl) {
                    continue;
                }
                mv_[at(depth1_ - maxl)] = m;
                valid1_ = std::min(valid1_, depth1_ - maxl);
                const int ret = phase1(next_node, maxl - 1, axis);
                if (ret == 0) return 0;
                if (aborted_) return 1;  // project: abort
                if (ret >= 2) break;
            }
        }
        return 1;
    }

    int init_phase2() {
        if (tick()) return 1;  // project: abort
        probes_ += 1;
        Cubie cc = depth1_ == 0 ? p1_cubies_[0] : Cubie::identity();
        for (int i = valid1_; i < depth1_; ++i) {
            mult(p1_cubies_[at(i)], t_.movecube[at(mv_[at(i)])], cc);
            p1_cubies_[at(i + 1)] = cc;
        }
        valid1_ = depth1_;
        Coord2 node1;
        int prun = node1.from_cubie(t_, cc);
        Coord2 node2;
        if (premv_len_ > 0) {
            const int m = premv_[at(premv_len_ - 1)] / 3 * 3 + 1;
            Cubie cd = Cubie::identity();
            mult(t_.movecube[at(m)], cc, cd);
            prun = std::min(prun, node2.from_cubie(t_, cd));
        }
        if (prun > max_depth2_) return prun - max_depth2_;
        int depth2 = max_depth2_;
        while (depth2 >= prun) {
            int sol_src = 0;
            int ret = phase2(node1, depth2, depth1_, 10);
            if (ret < 0 && premv_len_ > 0 && !aborted_) {
                sol_src = 1;
                ret = phase2(node2, depth2, depth1_, 10);
            }
            if (aborted_) break;  // project: abort, keeping a solution found by an earlier pass
            if (ret < 0) break;
            depth2 -= ret;
            target_length_ = 0;
            solution_.length = 0;
            solution_.urf_idx = urf_idx_;
            solution_.depth1 = depth1_;
            solution_.premv_len = premv_len_;
            for (int i = 0; i < depth1_ + depth2; ++i) solution_.append_move(mv_[at(i)]);
            if (sol_src == 1) solution_.append_move(premv_[at(premv_len_ - 1)] / 3 * 3 + 1);
            for (int i = premv_len_ - 1; i >= 0; --i) solution_.append_move(premv_[at(i)]);
            target_length_ = solution_.length;
            depth2 -= 1;
        }

        if (depth2 != max_depth2_) {
            max_depth2_ = std::min(MAX_DEPTH2, target_length_ - length1_ - 1);
            return probes_ >= min_probes_ ? 0 : 1;
        }
        return 1;
    }

    int phase2(const Coord2 &node, int maxl, int depth, int lm) {
        if (tick()) return -1;  // project: abort
        if (node.edge == 0 && node.corn == 0 && node.mid == 0) return maxl;
        const int move_mask = t_.canon_masks2[at(lm)];
        Coord2 nodex;
        for (size_t m = 0; m < N_MOVES_P2; ++m) {
            if (((move_mask >> m) & 1) != 0) continue;
            nodex.mid = t_.mperm_move[at(node.mid) * N_MOVES_P2 + m];
            nodex.corn = t_.cperm_move[at(node.corn) * N_MOVES_P2 + t_.symmove2[m][at(node.csym)]];
            nodex.csym = t_.symmult[at(nodex.corn & 0xf)][at(node.csym)];
            nodex.corn = nodex.corn >> 4;
            nodex.edge = t_.eperm_move[at(node.edge) * N_MOVES_P2 + t_.symmove2[m][at(node.esym)]];
            nodex.esym = t_.symmult[at(nodex.edge & 0xf)][at(node.esym)];
            nodex.edge = nodex.edge >> 4;
            const int edgei = get_perm_sym_inv(t_, nodex.edge, nodex.esym, false);
            const int corni = get_perm_sym_inv(t_, nodex.corn, nodex.csym, true);
            int prun = static_cast<int>(get_pruning(
                t_.ccomb_eperm_prun.data(),
                at(edgei >> 4) * N_CCOMB +
                    t_.ccomb_conj[at(t_.cperm2comb[at(corni >> 4)]) * 16 + t_.symmuli[at(edgei & 0xf)][at(corni & 0xf)]]));
            if (prun > maxl + 1) {
                return maxl - prun + 1;
            } else if (prun >= maxl) {
                continue;
            }
            prun = static_cast<int>(std::max(
                get_pruning(t_.mperm_cperm_prun.data(),
                            at(nodex.corn) * N_MPERM + t_.mperm_conj[at(nodex.mid) * 16 + at(nodex.csym)]),
                get_pruning(t_.ccomb_eperm_prun.data(),
                            at(nodex.edge) * N_CCOMB +
                                t_.ccomb_conj[at(t_.cperm2comb[at(nodex.corn)]) * 16 + t_.symmuli[at(nodex.esym)][at(nodex.csym)]])));
            if (prun >= maxl) continue;
            const int ret = phase2(nodex, maxl - 1, depth + 1, static_cast<int>(m));
            if (aborted_) return -1;  // project: abort
            if (ret >= 0) {
                mv_[at(depth)] = P2MOVES[m];
                return ret;
            } else if (ret < -2) {
                break;
            }
        }
        return -1;
    }

    const Tables &t_;
    const SearchLimits &limits_;

    std::array<int, 32> mv_{};
    bool allow_shorter_ = false;
    int depth1_ = 0;
    int length1_ = 0;
    int valid1_ = 0;
    int urf_idx_ = 0;
    std::array<Cubie, 21> p1_cubies_{};
    std::array<Cubie, 6> urf_cubies_{};
    std::array<int, 21> premv_{};
    int premv_len_ = 0;
    int max_depth2_ = 0;
    int target_length_ = 0;
    uint64_t probes_ = 0;
    uint64_t min_probes_ = 0;
    Solution solution_;

    // Project: abort state.
    uint64_t nodes_ = 0;
    bool aborted_ = false;
};

}  // namespace

SearchResult search(const Tables &tables, const Cubie &cube, int max_length, const SearchLimits &limits) {
    Search s(tables, limits);
    // Rust solve(): std::cmp::min(25, maxl), maxl being unsigned.
    return s.solve_cubie(cube, std::clamp(max_length, 0, MAX_LENGTH));
}

}  // namespace rubik::min2phase
