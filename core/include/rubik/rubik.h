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
#define RUBIK_API_VERSION_MINOR 12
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
    RUBIK_STATUS_INVALID_ARGUMENT = 1, /* A required pointer was NULL or an argument is out of
                                          range (see each call). The result is untouched. */
    RUBIK_STATUS_NOT_IMPLEMENTED = 2, /* The operation is not complete yet (see its comment). */
    RUBIK_STATUS_INTERNAL_ERROR = 3,  /* Unexpected failure inside the core. Treat as a bug. */
    RUBIK_STATUS_UNSUPPORTED_VERSION = 4, /* A grammar or format version this library lacks. */
    RUBIK_STATUS_INVALID_STATE = 5    /* The facelets are not a legal, solvable cube; call
                                         rubik_validate to learn why. The result is untouched. */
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

/* ---- Guided fixes and the unsolvable-cube assistant (TDD §5.1, §7.2) ----------------- */

#define RUBIK_MAX_FIXES 3        /* Suggestions returned at most. */
#define RUBIK_MAX_FIX_CHANGES 8  /* Stickers one suggestion changes at most (a face rotation). */

/* What a suggested edit does. Values are stable; new kinds are only added. */
typedef int32_t rubik_fix_kind;
enum {
    RUBIK_FIX_RECOLOR = 1,     /* positions[0] gets colour `symbol`. */
    RUBIK_FIX_SWAP = 2,        /* The colours at positions[0] < positions[1] trade places. */
    RUBIK_FIX_ROTATE_FACE = 3  /* Face `symbol`'s grid turns quarter_turns clockwise (1-3), as
                                  seen from outside: undoes a face captured or typed rotated. */
};

/* One suggested edit and the legal state it produces. */
typedef struct {
    rubik_fix_kind kind;
    uint8_t positions[2];    /* Recolor: [sticker, 0]; swap: the two stickers; rotate: 0, 0. */
    uint8_t symbol;          /* Recolor: the new colour letter; rotate: the face letter; else 0. */
    uint8_t quarter_turns;   /* Rotate: 1-3; else 0. */
    uint8_t changed_count;   /* Stickers whose colour changes, listed in `changed` (ascending). */
    uint8_t changed[RUBIK_MAX_FIX_CHANGES];
    char facelets[RUBIK_FACELET_COUNT]; /* The state after the edit; legal and solvable. */
} rubik_fix;

typedef struct {
    uint32_t fix_count;        /* Entries in `fixes`, best first; 0 if nothing small fixes it. */
    uint32_t candidate_count;  /* Legal candidates found in all. */
    uint32_t tied_count;       /* Candidates sharing the best rank. More than RUBIK_MAX_FIXES
                                  means there is no clear favourite: show the flagged areas and
                                  offer a rescan instead of a list (TDD §7.2). */
    rubik_fix fixes[RUBIK_MAX_FIXES];
} rubik_fix_result;

/*
 * Suggest up to RUBIK_MAX_FIXES small edits that each turn the invalid cube `facelets`
 * (`length` bytes, URFDLB order) into a legal, solvable one (TDD §7.2). Candidates:
 *   - one sticker recolour, when exactly one colour has ten stickers and one has eight;
 *   - a swap of two non-centre stickers, when every colour has nine;
 *   - a 90, 180 or 270 degree rotation of one face's grid, when every colour has nine.
 * No candidates are tried if the input fails on length, alphabet or centres; a legal input
 * gets none either. Fewer than two thousand candidates are checked.
 *
 * `confidence` is NULL (manual input) or 54 per-sticker values in [0, 1] from a scan.
 * Ranking: with confidence, the lowest mean confidence of the changed stickers first; then
 * the fewest stickers changed; then a fixed enumeration order (recolours, swaps by first
 * then second position, rotations by face and turns). Two candidates with the same result
 * are reported once, as the one ranked higher.
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if `out` is NULL, `facelets` is NULL with a non-zero length,
 * or a confidence value is outside [0, 1] or NaN. Thread-safe; retains nothing. Added in 0.7.0.
 */
