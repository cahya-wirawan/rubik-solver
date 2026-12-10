/*
 * Public C interface of the Rubik's cube core library.
 *
 * This header is the only surface shared with the platform apps: the Swift
 * package imports it on iOS, and a JNI layer would wrap the same declarations
 * on Android (TDD §5). Keep it plain C: fixed-width types, explicit lengths,
 * no C++ types, and no exceptions crossing the boundary.
 *
 * Results are returned in caller-owned, fixed-size structs, so nothing is
 * allocated across the boundary and nothing needs to be freed.
 *
 * The API is versioned with Semantic Versioning, independently of the app
 * (docs/VERSIONING.md). Bump the constants below in the change that alters
 * the interface.
 */
#ifndef RUBIK_RUBIK_H
#define RUBIK_RUBIK_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define RUBIK_API_VERSION_MAJOR 0
#define RUBIK_API_VERSION_MINOR 4
#define RUBIK_API_VERSION_PATCH 0

/* API version of the linked library as MAJOR * 10000 + MINOR * 100 + PATCH. */
uint32_t rubik_api_version(void);

/* API version of the linked library as "MAJOR.MINOR.PATCH". Static storage; do not free. */
const char *rubik_api_version_string(void);

/* ---- Status codes ------------------------------------------------------------------- */

/* Outcome of a call, separate from the domain result it fills in. Values are stable. */
typedef int32_t rubik_status;
enum {
    RUBIK_STATUS_OK = 0,              /* The call completed; read its result. */
    RUBIK_STATUS_INVALID_ARGUMENT = 1, /* A required pointer was NULL. The result is untouched. */
    RUBIK_STATUS_NOT_IMPLEMENTED = 2, /* The operation is not complete yet (see its comment). */
    RUBIK_STATUS_INTERNAL_ERROR = 3,  /* Unexpected failure inside the core. Treat as a bug. */
    RUBIK_STATUS_UNSUPPORTED_VERSION = 4 /* A grammar or format version this library lacks. */
};

/* ---- Validation (TDD §5.1, §6) ------------------------------------------------------ */

#define RUBIK_FACELET_COUNT 54
#define RUBIK_MAX_FAILURES 16

/* What a validation failure is about. Values are stable; new kinds are only added. */
typedef int32_t rubik_failure_kind;
enum {
    /* Step 1: shape of the input. */
    RUBIK_FAILURE_WRONG_LENGTH = 1,    /* count = actual length; no positions. */
    RUBIK_FAILURE_UNKNOWN_STICKER = 2, /* positions = facelets not in "URFDLB". */
    RUBIK_FAILURE_WRONG_CENTER = 3,    /* positions = the centre; symbol = letter expected there. */
    RUBIK_FAILURE_COLOR_COUNT = 4,     /* symbol = colour, count = how many; positions if over 9. */
    /* Step 2: pieces. One failure per position or duplicated piece. */
    RUBIK_FAILURE_UNKNOWN_PIECE = 5,   /* positions = the facelets of a corner or edge whose colours
                                          fit no piece (includes reflected corners). */
    RUBIK_FAILURE_DUPLICATE_PIECE = 6, /* positions = facelets of every position holding the same
                                          piece; count = how many copies. */
    /* Step 3: orientation sums. Global: no single sticker can be blamed, so no positions. */
    RUBIK_FAILURE_EDGE_FLIP = 7,       /* The edge flips add up to an odd number. */
    RUBIK_FAILURE_CORNER_TWIST = 8,    /* count = corner twist sum mod 3 (1 or 2). */
    /* Step 4: permutation parity. Global, no positions. */
    RUBIK_FAILURE_PARITY = 9           /* Corner and edge permutation parities differ. */
};

/* One failure. Positions are facelet indices 0-53 in URFDLB order (TDD §6). */
typedef struct {
    rubik_failure_kind kind;
    uint8_t symbol;         /* ASCII face letter the failure is about, or 0. */
    uint8_t count;          /* Meaning depends on kind; 0 if unused. */
    uint8_t position_count; /* Number of valid entries in positions. */
    uint8_t positions[RUBIK_FACELET_COUNT];
} rubik_failure;

#define RUBIK_CORNER_COUNT 8
#define RUBIK_EDGE_COUNT 12

/* Cubie state (TDD §6): position i holds piece cp[i] with orientation co[i] (0-2), and edge
 * piece ep[i] with orientation eo[i] (0-1). Positions and pieces are numbered
 * URF UFL ULB UBR DFR DLF DBL DRB and UR UF UL UB DR DF DL DB FR FL BL BR. */
