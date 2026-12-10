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
#define RUBIK_API_VERSION_MINOR 3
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
    RUBIK_STATUS_INTERNAL_ERROR = 3   /* Unexpected failure inside the core. Treat as a bug. */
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

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* RUBIK_RUBIK_H */
