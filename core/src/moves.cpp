#include "moves.h"

#include <array>

namespace rubik {

namespace {

// Kociemba's cubie definitions of the six basic clockwise moves in the "replaced by" form:
// position i receives piece cp[i] with orientation co[i] (TDD §13, cubie.py). The golden
// fixtures from the oracle check them independently.
CubieCube make(std::array<uint8_t, 8> cp, std::array<uint8_t, 8> co, std::array<uint8_t, 12> ep,
               std::array<uint8_t, 12> eo) {
    CubieCube c;
    c.cp = cp;
    c.co = co;
    c.ep = ep;
    c.eo = eo;
    return c;
}

const std::array<CubieCube, kFaceCount> &basic_moves() {
    static const std::array<CubieCube, kFaceCount> moves = {
        make({UBR, URF, UFL, ULB, DFR, DLF, DBL, DRB}, {0, 0, 0, 0, 0, 0, 0, 0},
             {UB, UR, UF, UL, DR, DF, DL, DB, FR, FL, BL, BR}, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}),
        make({DFR, UFL, ULB, URF, DRB, DLF, DBL, UBR}, {2, 0, 0, 1, 1, 0, 0, 2},
             {FR, UF, UL, UB, BR, DF, DL, DB, DR, FL, BL, UR}, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}),
        make({UFL, DLF, ULB, UBR, URF, DFR, DBL, DRB}, {1, 2, 0, 0, 2, 1, 0, 0},
             {UR, FL, UL, UB, DR, FR, DL, DB, UF, DF, BL, BR}, {0, 1, 0, 0, 0, 1, 0, 0, 1, 1, 0, 0}),
        make({URF, UFL, ULB, UBR, DLF, DBL, DRB, DFR}, {0, 0, 0, 0, 0, 0, 0, 0},
             {UR, UF, UL, UB, DF, DL, DB, DR, FR, FL, BL, BR}, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}),
        make({URF, ULB, DBL, UBR, DFR, UFL, DLF, DRB}, {0, 1, 2, 0, 0, 2, 1, 0},
             {UR, UF, BL, UB, DR, DF, FL, DB, FR, UL, DL, BR}, {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}),
        make({URF, UFL, UBR, DRB, DFR, DLF, ULB, DBL}, {0, 0, 1, 2, 0, 0, 2, 1},
             {UR, UF, UL, BR, DR, DF, DL, BL, FR, FL, UB, DB}, {0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 1, 1}),
    };
    return moves;
}

}  // namespace

Move move_from_index(int index) {
    return Move{static_cast<uint8_t>(index / 3), static_cast<uint8_t>(index % 3 + 1)};
}

int move_index(Move move) { return 3 * move.face + move.quarter_turns - 1; }

Move inverse(Move move) { return Move{move.face, static_cast<uint8_t>(4 - move.quarter_turns)}; }

std::string move_name(Move move) {
    std::string name(1, kFaceLetters[move.face]);
    if (move.quarter_turns == 2) name += '2';
    if (move.quarter_turns == 3) name += '\'';
    return name;
}

std::optional<Move> move_from_token(std::string_view token) {
    if (token.empty() || token.size() > 2) return std::nullopt;
    const size_t face = kFaceLetters.find(token[0]);
    if (face == std::string_view::npos) return std::nullopt;
    uint8_t turns = 1;
    if (token.size() == 2) {
        if (token[1] == '2') turns = 2;
        else if (token[1] == '\'') turns = 3;
        else return std::nullopt;
    }
    return Move{static_cast<uint8_t>(face), turns};
}

const CubieCube &basic_move(Face face) { return basic_moves()[face]; }

CubieCube multiply(const CubieCube &a, const CubieCube &b) {
    CubieCube c;
    for (size_t i = 0; i < kCornerCount; ++i) {
        c.cp[i] = a.cp[b.cp[i]];
        c.co[i] = static_cast<uint8_t>((a.co[b.cp[i]] + b.co[i]) % 3);
    }
    for (size_t i = 0; i < kEdgeCount; ++i) {
        c.ep[i] = a.ep[b.ep[i]];
        c.eo[i] = static_cast<uint8_t>((a.eo[b.ep[i]] + b.eo[i]) % 2);
    }
    return c;
}

CubieCube inverse(const CubieCube &a) {
    CubieCube c;
    for (uint8_t i = 0; i < kCornerCount; ++i) {
        c.cp[a.cp[i]] = i;
        c.co[a.cp[i]] = static_cast<uint8_t>((3 - a.co[i]) % 3);
    }
    for (uint8_t i = 0; i < kEdgeCount; ++i) {
        c.ep[a.ep[i]] = i;
        c.eo[a.ep[i]] = a.eo[i];
    }
    return c;
}

CubieCube apply_move(const CubieCube &state, Move move) {
    CubieCube c = state;
    for (int i = 0; i < move.quarter_turns; ++i) c = multiply(c, basic_move(static_cast<Face>(move.face)));
    return c;
}

}  // namespace rubik
