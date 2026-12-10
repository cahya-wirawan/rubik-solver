#include "cube_model.h"

namespace rubik {

namespace {

// Facelet index names: U1..U9 = 0..8, then R, F, D, L, B (Kociemba's numbering, TDD §13).
enum : uint8_t {
    U1, U2, U3, U4, U5, U6, U7, U8, U9,
    R1, R2, R3, R4, R5, R6, R7, R8, R9,
    F1, F2, F3, F4, F5, F6, F7, F8, F9,
    D1, D2, D3, D4, D5, D6, D7, D8, D9,
    L1, L2, L3, L4, L5, L6, L7, L8, L9,
    B1, B2, B3, B4, B5, B6, B7, B8, B9
};

bool is_up_or_down(char c) { return c == 'U' || c == 'D'; }

}  // namespace

const std::array<std::array<uint8_t, 3>, kCornerCount> kCornerFacelets = {{
    {U9, R1, F3}, {U7, F1, L3}, {U1, L1, B3}, {U3, B1, R3},
    {D3, F9, R7}, {D1, L9, F7}, {D7, B9, L7}, {D9, R9, B7},
}};

const std::array<std::array<uint8_t, 2>, kEdgeCount> kEdgeFacelets = {{
    {U6, R2}, {U8, F2}, {U4, L2}, {U2, B2}, {D6, R8}, {D2, F8},
    {D4, L8}, {D8, B8}, {F6, R4}, {F4, L6}, {B6, L4}, {B4, R6},
}};

const std::array<std::array<char, 3>, kCornerCount> kCornerColors = {{
    {'U', 'R', 'F'}, {'U', 'F', 'L'}, {'U', 'L', 'B'}, {'U', 'B', 'R'},
    {'D', 'F', 'R'}, {'D', 'L', 'F'}, {'D', 'B', 'L'}, {'D', 'R', 'B'},
}};

const std::array<std::array<char, 2>, kEdgeCount> kEdgeColors = {{
    {'U', 'R'}, {'U', 'F'}, {'U', 'L'}, {'U', 'B'}, {'D', 'R'}, {'D', 'F'},
    {'D', 'L'}, {'D', 'B'}, {'F', 'R'}, {'F', 'L'}, {'B', 'L'}, {'B', 'R'},
}};

CubieCube CubieCube::solved() {
    CubieCube c{};
    for (uint8_t i = 0; i < kCornerCount; ++i) c.cp[i] = i;
    for (uint8_t i = 0; i < kEdgeCount; ++i) c.ep[i] = i;
    return c;
}

bool CubieCube::operator==(const CubieCube &other) const {
    return cp == other.cp && co == other.co && ep == other.ep && eo == other.eo;
}

Facelets to_facelets(const CubieCube &cube) {
    Facelets f{};
    for (size_t face = 0; face < kFaceLetters.size(); ++face) f[9 * face + 4] = kFaceLetters[face];
    for (size_t i = 0; i < kCornerCount; ++i) {
        for (size_t k = 0; k < 3; ++k) {
            f[kCornerFacelets[i][(k + cube.co[i]) % 3]] = kCornerColors[cube.cp[i]][k];
        }
    }
    for (size_t i = 0; i < kEdgeCount; ++i) {
        for (size_t k = 0; k < 2; ++k) {
            f[kEdgeFacelets[i][(k + cube.eo[i]) % 2]] = kEdgeColors[cube.ep[i]][k];
        }
    }
    return f;
}

PieceReading read_pieces(const Facelets &f) {
    PieceReading r{};
    for (size_t i = 0; i < kCornerCount; ++i) {
        r.corner[i] = kNoPiece;
        const auto &slots = kCornerFacelets[i];
        int up_down = 0;
        size_t ori = 0;
        for (size_t k = 0; k < 3; ++k) {
            if (is_up_or_down(f[slots[k]])) {
                ++up_down;
                ori = k;
            }
        }
        if (up_down != 1) continue;
        // Reading clockwise from the U/D sticker must give the piece's colours in order; a
        // reflected corner has the right colours in the wrong cyclic order and fits nothing.
        for (size_t j = 0; j < kCornerCount; ++j) {
            const auto &colors = kCornerColors[j];
            if (f[slots[ori]] == colors[0] && f[slots[(ori + 1) % 3]] == colors[1] &&
                f[slots[(ori + 2) % 3]] == colors[2]) {
                r.corner[i] = static_cast<int8_t>(j);
                r.co[i] = static_cast<uint8_t>(ori);
                break;
            }
        }
    }
    for (size_t i = 0; i < kEdgeCount; ++i) {
        r.edge[i] = kNoPiece;
        const char a = f[kEdgeFacelets[i][0]];
        const char b = f[kEdgeFacelets[i][1]];
        for (size_t j = 0; j < kEdgeCount; ++j) {
            const auto &colors = kEdgeColors[j];
            if (a == colors[0] && b == colors[1]) {
                r.edge[i] = static_cast<int8_t>(j);
                r.eo[i] = 0;
                break;
            }
            if (a == colors[1] && b == colors[0]) {
                r.edge[i] = static_cast<int8_t>(j);
                r.eo[i] = 1;
                break;
            }
        }
    }
    return r;
}

std::optional<CubieCube> to_cubies(const Facelets &facelets) {
    const PieceReading r = read_pieces(facelets);
    CubieCube c{};
    std::array<bool, kCornerCount> corner_seen{};
    std::array<bool, kEdgeCount> edge_seen{};
    for (size_t i = 0; i < kCornerCount; ++i) {
        if (r.corner[i] == kNoPiece) return std::nullopt;
        const auto piece = static_cast<size_t>(r.corner[i]);
        if (corner_seen[piece]) return std::nullopt;
        corner_seen[piece] = true;
        c.cp[i] = static_cast<uint8_t>(piece);
        c.co[i] = r.co[i];
    }
    for (size_t i = 0; i < kEdgeCount; ++i) {
        if (r.edge[i] == kNoPiece) return std::nullopt;
        const auto piece = static_cast<size_t>(r.edge[i]);
        if (edge_seen[piece]) return std::nullopt;
        edge_seen[piece] = true;
        c.ep[i] = static_cast<uint8_t>(piece);
        c.eo[i] = r.eo[i];
    }
    return c;
}

namespace {

template <size_t N>
int permutation_parity(const std::array<uint8_t, N> &perm) {
    int inversions = 0;
    for (size_t i = 0; i < N; ++i) {
        for (size_t j = i + 1; j < N; ++j) inversions += perm[i] > perm[j] ? 1 : 0;
    }
    return inversions % 2;
}

}  // namespace

int corner_parity(const CubieCube &cube) { return permutation_parity(cube.cp); }
int edge_parity(const CubieCube &cube) { return permutation_parity(cube.ep); }

int twist_sum(const CubieCube &cube) {
    int sum = 0;
    for (uint8_t o : cube.co) sum += o;
    return sum % 3;
}

int flip_sum(const CubieCube &cube) {
    int sum = 0;
    for (uint8_t o : cube.eo) sum += o;
    return sum % 2;
}

bool is_solvable(const CubieCube &cube) {
    return twist_sum(cube) == 0 && flip_sum(cube) == 0 && corner_parity(cube) == edge_parity(cube);
}

std::optional<Facelets> facelets_from_string(std::string_view text) {
    if (text.size() != kFaceletCount) return std::nullopt;
    Facelets f{};
    for (size_t i = 0; i < f.size(); ++i) f[i] = text[i];
    return f;
}

std::string to_string(const Facelets &facelets) { return std::string(facelets.begin(), facelets.end()); }

}  // namespace rubik