rubik_status rubik_suggest_fixes(const char *facelets, size_t length, const float *confidence,
                                 rubik_fix_result *out);

#define RUBIK_MAX_CORRECTIONS 3

/* A physical correction of a twisted, flipped or reassembled cube. Values are stable. */
typedef int32_t rubik_correction_kind;
enum {
    RUBIK_CORRECTION_TWIST_CORNER = 1, /* Twist corner pieces[0] by quarter_turns thirds of a
                                          turn: 1 clockwise, 2 counterclockwise, looking at the
                                          corner from outside. */
    RUBIK_CORRECTION_FLIP_EDGE = 2,    /* Flip edge pieces[0] in place. */
    RUBIK_CORRECTION_SWAP_EDGES = 3    /* Swap edges pieces[0] and pieces[1], each keeping the
                                          way its stickers face. */
};

typedef struct {
    rubik_correction_kind kind;
    uint8_t pieces[2];      /* Position numbers: corners URF..DRB, edges UR..BR (see
                               rubik_cubies); the second is used by swaps only. */
    uint8_t quarter_turns;  /* Twist direction (see above); 0 for other kinds. */
    uint8_t position_count; /* Facelets of the piece(s), to highlight. */
    uint8_t positions[6];
} rubik_correction;

typedef struct {
    uint32_t correction_count; /* 0 unless the cube fails only TDD §6 step 3 or 4. */
    rubik_correction corrections[RUBIK_MAX_CORRECTIONS];
    char facelets[RUBIK_FACELET_COUNT]; /* After every correction: legal. Zero if none. */
} rubik_unsolvable_help;

/*
 * The unsolvable-cube assistant (TDD §7.2): for a cube whose pieces are all real and unique
 * but which cannot be solved by turning (twist, flip or parity failure), the physical
 * corrections that make it solvable, in order: at most one corner twist, one edge flip, and
 * one edge swap. Any piece of the stated type would do; the core suggests the front-top-
 * right corner (URF) and the front-top edge (UF), swapped with the top-right edge (UR).
 * correction_count is 0 for every other input, including legal cubes.
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if `out` is NULL or `facelets` is NULL with a non-zero
 * length. Thread-safe; retains nothing. Added in 0.7.0.
 */
rubik_status rubik_explain_unsolvable(const char *facelets, size_t length, rubik_unsolvable_help *out);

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

/*
 * Apply `move_count` moves to the cube `facelets` (`length` bytes, 54 face letters) and write
 * the 54 facelets of the result to `out_facelets` (not NUL-terminated).
 *
 * RUBIK_STATUS_INVALID_STATE if `facelets` is not a legal, solvable cube;
 * RUBIK_STATUS_INVALID_ARGUMENT if a pointer is NULL (moves may be NULL when move_count is 0)
 * or a move has a face outside 0-5 or quarter_turns outside 1-3. Thread-safe.
 */
rubik_status rubik_apply_moves(const char *facelets, size_t length, const rubik_move *moves,
                               uint32_t move_count, char out_facelets[RUBIK_FACELET_COUNT]);

/* ---- Solving (TDD §5.1, §7.3) ------------------------------------------------------- */

/*
 * Cancellation token for a running solve. A handle: create it, pass it to rubik_solve, and
 * call rubik_cancel_token_cancel from any thread to stop that solve early. Destroy it once
 * rubik_solve has returned and no thread will cancel it any more. A token stays cancelled.
 */
typedef struct rubik_cancel_token rubik_cancel_token;

/* A new, uncancelled token, or NULL if out of memory. */
rubik_cancel_token *rubik_cancel_token_create(void);
/* Thread-safe; may be called while rubik_solve runs, and more than once. NULL is ignored. */
void rubik_cancel_token_cancel(rubik_cancel_token *token);
/* Frees the token. NULL is ignored. */
void rubik_cancel_token_destroy(rubik_cancel_token *token);

