// Guided fixes (TDD §7.2): small edits that turn an invalid cube into a legal one.
//
// Internal to the core; the apps call rubik_suggest_fixes and rubik_explain_unsolvable.
#pragma once

#include <vector>

#include "cube_model.h"
#include "rubik/rubik.h"

namespace rubik {

// Every legal candidate edit of `facelets`, best ranked first, one per distinct result, as
// rubik_suggest_fixes ranks them. `confidence` is NULL or 54 values in [0, 1]. Empty if the
// facelets fail on alphabet or centres, have counts a single recolour cannot repair, or are
// already legal. `tied_count` receives how many share the best rank.
std::vector<rubik_fix> fix_candidates(const Facelets &facelets, const float *confidence, uint32_t &tied_count);

}  // namespace rubik
