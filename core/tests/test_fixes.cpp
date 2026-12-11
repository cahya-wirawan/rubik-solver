// Guided fixes and the unsolvable-cube assistant (TDD §7.2, §11): every suggestion is legal,
// the seeded error of the invalid-state corpus is found, and physical corrections undo a
// twisted corner, a flipped edge or two swapped edges.
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "fixes.h"
#include "rubik/rubik.h"

namespace {

const std::string kSolved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB";

struct CorpusRow {
    std::string kind, label, invalid, original, edit;
};

std::vector<CorpusRow> fix_corpus() {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/fix-corpus.txt");
    std::vector<CorpusRow> rows;
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream fields(line);
        CorpusRow r;
        std::getline(fields, r.kind, '\t');
        std::getline(fields, r.label, '\t');
        std::getline(fields, r.invalid, '\t');
        std::getline(fields, r.original, '\t');
        std::getline(fields, r.edit, '\t');
        rows.push_back(r);
    }
    return rows;
}

bool is_legal(const char *facelets) {
    rubik_validation v;
    return rubik_validate(facelets, RUBIK_FACELET_COUNT, &v) == RUBIK_STATUS_OK && v.failure_count == 0;
}

rubik_fix_result suggest(const std::string &f, const float *confidence = nullptr, rubik_status *status = nullptr) {
    rubik_fix_result r;
    const rubik_status s = rubik_suggest_fixes(f.data(), f.size(), confidence, &r);
    if (status) *status = s;
    return r;
}

std::string facelets_of(const rubik_fix &fix) { return std::string(fix.facelets, RUBIK_FACELET_COUNT); }

std::string swapped(std::string f, size_t a, size_t b) {
    std::swap(f[a], f[b]);
    return f;
}

}  // namespace

TEST_CASE("fix corpus: every suggestion is legal and the seeded error is found") {
    const auto rows = fix_corpus();
    CHECK_EQ(rows.size(), size_t{300});
    int ambiguous = 0, top = 0;
    for (const CorpusRow &row : rows) {
        const rubik_fix_result r = suggest(row.invalid);
        if (r.fix_count == 0) check::fail(__FILE__, __LINE__, row.label + ": no suggestion");
        for (uint32_t i = 0; i < r.fix_count; ++i) {
            if (!is_legal(r.fixes[i].facelets)) check::fail(__FILE__, __LINE__, row.label + ": illegal suggestion");
        }

        uint32_t tied = 0;
        const auto all = rubik::fix_candidates(*rubik::facelets_from_string(row.invalid), nullptr, tied);
        CHECK_EQ(all.size(), size_t{r.candidate_count});
        CHECK_EQ(tied, r.tied_count);
        const auto seeded = std::find_if(all.begin(), all.end(),
                                         [&](const rubik_fix &f) { return facelets_of(f) == row.original; });
        if (seeded == all.end()) {
            check::fail(__FILE__, __LINE__, row.label + ": seeded error is not among the candidates");
            continue;
        }
        const auto rank = static_cast<uint32_t>(seeded - all.begin());
        if (rank == 0) ++top;
        if (r.tied_count > RUBIK_MAX_FIXES) {
            ++ambiguous;  // no clear favourite: the app shows flagged areas, the seeded fix is tied
            if (rank >= r.tied_count) check::fail(__FILE__, __LINE__, row.label + ": seeded fix ranked below the tie");
        } else if (rank >= r.fix_count) {
            check::fail(__FILE__, __LINE__, row.label + ": seeded fix not among the suggestions, rank " + std::to_string(rank));
        }
    }
    std::printf("fix corpus: %d of %zu seeded fixes ranked first, %d ambiguous\n", top, rows.size(), ambiguous);
    CHECK(ambiguous <= 30);  // a flipped-edge swap ties with flipping any other edge; it is rare
}