/* How a solve ended (TDD §7.3). Values are stable; new outcomes are only added. */
typedef int32_t rubik_solve_outcome;
enum {
    RUBIK_SOLVE_OK = 0,                 /* moves hold a verified solution (none if already there). */
    RUBIK_SOLVE_INVALID_STATE = 1,      /* The start or target is not a legal, solvable cube. */
    RUBIK_SOLVE_BUDGET_EXHAUSTED = 2,   /* No solution within the time budget. Retryable. */
    RUBIK_SOLVE_CANCELLED = 3,          /* The token was cancelled. */
    RUBIK_SOLVE_TABLES_UNAVAILABLE = 4, /* Solver tables missing or corrupt. Retryable; see
                                           rubik_prepare_solver to repair them. */
    RUBIK_SOLVE_INTERNAL_ERROR = 5      /* A solution failed replay verification, or a bug. */
};

#define RUBIK_MAX_SOLUTION_MOVES 25 /* Upper bound of max_length. */

typedef struct {
    const char *facelets;  /* Start state, 54 face letters. Read only during the call. */
    size_t facelets_length;
    const char *target;    /* Target state, or NULL (with target_length 0) for solved. To reach
                              target P from start A the core solves P^-1 * A. */
    size_t target_length;
    uint32_t budget_ms;    /* Search time budget on the monotonic clock. */
    int32_t max_length;    /* Longest acceptable solution in HTM, 0-RUBIK_MAX_SOLUTION_MOVES. */
    rubik_cancel_token *cancel; /* May be NULL. */
    int32_t fallback_length; /* A longer limit (up to RUBIK_MAX_SOLUTION_MOVES) tried when the
                                max_length search runs out of its share (3/4) of the budget; the
                                fallback search gets the rest. Unused (and the whole budget goes
                                to max_length) if not greater than max_length, e.g. 0. The app
                                uses 22. Added in 0.6.0. */
} rubik_solve_request;

typedef struct {
    rubik_solve_outcome outcome;
    uint32_t move_count;   /* Moves of the solution; 0 unless outcome is RUBIK_SOLVE_OK. */
    rubik_move moves[RUBIK_MAX_SOLUTION_MOVES];
} rubik_solve_result;

/*
 * Solve `request` and fill `out`. Kociemba two-phase search (min2phase port, D-003). Every
 * solution is replayed from the start state and must reach the target exactly; if it does
 * not, the outcome is RUBIK_SOLVE_INTERNAL_ERROR and no moves are returned.
 *
 * Returns RUBIK_STATUS_OK whenever `out` holds an outcome, including invalid states; and
 * RUBIK_STATUS_INVALID_ARGUMENT if a pointer is NULL, or max_length or fallback_length is
 * outside 0 to RUBIK_MAX_SOLUTION_MOVES.
 * Blocks the calling thread for up to about budget_ms; call it off the main thread. Builds
 * the solver tables on first use (see rubik_prepare_solver). Thread-safe; several solves may
 * run at once. Does not retain anything from `request` after returning.
 */
rubik_status rubik_solve(const rubik_solve_request *request, rubik_solve_result *out);

/*
 * Build and verify the solver tables now (they are otherwise built by the first solve), or,
 * if `repair` is non-zero, discard them and build them again: the "Solver data needs repair"
 * action (TDD §2.4). Sets *ready to 1 if the solver is usable afterwards, else 0.
 * RUBIK_STATUS_INVALID_ARGUMENT if `ready` is NULL. Thread-safe; blocks while building.
 */
rubik_status rubik_prepare_solver(int32_t repair, int32_t *ready);

/* ---- Frame analysis (TDD §5.1, §7.1 step 2; added in 0.8.0) -------------------------- */

/* Layout of a camera frame. Values are stable; new formats are only added. */
typedef int32_t rubik_pixel_format;
enum {
    RUBIK_PIXEL_FORMAT_BGRA8 = 1,  /* One plane, bytes B G R A per pixel (iOS 32BGRA). */
    RUBIK_PIXEL_FORMAT_RGBA8 = 2,  /* One plane, bytes R G B A per pixel (Android RGBA_8888). */
    RUBIK_PIXEL_FORMAT_YUV420 = 3  /* Three planes: Y, then U (Cb) and V (Cr) at half width and
                                      height. Each plane has its own row and pixel stride, which
                                      covers NV12 (U and V interleaved: pixel stride 2, V data at
                                      U + 1), NV21, I420 and Android YUV_420_888. */
};

