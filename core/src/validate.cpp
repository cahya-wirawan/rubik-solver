// rubik_validate: the four validation steps of TDD §6.
#include <array>
#include <cstring>

#include "cube_model.h"
#include "rubik/rubik.h"

namespace {

constexpr char kFaces[] = "URFDLB";
constexpr int kFaceCount = 6;
constexpr int kStickersPerFace = 9;
constexpr int kCentreOffset = 4;

int face_index(char c) {
    for (int i = 0; i < kFaceCount; ++i) {
        if (kFaces[i] == c) return i;
    }
    return -1;
}

class FailureSink {
public:
    explicit FailureSink(rubik_validation *out) : out_(out) { std::memset(out_, 0, sizeof(*out_)); }

    rubik_failure *add(rubik_failure_kind kind) {
        if (out_->failure_count == RUBIK_MAX_FAILURES) {
            out_->truncated = 1;
            return nullptr;
        }
        rubik_failure *f = &out_->failures[out_->failure_count++];
        f->kind = kind;
        return f;
    }

    static void add_position(rubik_failure *f, size_t position) {
        if (f && f->position_count < RUBIK_FACELET_COUNT) {
            f->positions[f->position_count++] = static_cast<uint8_t>(position);
        }
    }

    bool empty() const { return out_->failure_count == 0; }

private:
    rubik_validation *out_;
};

void check_shape(const char *facelets, size_t length, FailureSink &sink) {
    if (length != RUBIK_FACELET_COUNT) {
        if (rubik_failure *f = sink.add(RUBIK_FAILURE_WRONG_LENGTH)) {
            f->count = static_cast<uint8_t>(length > 255 ? 255 : length);
        }
        return;  // Positions are meaningless without the canonical layout.
    }

    rubik_failure *unknown = nullptr;
    std::array<int, kFaceCount> counts{};
    for (size_t i = 0; i < length; ++i) {
        const int face = face_index(facelets[i]);
        if (face < 0) {
            if (!unknown) unknown = sink.add(RUBIK_FAILURE_UNKNOWN_STICKER);
            FailureSink::add_position(unknown, i);
        } else {
            ++counts[static_cast<size_t>(face)];
        }
    }

    for (int face = 0; face < kFaceCount; ++face) {
        const size_t centre = static_cast<size_t>(face * kStickersPerFace + kCentreOffset);
        if (facelets[centre] != kFaces[face]) {
            rubik_failure *f = sink.add(RUBIK_FAILURE_WRONG_CENTER);
            if (f) f->symbol = static_cast<uint8_t>(kFaces[face]);
            FailureSink::add_position(f, centre);
        }
    }

    for (int face = 0; face < kFaceCount; ++face) {
        const int count = counts[static_cast<size_t>(face)];
        if (count == kStickersPerFace) continue;
        rubik_failure *f = sink.add(RUBIK_FAILURE_COLOR_COUNT);
        if (!f) continue;
        f->symbol = static_cast<uint8_t>(kFaces[face]);
        f->count = static_cast<uint8_t>(count);
        if (count > kStickersPerFace) {  // Over-count: point at every sticker of that colour.
            for (size_t i = 0; i < length; ++i) {
                if (facelets[i] == kFaces[face]) FailureSink::add_position(f, i);
            }
        }
    }
}

template <size_t N>
void add_slots(rubik_failure *f, const std::array<uint8_t, N> &slots) {
    for (uint8_t index : slots) FailureSink::add_position(f, index);
}

// Step 2. Returns the cubie state if every piece is real and appears once.
std::optional<rubik::CubieCube> check_pieces(const rubik::Facelets &facelets, FailureSink &sink) {
    const rubik::PieceReading r = rubik::read_pieces(facelets);
    bool failed = false;

    for (size_t i = 0; i < rubik::kCornerCount; ++i) {
        if (r.corner[i] != rubik::kNoPiece) continue;
        failed = true;
        add_slots(sink.add(RUBIK_FAILURE_UNKNOWN_PIECE), rubik::kCornerFacelets[i]);
    }
    for (size_t i = 0; i < rubik::kEdgeCount; ++i) {
        if (r.edge[i] != rubik::kNoPiece) continue;
        failed = true;
        add_slots(sink.add(RUBIK_FAILURE_UNKNOWN_PIECE), rubik::kEdgeFacelets[i]);
    }

    // Duplicates, in piece order: corners first, then edges.
    for (int piece = 0; piece < rubik::kCornerCount; ++piece) {
        int copies = 0;
        for (int8_t p : r.corner) copies += p == piece ? 1 : 0;
        if (copies < 2) continue;
        failed = true;
        rubik_failure *f = sink.add(RUBIK_FAILURE_DUPLICATE_PIECE);
        if (f) f->count = static_cast<uint8_t>(copies);
        for (size_t i = 0; i < rubik::kCornerCount; ++i) {
            if (r.corner[i] == piece) add_slots(f, rubik::kCornerFacelets[i]);
        }
    }
    for (int piece = 0; piece < rubik::kEdgeCount; ++piece) {
        int copies = 0;
        for (int8_t p : r.edge) copies += p == piece ? 1 : 0;
        if (copies < 2) continue;
        failed = true;
        rubik_failure *f = sink.add(RUBIK_FAILURE_DUPLICATE_PIECE);
        if (f) f->count = static_cast<uint8_t>(copies);
        for (size_t i = 0; i < rubik::kEdgeCount; ++i) {
            if (r.edge[i] == piece) add_slots(f, rubik::kEdgeFacelets[i]);
        }
    }

    if (failed) return std::nullopt;
    return rubik::to_cubies(facelets);  // every piece is real and unique, so this succeeds
}

// Step 3. Returns true if both sums are fine.
bool check_orientations(const rubik::CubieCube &cube, FailureSink &sink) {
    bool ok = true;
    if (rubik::flip_sum(cube) != 0) {
        ok = false;
        sink.add(RUBIK_FAILURE_EDGE_FLIP);
    }
    if (const int twist = rubik::twist_sum(cube); twist != 0) {
        ok = false;
        if (rubik_failure *f = sink.add(RUBIK_FAILURE_CORNER_TWIST)) f->count = static_cast<uint8_t>(twist);
    }
    return ok;
}

void copy_cubies(const rubik::CubieCube &cube, rubik_cubies *out) {
    for (size_t i = 0; i < rubik::kCornerCount; ++i) {
        out->cp[i] = cube.cp[i];
        out->co[i] = cube.co[i];
    }
    for (size_t i = 0; i < rubik::kEdgeCount; ++i) {
        out->ep[i] = cube.ep[i];
        out->eo[i] = cube.eo[i];
    }
}

}  // namespace

extern "C" rubik_status rubik_validate(const char *facelets, size_t length, rubik_validation *out) {
    if (!out || (!facelets && length > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    try {
        FailureSink sink(out);
        check_shape(facelets, length, sink);
        if (!sink.empty()) return RUBIK_STATUS_OK;

        const auto cube = check_pieces(*rubik::facelets_from_string({facelets, length}), sink);
        if (!cube) return RUBIK_STATUS_OK;
        if (!check_orientations(*cube, sink)) return RUBIK_STATUS_OK;
        if (rubik::corner_parity(*cube) != rubik::edge_parity(*cube)) {
            sink.add(RUBIK_FAILURE_PARITY);
            return RUBIK_STATUS_OK;
        }
        copy_cubies(*cube, &out->cubies);
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
