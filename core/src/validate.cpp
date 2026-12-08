// rubik_validate: step 1 of TDD §6 only (S0-05 spike). Steps 2-4 arrive in S1-03.
#include <array>
#include <cstring>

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

}  // namespace

extern "C" rubik_status rubik_validate(const char *facelets, size_t length, rubik_validation *out) {
    if (!out || (!facelets && length > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    try {
        FailureSink sink(out);
        check_shape(facelets, length, sink);
        return sink.empty() ? RUBIK_STATUS_NOT_IMPLEMENTED : RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