/* YUV quantization range and matrix (ignored for RGB formats). */
typedef int32_t rubik_yuv_range;
enum { RUBIK_YUV_RANGE_VIDEO = 0, /* Y 16-235, chroma 16-240 */ RUBIK_YUV_RANGE_FULL = 1 };
typedef int32_t rubik_yuv_matrix;
enum { RUBIK_YUV_MATRIX_BT601 = 0, RUBIK_YUV_MATRIX_BT709 = 1 };

/* One plane of a frame. Borrowed: read only during the call. */
typedef struct {
    const uint8_t *data;
    size_t length;        /* Bytes readable from data; checked against the strides and size. */
    int32_t row_stride;   /* Bytes from the start of one row to the next, at least one row. */
    int32_t pixel_stride; /* Bytes from one pixel (or chroma sample) to the next in a row. */
} rubik_plane;

typedef struct {
    rubik_pixel_format format;
    int32_t width;          /* Of the buffer as stored (the Y plane for YUV), 1-8192. */
    int32_t height;
    rubik_plane planes[3];  /* RGB formats use planes[0] only. */
    rubik_yuv_range range;
    rubik_yuv_matrix matrix;
    int32_t rotation;       /* Clockwise degrees that turn the buffer upright: 0, 90, 180, 270. */
    int32_t mirrored;       /* Non-zero: flip left-right after rotating (front camera), so the
                               analysis sees the cube as it is, not as a mirror image. */
    /* Guide region in the upright, unmirrored image, as fractions of its width and height.
       The cube face is looked for inside it. roi_width or roi_height 0: the whole image. */
    float roi_x;
    float roi_y;
    float roi_width;
    float roi_height;
} rubik_frame;

/* Why a frame is not good enough to capture: bit flags, 0 means usable. Each has its own
   prompt on the scan screen (TDD §2.2). Values are stable; new flags are only added. */
typedef int32_t rubik_frame_quality;
enum {
    RUBIK_FRAME_NO_GRID = 1 << 0,   /* No 3x3 sticker grid in the guide region. */
    RUBIK_FRAME_LOW_LIGHT = 1 << 1, /* Too dark to read colours: suggest the torch. */
    RUBIK_FRAME_GLARE = 1 << 2,     /* Reflections wash out at least one sticker. */
    RUBIK_FRAME_BLUR = 1 << 3,      /* Out of focus or moving. */
    RUBIK_FRAME_CLIPPED = 1 << 4,   /* The face runs past the guide region. */
    RUBIK_FRAME_TOO_SMALL = 1 << 5, /* The face fills too little of the guide region. */
    RUBIK_FRAME_SKEWED = 1 << 6     /* The face is seen at too steep an angle. */
};

#define RUBIK_GRID_CELLS 9

/* Colour sample of one grid cell, from its interior; the centre cell is sampled on a ring
   around any logo. Pixels far from the cell's median colour and glare pixels are left out. */
typedef struct {
    float lab[3];   /* Mean CIELAB (D65 white, sRGB primaries): L 0-100, a and b about -128-127. */
    float rgb[3];   /* The same colour as sRGB 0-1, for previews. */
    float spread;   /* Mean CIE76 distance of the kept pixels from lab: low means uniform. */
    float coverage; /* Fraction of the sampled pixels kept. */
    float glare;    /* Fraction of the sampled pixels left out as glare. */
} rubik_cell_sample;

typedef struct {
    rubik_frame_quality quality; /* 0: the grid and samples are usable. */
    int32_t grid_found;          /* 1 if corners and cells are filled; else they are zero. */
    /* Corners of the grid in the upright, unmirrored image as fractions of its width and
       height: top-left, top-right, bottom-right, bottom-left as the image shows them. */
    float corners[4][2];
    /* Cells row-major from the top-left corner, as the upright image shows the face. */
    rubik_cell_sample cells[RUBIK_GRID_CELLS];
    float brightness; /* Mean luma of the guide region, 0-1. */
    float sharpness;  /* Edge energy relative to contrast; higher is sharper. */
    float glare;      /* Fraction of the grid's sampled pixels that are glare. */
} rubik_frame_analysis;