TEST_CASE("fix corpus: a low-confidence seeded sticker ranks its fix first") {
    int first = 0, total = 0;
    for (const CorpusRow &row : fix_corpus()) {
        if (row.kind == "rotate") continue;  // a rotation changes several stickers; see below
        std::vector<float> confidence(RUBIK_FACELET_COUNT, 0.95f);
        for (size_t i = 0; i < RUBIK_FACELET_COUNT; ++i) {
            if (row.invalid[i] != row.original[i]) confidence[i] = 0.2f;
        }
        const rubik_fix_result r = suggest(row.invalid, confidence.data());
        ++total;
        if (r.fix_count > 0 && facelets_of(r.fixes[0]) == row.original) ++first;
    }
    CHECK_EQ(first, total);
}

TEST_CASE("suggest fixes: a single recolour") {
    std::string f = kSolved;
    f[0] = 'R';  // ten R, eight U
    const rubik_fix_result r = suggest(f);
    CHECK_EQ(r.fix_count, 1u);
    CHECK_EQ(r.fixes[0].kind, RUBIK_FIX_RECOLOR);
    CHECK_EQ(int{r.fixes[0].positions[0]}, 0);
    CHECK_EQ(r.fixes[0].symbol, uint8_t{'U'});
    CHECK_EQ(int{r.fixes[0].changed_count}, 1);
    CHECK_EQ(int{r.fixes[0].changed[0]}, 0);
    CHECK_EQ(facelets_of(r.fixes[0]), kSolved);
}

TEST_CASE("suggest fixes: a swap across two pieces") {
    const std::string f = swapped(kSolved, 1, 37);  // UB edge sticker with the UL edge's L sticker
    const rubik_fix_result r = suggest(f);
    CHECK(r.fix_count >= 1);
    CHECK_EQ(r.fixes[0].kind, RUBIK_FIX_SWAP);
    CHECK_EQ(int{r.fixes[0].positions[0]}, 1);
    CHECK_EQ(int{r.fixes[0].positions[1]}, 37);
    CHECK_EQ(facelets_of(r.fixes[0]), kSolved);
}

TEST_CASE("suggest fixes: a rotated face grid") {
    // A face of a scrambled cube, rotated: the fix turns it back.
    const std::string scrambled = "DBLRUBDBURRDRRFBDLRUFUFFLLUDDRDDFUUUFDBRLLLBBFLRLBUBFF";  // R U2 F' L D B2 R' U F2
    CHECK(is_legal(scrambled.c_str()));
    std::string f = scrambled;
    const std::string grid = scrambled.substr(18, 9);  // F face, rotated clockwise once
    for (size_t r = 0; r < 3; ++r) {
        for (size_t c = 0; c < 3; ++c) f[18 + 3 * r + c] = grid[3 * (2 - c) + r];
    }
    const rubik_fix_result r = suggest(f);
    CHECK(r.fix_count >= 1);
    const auto it = std::find_if(r.fixes, r.fixes + r.fix_count, [&](const rubik_fix &x) {
        return x.kind == RUBIK_FIX_ROTATE_FACE && x.symbol == 'F' && x.quarter_turns == 3;
    });
    CHECK(it != r.fixes + r.fix_count);
    if (it != r.fixes + r.fix_count) CHECK_EQ(facelets_of(*it), scrambled);
}

TEST_CASE("suggest fixes: nothing for legal, malformed or hopeless input") {
    CHECK_EQ(suggest(kSolved).fix_count, 0u);
    CHECK_EQ(suggest(kSolved.substr(0, 53)).fix_count, 0u);
    std::string unknown = kSolved;
    unknown[0] = 'X';
    CHECK_EQ(suggest(unknown).fix_count, 0u);
    CHECK_EQ(suggest(swapped(kSolved, 4, 13)).fix_count, 0u);  // centres swapped
    std::string two = kSolved;
    two[0] = 'R';
    two[1] = 'R';  // eleven R: one recolour cannot help
    CHECK_EQ(suggest(two).candidate_count, 0u);
}