typedef struct {
    uint8_t cp[RUBIK_CORNER_COUNT];
    uint8_t co[RUBIK_CORNER_COUNT];
    uint8_t ep[RUBIK_EDGE_COUNT];
    uint8_t eo[RUBIK_EDGE_COUNT];
} rubik_cubies;

typedef struct {
    uint32_t failure_count; /* 0 means the state is valid; then `cubies` holds it. */
    uint32_t truncated;     /* 1 if more than RUBIK_MAX_FAILURES failures were found. */
    rubik_failure failures[RUBIK_MAX_FAILURES];
    rubik_cubies cubies;    /* Filled only when failure_count is 0; zero otherwise. */
} rubik_validation;

/*
 * Check `length` bytes of `facelets` (54 ASCII face letters, URFDLB order) and fill `out`.
 *
 * Runs the four steps of TDD §6 in order and stops after the first step that finds a
 * failure, so later failure kinds are only reported once earlier steps pass:
 *   1. length, alphabet, centres, nine stickers per colour;
 *   2. every corner and edge is a real piece (no unknown colours, no reflected corners) and
 *      appears exactly once;
 *   3. edge flips sum to an even number and corner twists to a multiple of three;
 *   4. corner and edge permutations have equal parity.
 * Within a step, all failures are reported (up to RUBIK_MAX_FAILURES).
 *
 * Returns RUBIK_STATUS_OK in both cases: failure_count > 0 when the input is invalid, and
 * failure_count == 0 with `cubies` filled when it is a legal, solvable state.
 *
 * Thread-safe; does not retain `facelets` after returning.
 */
rubik_status rubik_validate(const char *facelets, size_t length, rubik_validation *out);

/* ---- Moves and notation (TDD §5.1, §6) ---------------------------------------------- */

#define RUBIK_NOTATION_GRAMMAR_VERSION 1 /* The newest grammar version this library parses. */
#define RUBIK_MAX_MOVES 200              /* Token limit of grammar version 1. */

/* Faces in facelet order. Values are stable. */
typedef int32_t rubik_face;
enum {
    RUBIK_FACE_U = 0,
    RUBIK_FACE_R = 1,
    RUBIK_FACE_F = 2,
    RUBIK_FACE_D = 3,
    RUBIK_FACE_L = 4,
    RUBIK_FACE_B = 5
};

/* One outer face turn: quarter_turns clockwise as seen from outside the face (1, 2, or 3;
 * 3 is written R'). */
typedef struct {
    rubik_face face;
    int32_t quarter_turns;
} rubik_move;

/* Why a token was rejected. Values are stable; new reasons are only added. */
typedef int32_t rubik_parse_error;
enum {
    RUBIK_PARSE_OK = 0,
    RUBIK_PARSE_UNKNOWN_TOKEN = 1,   /* Not a move, e.g. "X", "(U)". */
    RUBIK_PARSE_INVALID_TURN = 2,    /* Face letter with a bad suffix, e.g. "R3", "R2'", "RU". */
    RUBIK_PARSE_WIDE_MOVE = 3,       /* "r", "Rw", "Uw2": not supported in grammar version 1. */
    RUBIK_PARSE_SLICE_MOVE = 4,      /* "M", "E2", "S'". */
    RUBIK_PARSE_ROTATION = 5,        /* "x", "y'", "z2". */
    RUBIK_PARSE_TOO_MANY_TOKENS = 6  /* More than RUBIK_MAX_MOVES tokens; points at the first extra. */
};

typedef struct {
    rubik_parse_error error;    /* RUBIK_PARSE_OK, or why the first bad token was rejected. */
    uint32_t move_count;        /* Moves parsed; 0 when error is set. */
    rubik_move moves[RUBIK_MAX_MOVES];
    uint32_t error_token_index; /* 0-based index of the rejected token. */
    uint32_t error_offset;      /* Byte offset of the rejected token in `text`. */
    uint32_t error_length;      /* Its length in bytes, so the UI can quote it. */
} rubik_parse_result;

/*
 * Parse `length` bytes of UTF-8 `text` with notation grammar `grammar_version` (TDD §6):
 * whitespace-separated tokens [URFDLB](2|')?, with the typographic prime (U+2032) and right
 * single quote (U+2019) read as ', at most RUBIK_MAX_MOVES tokens. Empty or all-whitespace
 * text gives zero moves.
 *
 * Returns RUBIK_STATUS_OK whether or not the text parses (check out->error), and
 * RUBIK_STATUS_UNSUPPORTED_VERSION for a grammar version other than 1.
 * Thread-safe; does not retain `text`.
 */
rubik_status rubik_parse_moves(const char *text, size_t length, int32_t grammar_version,
                               rubik_parse_result *out);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* RUBIK_RUBIK_H */