/*
 * Look for one cube face in `frame` and fill `out`: its grid, a colour sample per cell, and
 * quality flags (TDD §7.1 step 2). One frame only: stability across frames, auto-capture and
 * colour classification are up to the caller and later operations.
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if a pointer is NULL, the format, size, a stride, the
 * rotation, the YUV range or matrix, or the guide region is out of range, or a plane's length
 * is too small for its strides and the size; `out` is untouched then. Otherwise RUBIK_STATUS_OK, also when no grid is found.
 * Reads the planes only during the call (they may be a locked camera buffer). Thread-safe.
 * Thresholds are calibrated on the development scan recordings (S3-05,
 * scripts/calibrate_scan.py).
 */
rubik_status rubik_analyze_frame(const rubik_frame *frame, rubik_frame_analysis *out);

/* ---- Scan state (TDD §5.1 buildState, §7.1 steps 4-5; added in 0.9.0) ------------------ */

#define RUBIK_MAX_FACE_FRAMES 64 /* Frames per face that rubik_build_state accepts at most. */

/* One captured face. Faces are passed in URFDLB order: the capture says which face it is,
   the colours do not (the centres are the palette). */
typedef struct {
    const rubik_frame_analysis *frames; /* frame_count analyses of this face; those without a
                                           grid are ignored, at least one must have one */
    uint32_t frame_count;               /* 1 to RUBIK_MAX_FACE_FRAMES */
    int32_t quarter_turns;              /* 0-3: clockwise quarter-turns, as seen from outside,
                                           that bring the grid as captured to the face's
                                           orientation in TDD §6 (0 when the capture pose
                                           already matches it) */
} rubik_face_capture;

/* Why a sticker needs a look in review (bit flags). Values are stable; new flags are only added. */
typedef int32_t rubik_sticker_hint;
enum {
    RUBIK_STICKER_UNRESOLVED = 1 << 0 /* Too close to two centres or far from all six: the
                                         colour in `facelets` is only the nearest; confirm it
                                         or rescan (TDD §7.1 step 4). */
};

typedef struct {
    /* The colour of the nearest centre for every sticker, URFDLB, nine per face row-major
       as in TDD §6. Not checked for legality: pass it to rubik_validate. */
    char facelets[RUBIK_FACELET_COUNT];
    /* Per sticker 0-1: 1 - nearest / runner-up colour distance; centres 1. Lowest means most
       likely misread; pass it to rubik_suggest_fixes. */
    float confidence[RUBIK_FACELET_COUNT];
    char runner_up[RUBIK_FACELET_COUNT]; /* The next nearest colour; a centre's own letter. */
    rubik_sticker_hint hints[RUBIK_FACELET_COUNT];
    uint32_t unresolved_count;            /* Stickers with RUBIK_STICKER_UNRESOLVED. */
    uint32_t colour_counts[6];            /* Stickers per colour in `facelets`, URFDLB. */
    /* Bit k (k = 0-5, URFDLB) is set when face k's centre is so close in colour to another
       face's centre that the same face was probably captured twice: recapture before
       anything else (TDD §6, raw acquisition needs six distinct centres). 0 when distinct. */
    uint32_t similar_centres;
} rubik_scan_state;

/*
 * Build the scanned cube from six captured faces (TDD §5.1 buildState, §7.1 step 4): combine
 * each face's frames per cell (median), turn its grid by quarter_turns, and give every
 * sticker the colour of the nearest of the six centre samples in CIEDE2000, with a
 * confidence and review hints. Never changes a reading to make the cube legal (TDD §7.1
 * step 5).
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if `faces` or `out` is NULL, a face's frames pointer is NULL,
 * its frame_count is 0 or above RUBIK_MAX_FACE_FRAMES, none of its frames has a grid, or
 * quarter_turns is outside 0-3; `out` is untouched then. Thread-safe; retains nothing.
 */