TEST_CASE("suggest fixes: argument checks") {
    rubik_fix_result r;
    CHECK_EQ(rubik_suggest_fixes(kSolved.data(), kSolved.size(), nullptr, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_suggest_fixes(nullptr, 54, nullptr, &r), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_suggest_fixes(nullptr, 0, nullptr, &r), RUBIK_STATUS_OK);
    std::vector<float> confidence(54, 0.5f);
    confidence[7] = 1.5f;
    CHECK_EQ(rubik_suggest_fixes(kSolved.data(), kSolved.size(), confidence.data(), &r), RUBIK_STATUS_INVALID_ARGUMENT);
}

TEST_CASE("suggest fixes: a flipped edge ties with flipping any other edge") {
    const std::string f = swapped(kSolved, 5, 10);  // UR edge flipped: U5 and R1
    const rubik_fix_result r = suggest(f);
    CHECK(r.tied_count > RUBIK_MAX_FIXES);
    for (uint32_t i = 0; i < r.fix_count; ++i) CHECK(is_legal(r.fixes[i].facelets));
}

namespace {

rubik_unsolvable_help explain(const std::string &f) {
    rubik_unsolvable_help h;
    CHECK_EQ(rubik_explain_unsolvable(f.data(), f.size(), &h), RUBIK_STATUS_OK);
    return h;
}

// Twists the URF corner clockwise as seen from outside: each sticker moves one slot on in
// the order U, R, F (facelets 8, 9, 20).
std::string twisted_clockwise(std::string f) {
    const char u = f[8], r = f[9], fr = f[20];
    f[9] = u;
    f[20] = r;
    f[8] = fr;
    return f;
}

}  // namespace

TEST_CASE("unsolvable assistant: twisted corner is twisted back") {
    const rubik_unsolvable_help h = explain(twisted_clockwise(kSolved));
    CHECK_EQ(h.correction_count, 1u);
    CHECK_EQ(h.corrections[0].kind, RUBIK_CORRECTION_TWIST_CORNER);
    CHECK_EQ(int{h.corrections[0].pieces[0]}, 0);         // URF
    CHECK_EQ(int{h.corrections[0].quarter_turns}, 2);     // counterclockwise undoes clockwise
    CHECK_EQ(int{h.corrections[0].position_count}, 3);
    CHECK_EQ(std::string(h.facelets, 54), kSolved);

    const rubik_unsolvable_help back = explain(twisted_clockwise(twisted_clockwise(kSolved)));
    CHECK_EQ(int{back.corrections[0].quarter_turns}, 1);
    CHECK_EQ(std::string(back.facelets, 54), kSolved);
}

TEST_CASE("unsolvable assistant: flipped edge and swapped edges") {
    const rubik_unsolvable_help flip = explain(swapped(kSolved, 7, 19));  // UF flipped: U7 and F1
    CHECK_EQ(flip.correction_count, 1u);
    CHECK_EQ(flip.corrections[0].kind, RUBIK_CORRECTION_FLIP_EDGE);
    CHECK_EQ(int{flip.corrections[0].pieces[0]}, 1);  // UF
    CHECK_EQ(std::string(flip.facelets, 54), kSolved);

    const std::string swap = swapped(swapped(kSolved, 7, 5), 19, 10);  // UF and UR pieces swapped
    const rubik_unsolvable_help s = explain(swap);
    CHECK_EQ(s.correction_count, 1u);
    CHECK_EQ(s.corrections[0].kind, RUBIK_CORRECTION_SWAP_EDGES);
    CHECK_EQ(int{s.corrections[0].position_count}, 4);
    CHECK_EQ(std::string(s.facelets, 54), kSolved);
}

TEST_CASE("unsolvable assistant: several failures at once, and inputs it does not explain") {
    // UR/UF swapped, FR flipped (F5 and R3), URF twisted: three corrections, then legal.
    const std::string f = twisted_clockwise(swapped(swapped(swapped(kSolved, 7, 5), 19, 10), 23, 12));
    const rubik_unsolvable_help h = explain(f);
    CHECK_EQ(h.correction_count, 3u);
    CHECK(is_legal(h.facelets));

    CHECK_EQ(explain(kSolved).correction_count, 0u);
    CHECK_EQ(explain(swapped(kSolved, 1, 37)).correction_count, 0u);  // unknown pieces: a misread
    std::string recolour = kSolved;
    recolour[0] = 'R';
    CHECK_EQ(explain(recolour).correction_count, 0u);
    rubik_unsolvable_help h2;
    CHECK_EQ(rubik_explain_unsolvable(kSolved.data(), 54, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_explain_unsolvable(nullptr, 54, &h2), RUBIK_STATUS_INVALID_ARGUMENT);
}
