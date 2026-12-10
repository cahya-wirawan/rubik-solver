// Facelet and cubie models of the 3x3x3 cube and the conversions between them (TDD §6).
//
// Internal to the core: the platform apps only see the C interface in rubik/rubik.h.
//
// Facelets: 54 face letters in face order URFDLB, nine per face, row-major from the top left
// as seen from outside (orientation table in TDD §6).
//
// Cubies: position i holds piece cp[i] with orientation co[i] (and ep[i], eo[i] for edges).
// Positions and pieces share the numbering below. Corner orientation is the slot index of
// the piece's U/D sticker in the position's ordered slots; edge orientation is 0 when the
// piece reads in its name's order and 1 when reversed. The slot facelet indices are
// Kociemba's reference mapping (TDD §13).
#pragma once

#include <array>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace rubik {

constexpr int kFaceletCount = 54;
constexpr int kCornerCount = 8;
constexpr int kEdgeCount = 12;

// Face letters in serialization order; face f's centre is at facelet 9 * f + 4.
constexpr std::string_view kFaceLetters = "URFDLB";

enum Corner : uint8_t { URF, UFL, ULB, UBR, DFR, DLF, DBL, DRB };
enum Edge : uint8_t { UR, UF, UL, UB, DR, DF, DL, DB, FR, FL, BL, BR };

using Facelets = std::array<char, kFaceletCount>;

struct CubieCube {
    std::array<uint8_t, kCornerCount> cp;
    std::array<uint8_t, kCornerCount> co;
    std::array<uint8_t, kEdgeCount> ep;
    std::array<uint8_t, kEdgeCount> eo;

    static CubieCube solved();
    bool operator==(const CubieCube &other) const;
    bool operator!=(const CubieCube &other) const { return !(*this == other); }
};

// Facelet indices of each position's ordered slots.
extern const std::array<std::array<uint8_t, 3>, kCornerCount> kCornerFacelets;
extern const std::array<std::array<uint8_t, 2>, kEdgeCount> kEdgeFacelets;

// Each piece's colours in slot order when it sits solved.
extern const std::array<std::array<char, 3>, kCornerCount> kCornerColors;
extern const std::array<std::array<char, 2>, kEdgeCount> kEdgeColors;

// Per-position result of reading the pieces from facelets. kNoPiece marks a position whose
// stickers fit no legal piece: unknown colours, a corner without exactly one U/D sticker, or
// a reflected corner. Its orientation is then 0 and meaningless.
constexpr int8_t kNoPiece = -1;

struct PieceReading {
    std::array<int8_t, kCornerCount> corner;
    std::array<uint8_t, kCornerCount> co;
    std::array<int8_t, kEdgeCount> edge;
    std::array<uint8_t, kEdgeCount> eo;
};

// Facelets of a cubie state. Requires cp/ep to hold valid piece numbers and co < 3, eo < 2;
// the state does not have to be reachable.
Facelets to_facelets(const CubieCube &cube);

// Reads the piece and orientation at every position. Only the slot stickers are looked at;
// centres and the alphabet are the caller's concern (validate step 1).
PieceReading read_pieces(const Facelets &facelets);

// The cubie state of the facelets, or nothing if a position fits no legal piece or a piece
// appears more than once. Orientation sums and parity are not checked (validate steps 3-4),
// so the result may be unreachable.
std::optional<CubieCube> to_cubies(const Facelets &facelets);

// Invariants of a cubie state (TDD §6 steps 3-4). Parity is 0 for even permutations.
int corner_parity(const CubieCube &cube);
int edge_parity(const CubieCube &cube);
int twist_sum(const CubieCube &cube);  // sum of co, mod 3
int flip_sum(const CubieCube &cube);   // sum of eo, mod 2

// True if the state is reachable from solved by face turns: twist 0, flip 0, and equal
// corner and edge parity. Requires valid permutations.
bool is_solvable(const CubieCube &cube);

// Conversions to and from text. from_string returns nothing unless the text is exactly 54
// characters; it does not check the alphabet.
std::optional<Facelets> facelets_from_string(std::string_view text);
std::string to_string(const Facelets &facelets);

}  // namespace rubik