rubik_status rubik_build_state(const rubik_face_capture faces[6], rubik_scan_state *out);

/* ---- Scan preview (TDD §7.1 step 4: tentative colours while scanning; added in 0.10.0) -- */

typedef struct {
    /* Per cell, row-major as captured (before quarter_turns): the nearest known centre's face
       letter (URFDLB), or '?' when no known centre is near enough or two are too close. */
    char letters[RUBIK_GRID_CELLS];
    float confidence[RUBIK_GRID_CELLS]; /* 0-1 as in rubik_scan_state; 0 for '?' */
    float centre_lab[3];                /* The face's combined centre sample: pass it back as
                                           this face's anchor once the face is captured. */
    /* Bit k is set when this face's centre matches known anchor k (the same face again):
       auto-capture waits until the user turns to a new face (added in 0.11.0). */
    uint32_t same_centre_as;
} rubik_face_preview;

/*
 * Read one face tentatively while the palette is incomplete: the live overlay and the net of
 * faces captured so far. `face` is its frames (combined per cell by the median, as in
 * rubik_build_state; quarter_turns is ignored), `face_index` which face it is (0-5, URFDLB),
 * `anchors` the centre samples of faces captured so far (CIELAB, URFDLB) with bit k of
 * `known` set for each known one. The face's own centre is always an anchor. A cell farther
 * than the classifier's distance limit from every known centre reads '?'.
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if `face`, its frames or `out` is NULL, the frame count is
 * outside 1 to RUBIK_MAX_FACE_FRAMES or no frame has a grid, `face_index` is above 5,
 * `known` has bits above bit 5, or `anchors` is NULL while `known` is not 0. Thread-safe.
 */
rubik_status rubik_preview_face(const rubik_face_capture *face, int32_t face_index, const float anchors[6][3],
                                uint32_t known, rubik_face_preview *out);

/*
 * Whether `current` shows the same face as `previous`, held steady (TDD §7.1 step 3:
 * auto-capture when geometry and samples are stable): both found a grid, no corner moved by
 * more than 0.05 of the grid's side, and no cell's colour changed by more than 2 CIEDE2000.
 * Calibrated on the development recordings (D-019). Sets *stable to 1 or 0.
 * RUBIK_STATUS_INVALID_ARGUMENT if any pointer is NULL. Thread-safe. Added in 0.11.0.
 */
rubik_status rubik_frames_stable(const rubik_frame_analysis *previous, const rubik_frame_analysis *current,
                                 int32_t *stable);

/* ---- Centre check (D-021; added in 0.12.0) ---------------------------------------------- */

typedef int32_t rubik_centre_verdict;
enum {
    RUBIK_CENTRE_OK = 0,     /* the colour the default scheme has on this face */
    RUBIK_CENTRE_UNSURE = 1, /* too grey or between two colours to tell */
    RUBIK_CENTRE_WRONG = 2   /* clearly another face's colour */
};

typedef struct {
    rubik_centre_verdict verdict;
    /* For RUBIK_CENTRE_WRONG: the face (0-5, URFDLB) whose default colour the centre has;
       otherwise -1. */
    int32_t looks_like;
} rubik_centre_check;

/*
 * Whether a centre sample (CIELAB) has the colour of face `face_index` (0-5, URFDLB) in the
 * default scheme: U white, R red, F green, D yellow, L orange, B blue. White is told by low
 * chroma, the others by hue. Red and orange are too close to tell apart on their own: either
 * is OK for R or L until the other has been captured, and then the one with the smaller hue
 * is red. `anchors`/`known` are the captured centres as in rubik_preview_face. A hint for
 * the scan screen, not a rule: cubes with other schemes exist.
 *
 * RUBIK_STATUS_INVALID_ARGUMENT if `centre` or `out` is NULL, `face_index` is above 5,
 * `known` has bits above bit 5, or `anchors` is NULL while `known` is not 0. Thread-safe.
 */
rubik_status rubik_check_centre(const float centre[3], int32_t face_index, const float anchors[6][3],
                                uint32_t known, rubik_centre_check *out);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* RUBIK_RUBIK_H */
