// Move model (TDD §6): a move is an outer face and a number of clockwise quarter-turns as
// seen from outside that face. Moves act on cubie states by composition.
#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

#include "cube_model.h"

namespace rubik {

// Face numbering follows the facelet order URFDLB.
enum Face : uint8_t { FACE_U, FACE_R, FACE_F, FACE_D, FACE_L, FACE_B };
constexpr int kFaceCount = 6;
constexpr int kMoveCount = 18;  // 6 faces x {1, 2, 3} quarter-turns (HTM)

struct Move {
    uint8_t face;           // Face
    uint8_t quarter_turns;  // 1, 2, or 3 (3 = counter-clockwise)

    bool operator==(const Move &other) const {
        return face == other.face && quarter_turns == other.quarter_turns;
    }
    bool operator!=(const Move &other) const { return !(*this == other); }
};

// All 18 moves in the order U U2 U' R R2 R' ... B B2 B'; index = 3 * face + quarter_turns - 1.
Move move_from_index(int index);
int move_index(Move move);

// The inverse move: R <-> R', R2 <-> R2.
Move inverse(Move move);

// "R", "R2", "R'". The move must be valid.
std::string move_name(Move move);

// Exactly one token of the form [URFDLB](2|')?; anything else gives nothing. The full
// grammar (whitespace, typographic primes, limits, reasons) is parseMoves (S1-04).
std::optional<Move> move_from_token(std::string_view token);

// Cubie state of one clockwise quarter-turn of `face` applied to the solved cube.
const CubieCube &basic_move(Face face);

// a * b: the state reached by applying b's permutation after a. With moves, apply_move(s, m)
// is s * cube_of(m), and a sequence m1 m2 ... is solved * m1 * m2 * .... Only defined for
// states with orientations in range (no mirrored states).
CubieCube multiply(const CubieCube &a, const CubieCube &b);

// The state x with a * x = solved; inverse(a) * a = solved too.
CubieCube inverse(const CubieCube &a);

// The state after applying `move` to `state`. `state` must have valid pieces and orientations;
// it does not have to be reachable.
CubieCube apply_move(const CubieCube &state, Move move);

}  // namespace rubik
