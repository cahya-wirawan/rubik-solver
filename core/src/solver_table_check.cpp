#include "solver_table_check.h"

#include <type_traits>

namespace rubik::min2phase {

namespace {

class Fnv1a {
public:
    template <typename T>
    void add(T value) {
        static_assert(std::is_unsigned<T>::value, "unsigned table values only");
        for (size_t i = 0; i < sizeof(T); ++i) {
            hash_ ^= static_cast<uint8_t>(value >> (8 * i));
            hash_ *= 1099511628211ULL;
        }
    }

    template <typename T, size_t N>
    void add(const std::array<T, N> &values) {
        for (const T &v : values) add(v);
    }

    void add(const Cubie &c) {
        add(c.ca);
        add(c.ea);
    }

    template <size_t N>
    void add(const std::array<Cubie, N> &values) {
        for (const Cubie &c : values) add(c);
    }

    template <typename T, size_t N, size_t M>
    void add(const std::array<std::array<T, M>, N> &values) {
        for (const auto &row : values) add(row);
    }

    uint64_t value() const { return hash_; }

private:
    uint64_t hash_ = 14695981039346656037ULL;
};

template <typename T, size_t N>
bool all_below(const std::array<T, N> &values, size_t bound) {
    for (const T &v : values) {
        if (static_cast<size_t>(v) >= bound) return false;
    }
    return true;
}

}  // namespace

// Pinned from a verified build (all corpus states solved and replayed by the oracle). CI checks
// it on Linux x86-64 with GCC and Clang; the local build checks it on Apple silicon.
const uint64_t kExpectedTableChecksum = 0x9fd3402ffb1c4e8cULL;

uint64_t table_checksum(const Tables &t) {
    Fnv1a h;
    h.add(t.movecube);
    h.add(t.symcube);
    h.add(t.symmult);
    h.add(t.symmuli);
    h.add(t.symmove);
    h.add(t.symmove2);
    h.add(t.canon_masks2);
    h.add(t.symurf);
    h.add(t.symurfi);
    h.add(t.perm_sym_inv);
    h.add(t.cperm2comb);
    h.add(t.flip_sym2raw);
    h.add(t.flip_raw2sym);
    h.add(t.flip_selfsym);
    h.add(t.twst_sym2raw);
    h.add(t.twst_raw2sym);
    h.add(t.twst_selfsym);
    h.add(t.eperm_sym2raw);
    h.add(t.eperm_raw2sym);
    h.add(t.eperm_selfsym);
    h.add(t.flip_move);
    h.add(t.twst_move);
    h.add(t.slice_move);
    h.add(t.slice_conj);
    h.add(t.cperm_move);
    h.add(t.eperm_move);
    h.add(t.mperm_move);
    h.add(t.mperm_conj);
    h.add(t.ccomb_move);
    h.add(t.ccomb_conj);
    h.add(t.slice_flip_prun);
    h.add(t.slice_twst_prun);
    h.add(t.ccomb_eperm_prun);
    h.add(t.mperm_cperm_prun);
    return h.value();
}

bool table_bounds_ok(const Tables &t) {
    // Symmetry representatives are raw coordinates.
    return all_below(t.flip_sym2raw, N_FLIP) && all_below(t.twst_sym2raw, N_TWST) &&
           all_below(t.eperm_sym2raw, N_PERM) && all_below(t.cperm2comb, N_CCOMB) &&
           all_below(t.slice_move, N_SLICE) && all_below(t.mperm_move, N_MPERM) &&
           all_below(t.ccomb_move, N_CCOMB);
}

bool verify_tables(const Tables &tables) {
    return table_bounds_ok(tables) && table_checksum(tables) == kExpectedTableChecksum;
}

}  // namespace rubik::min2phase
